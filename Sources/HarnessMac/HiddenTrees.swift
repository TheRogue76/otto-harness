import AppKit
import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// Switches on the accessibility tree of Chromium-based apps (Electron, CEF, Chrome and its
/// relatives), which build it only when an assistive app asks.
public actor HiddenTrees {
    public static let shared = HiddenTrees()

    public enum Engine: String, Sendable {
        case electron = "Electron"
        case cef = "Chromium Embedded Framework"
        case chromium = "Chromium"
    }

    private var engines: [pid_t: Engine?] = [:]
    private var enabled: Set<pid_t> = []
    private var pages = PageWatch()
    private var shown: Set<UInt32> = []
    private var lastLook: [UInt32: Date] = [:]

    /// How often a window whose page was there is looked at again, since Chromium can turn its
    /// renderer accessibility off again while no one uses it.
    static let lookAgain: TimeInterval = 3

    /// Whether it's time to look at the page in `window` again.
    func dueForAnotherLook(_ window: UInt32, now: Date = Date()) -> Bool {
        if let last = lastLook[window], now.timeIntervalSince(last) < Self.lookAgain { return false }
        lastLook[window] = now
        return true
    }

    /// Makes sure the app's tree is on before `window` is read; returns a notice the first time it
    /// had to switch it on, and while the page in a browser's window stays without one.
    public func prepare(_ app: AppRef, window: WindowInfo, _ handle: ElementKey) async -> Notice? {
        guard let engine = engine(for: app) else { return nil }
        if engine == .chromium { return await preparePage(app, window: window, handle) }
        guard !enabled.contains(app.pid) else { return nil }
        enabled.insert(app.pid)
        let element = AX.application(app.pid)
        let before = Self.size(of: element)
        AX.set(element, "AXManualAccessibility", kCFBooleanTrue)
        guard before < Self.populated else { return nil }
        var after = await Self.waitForGrowth(of: element, from: before)
        if after <= before {
            AX.set(element, "AXEnhancedUserInterface", kCFBooleanTrue)
            after = await Self.waitForGrowth(of: element, from: before)
        }
        guard after > before else {
            return Notice(
                kind: "treeHidden",
                message: "\(app.name) (\(engine.rawValue)) keeps most of its accessibility tree hidden, and gives it only when started with --force-renderer-accessibility. Ask the user whether it may be quit and started again with launch arg=--force-renderer-accessibility, or work from pictures."
            )
        }
        return Notice(
            kind: "treeEnabled",
            message: "Switched on \(app.name)'s accessibility tree (\(engine.rawValue) apps build it only when asked); it may run a little slower until it quits."
        )
    }

    /// Whether the page in `window` had elements when it was last looked at.
    func isShown(_ window: UInt32) -> Bool { shown.contains(window) }

    /// Makes sure the page in a Chromium browser's window has its tree: the browser's toolbar and
    /// tabs have one regardless. A browser that Otto started gives its pages from the start.
    func preparePage(_ app: AppRef, window: WindowInfo, _ handle: ElementKey) async -> Notice? {
        let id = window.id
        let hasGiven = pages.hasGiven(app.pid)
        if hasGiven, !dueForAnotherLook(id) { return nil }
        let buildsFromStart = LaunchArguments.wasStarted(app.pid, with: LaunchArguments.pageTree)
        var state = BrowserWindow(handle.element).state
        var step = pages.next(state, window: id, of: app.pid, buildsFromStart: buildsFromStart)
        if case .wake(let patience) = step {
            let element = AX.application(app.pid)
            AX.set(element, "AXManualAccessibility", kCFBooleanTrue)
            AX.set(element, "AXEnhancedUserInterface", kCFBooleanTrue)
            state = await Self.waitForPage(in: handle, within: patience)
            step = pages.next(state, window: id, of: app.pid, buildsFromStart: buildsFromStart)
            if state == .shown, !hasGiven {
                shown.insert(id)
                return Notice(
                    kind: "treeEnabled",
                    message: "Switched on the accessibility tree of \(app.name)'s pages (Chromium browsers build it only when asked); it may run a little slower until it quits."
                )
            }
        }
        if state == .shown { shown.insert(id) } else { (lastLook[id], _) = (nil, shown.remove(id)) }
        guard step == .say else { return nil }
        return Notice(kind: "treeHidden", message: Self.missingPage(of: app.name, hasGiven: hasGiven))
    }

    /// What is said of a page that stays without elements, in a browser that has given one before
    /// or hasn't.
    static func missingPage(of name: String, hasGiven: Bool) -> String {
        let why = hasGiven
            ? "\(name)'s page shows no elements: it may be blank or still loading."
            : "\(name) shows its toolbar and tabs but not the page yet; it was asked for it."
        return "\(why) Look again in a moment, or work from pictures and find ocr."
    }

    /// What `window` shows of its page once that has elements, or after `patience` seconds.
    static func waitForPage(in window: ElementKey, within patience: TimeInterval) async -> BrowserWindow.PageState {
        let deadline = Date().addingTimeInterval(patience)
        var state = BrowserWindow.PageState.empty
        while state != .shown, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(100))
            state = BrowserWindow(window.element).state
        }
        return state
    }

    /// The Chromium engine the app is built on, or nil for other apps.
    public func engine(for app: AppRef) -> Engine? {
        if let known = engines[app.pid] { return known }
        let found = Self.detect(bundle: NSRunningApplication(processIdentifier: app.pid)?.bundleURL)
        engines[app.pid] = found
        return found
    }

    static func detect(bundle: URL?) -> Engine? {
        guard let frameworks = bundle?.appendingPathComponent("Contents/Frameworks").path,
              let names = try? FileManager.default.contentsOfDirectory(atPath: frameworks) else { return nil }
        return detect(frameworks: names)
    }

    /// The engine a bundle's Frameworks folder names, if any.
    static func detect(frameworks names: [String]) -> Engine? {
        if names.contains("Electron Framework.framework") { return .electron }
        if names.contains("Chromium Embedded Framework.framework") { return .cef }
        let chromium = ["Chromium Framework", "Google Chrome Framework", "Microsoft Edge Framework", "Brave Browser Framework", "Arc Framework", "Vivaldi Framework", "Opera Framework"]
        if names.contains(where: { name in chromium.contains { name.hasPrefix($0) } }) { return .chromium }
        return nil
    }

    /// A first window with this many nodes already has its tree on.
    static let populated = 40

    /// Nodes in the app's first window, read quickly and capped.
    static func size(of app: AXUIElement) -> Int {
        guard let window = AX.children(app).first(where: { AX.role($0) == "AXWindow" }) else { return 0 }
        return AXReader(maxNodes: 3000, maxDepth: 60, timeBudget: 0.5).read(window).count
    }

    static func waitForGrowth(of app: AXUIElement, from before: Int) async -> Int {
        var size = before
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(200))
            size = Self.size(of: app)
            if size > before + 5 { break }
        }
        return size
    }
}
