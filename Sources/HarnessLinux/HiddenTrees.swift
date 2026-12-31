import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol
import Synchronization

/// Chromium, Chrome and Electron apps build their accessibility tree only when asked. `launch` passes
/// `--force-renderer-accessibility`, and an app already running without a tree is asked for the
/// attributes of its window, which makes it build one that stays. For one that gives none even so,
/// the helper turns AT-SPI's screen reader flag on for a moment when the user allowed that, or says
/// how to work without a tree.
enum HiddenTrees {
    static let flag = "--force-renderer-accessibility"
    /// Fewer elements than this in a Chromium window means its tree is off.
    static let threshold = 10

    private static let tried = Mutex<Set<Int32>>([])

    /// Whether a program is Chromium or Electron: a binary beside Chromium's resource files, or a
    /// launcher script that starts one.
    static func isChromium(executable: String) -> Bool {
        let path = (try? FileManager.default.destinationOfSymbolicLink(atPath: executable)).map { link in
            link.hasPrefix("/") ? link : ((executable as NSString).deletingLastPathComponent as NSString).appendingPathComponent(link)
        } ?? executable
        let directory = (path as NSString).deletingLastPathComponent
        let files = Set((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [])
        if files.contains("icudtl.dat"), files.contains("v8_context_snapshot.bin") || files.contains("snapshot_blob.bin") {
            return true
        }
        guard let handle = FileHandle(forReadingAtPath: path), let head = try? handle.read(upToCount: 65_536) else { return false }
        try? handle.close()
        guard head.starts(with: Array("#!".utf8)) else { return false }
        let text = String(decoding: head, as: UTF8.self).lowercased()
        return ["electron", "/chrome", "chromium"].contains { text.contains($0) }
    }

    /// Whether a running process is Chromium or Electron.
    static func isChromium(pid: Int32) -> Bool {
        guard let path = try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/\(pid)/exe") else { return false }
        if let known = engines.withLock({ $0[path] }) { return known }
        let found = isChromium(executable: path)
        engines.withLock { $0[path] = found }
        return found
    }

    /// Whether each program looked at is Chromium or Electron, by its path.
    private static let engines = Mutex<[String: Bool]>([:])

    /// The arguments a launch adds for an app, and the notice that says so.
    static func launchArguments(for executable: String, given: [String]) -> ([String], Notice?) {
        guard isChromium(executable: executable), !given.contains(flag) else { return ([], nil) }
        return ([flag], Notice(kind: "treeEnabled", message: "Started with \(flag), so its accessibility tree is on."))
    }

    /// Whether a process with these arguments was started so that it gives its tree; Chrome puts all
    /// of its own in one, with spaces between them.
    static func givesTree(_ arguments: [String]) -> Bool {
        arguments.contains { argument in
            argument.split(separator: " ").contains { $0 == flag || $0.hasPrefix(flag + "=") }
        }
    }

    /// What a look at a window says of its tree.
    enum Finding: Equatable {
        /// It has one, or is of an app that isn't Chromium.
        case fine
        /// It has none so far, and there's nothing to say of that.
        case bare
        /// It has none: the notice that says so.
        case missing(Notice)
        /// It came on now, because it was asked for.
        case switchedOn(Notice)
    }

    /// Whether `window` has fewer elements than one of Chromium's with a tree, shown or not.
    static func isBare(_ window: ATSPIItem, in items: [ATSPIItem]) -> Bool {
        if items.count < threshold { return true }
        guard items.contains(where: { AppWindows.isWindow($0) && $0.path != window.path }) else { return false }
        return ATSPI.below(window.path, in: ATSPI.children(of: items)).count + 1 < threshold
    }

    /// Looks whether `window` of a Chromium app has its tree before it is read, waiting a moment for
    /// one that has just appeared: what it found, and the app's items read again when the tree came.
    static func prepare(
        _ app: ATSPIApp, window: ATSPIItem, items: [ATSPIItem], on connection: DBusConnection,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) async -> (items: [ATSPIItem]?, finding: Finding) {
        guard UnlistedWindows.pid(of: app.bus) == nil else { return (nil, .bare) }
        let id = LinuxDesktop.windowID(bus: app.bus, path: window.path)
        guard items.count < threshold || app.pid.map(isChromium(pid:)) == true, isBare(window, in: items) else {
            watch.withLock { $0.saw(window: id, of: app.bus) }
            return (nil, .fine)
        }
        guard let pid = app.pid, isChromium(pid: pid), !givesTree(LinuxProcesses().arguments(of: pid)) else { return (nil, .bare) }
        let name = LinuxDesktop.displayName(app)
        let seen = ContinuousClock.now
        if isEmpty(window, in: items), let woken = await wake(window, of: app, on: connection) {
            watch.withLock { $0.saw(window: id, of: app.bus) }
            return (woken, .switchedOn(Notice(kind: "treeEnabled", message: "Switched on \(name)'s accessibility tree, which stays on until it quits.")))
        }
        guard ATSPIRoles.ax(window.role, states: window.states)?.subrole != "AXDialog" else { return (nil, .bare) }
        let hasGiven = watch.withLock { $0.hasGiven(app.bus) }
        let mayAsk = !hasGiven && HarnessProduct.environmentValue("GLOBAL_ACCESSIBILITY", in: environment) == "1"
        var step = watch.withLock { $0.next(window: id, of: app.bus, now: seen) }
        if case .wait(let patience) = step {
            let asks = mayAsk && tried.withLock { $0.insert(pid).inserted }
            let came = asks ? await pulse(app, window: window, on: connection) : await grown(window, of: app, until: seen + patience, on: connection)
            if let came {
                watch.withLock { $0.saw(window: id, of: app.bus) }
                return (came, asks ? .switchedOn(Notice(
                    kind: "treeEnabled",
                    message: "Switched on \(name)'s accessibility tree by turning AT-SPI's screen reader flag on for a moment (GNOME announces it); it's off again."
                )) : .fine)
            }
            step = watch.withLock { $0.next(window: id, of: app.bus) }
        }
        guard step == .say else { return (nil, .bare) }
        return (nil, .missing(Notice(
            kind: "treeHidden", message: missing(of: name, isBrowser: LinuxBrowser.engine(of: pid) != nil, hasGiven: hasGiven, wasAsked: mayAsk)
        )))
    }

    /// What is said of a window that stays without a tree: of an app that has given one before, or
    /// that wasn't started so that it does; `wasAsked` when the screen reader flag didn't bring it.
    static func missing(of name: String, isBrowser: Bool, hasGiven: Bool, wasAsked: Bool = false) -> String {
        let instead = "work from pictures: see, then click <x>,<y>"
        if hasGiven { return "\(name)'s window shows no elements: it may be blank or still loading. Look again in a moment, or \(instead)." }
        let asked = wasAsked ? " Turning AT-SPI's screen reader flag on for a moment didn't bring it." : ""
        if isBrowser {
            return "\(name) gives accessibility nothing of its window, also when asked.\(asked) To act in it \(instead); open <url> opens an address."
        }
        return "\(name) gives accessibility nothing of its window, also when asked.\(asked) To act in it \(instead), or ask the user whether it may be quit and started again with launch, which adds \(flag)."
    }

    /// What is said each time a window is read that the compositor alone tells of, or one of a Chromium app that has nothing
    /// in it; nil for any other window.
    static func unseen(in place: LinuxDesktop.Place) -> Notice? {
        if UnlistedWindows.pid(of: place.app.bus) != nil { return UnlistedWindows.notice(of: place.ref.name) }
        guard let pid = place.app.pid, isEmpty(place.window, in: place.items), isChromium(pid: pid) else { return nil }
        let hasGiven = watch.withLock { $0.hasGiven(place.app.bus) } || givesTree(LinuxProcesses().arguments(of: pid))
        return Notice(kind: "treeHidden", message: missing(of: place.ref.name, isBrowser: LinuxBrowser.engine(of: pid) != nil, hasGiven: hasGiven))
    }

    /// Whether nothing is known of what is in `window`.
    static func isEmpty(_ window: ATSPIItem, in items: [ATSPIItem]) -> Bool {
        !items.contains { $0.parent == window.path }
    }

    private static let watch = Mutex(TreeWatch())
    /// The windows that were asked for their tree, by their app's bus name and their path.
    private static let asked = Mutex<Set<String>>([])

    /// How long a window that was asked for its tree is given to have it, and after that its page.
    static let waking = Duration.milliseconds(600), pageWaking = Duration.milliseconds(1500)

    /// Asks `window` of a running Chromium app for its tree and waits for it, and for that of the page
    /// it shows: the app's items with it, or nil when none came. Reading the attributes of one of its
    /// elements is what has Chromium build the trees of all its windows, and nothing outside it changes.
    static func wake(_ window: ATSPIItem, of app: ATSPIApp, on connection: DBusConnection) async -> [ATSPIItem]? {
        let isFirst = asked.withLock { asked in
            if asked.count > 200 { asked = [] }
            return asked.insert("\(app.bus) \(window.path)").inserted
        }
        guard (try? await connection.call(app.bus, window.path, ATSPI.accessible, "GetAttributes", timeout: ATSPI.timeout)) != nil, isFirst else { return nil }
        return await woken(window) { try? await ATSPI.items(of: app.bus, on: connection) }
    }

    /// The items `read` gives once `window` has its tree in them, and the page it shows has something
    /// in it or was given time to; nil when the window has none by the end of `patience`.
    static func woken(
        _ window: ATSPIItem, within patience: Duration = waking, page pagePatience: Duration = pageWaking, read: () async -> [ATSPIItem]?
    ) async -> [ATSPIItem]? {
        let began = ContinuousClock.now
        var grown: [ATSPIItem]?
        while ContinuousClock.now - began < (grown == nil ? patience : pagePatience) {
            if let items = await read(), !isBare(window, in: items) {
                if hasPage(window, in: items) { return items }
                grown = items
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return grown
    }

    /// Whether `window` shows a page with something in it.
    static func hasPage(_ window: ATSPIItem, in items: [ATSPIItem]) -> Bool {
        guard let page = PagePlaces.page(in: window.path, among: items) else { return false }
        return items.contains { $0.parent == page }
    }

    /// The app's items once `window` has its tree; nil when it has none by `deadline`.
    private static func grown(
        _ window: ATSPIItem, of app: ATSPIApp, until deadline: ContinuousClock.Instant, on connection: DBusConnection
    ) async -> [ATSPIItem]? {
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
            if let items = try? await ATSPI.items(of: app.bus, on: connection), !isBare(window, in: items) { return items }
        }
        return nil
    }

    /// Turns the screen reader flag on, waits up to 3 s for the window's tree to grow, and turns
    /// it off again unless it was already on. The tree stays once built.
    static func pulse(_ app: ATSPIApp, window: ATSPIItem, on connection: DBusConnection) async -> [ATSPIItem]? {
        guard let session = try? await SessionBus.shared.connection() else { return nil }
        let status = ("org.a11y.Bus", "/org/a11y/bus", "org.a11y.Status")
        let wasOn = (try? await session.property(status.0, status.1, status.2, "ScreenReaderEnabled"))?.bool ?? false
        func set(_ on: Bool) async {
            _ = try? await session.call(
                status.0, status.1, "org.freedesktop.DBus.Properties", "Set",
                [.string(status.2), .string("ScreenReaderEnabled"), .variant(.boolean(on))]
            )
        }
        if !wasOn { await set(true) }
        var grown: [ATSPIItem]?
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline, grown == nil {
            try? await Task.sleep(for: .milliseconds(300))
            if let items = try? await ATSPI.items(of: app.bus, on: connection),
               !isBare(window, in: items) {
                grown = items
            }
        }
        if !wasOn { await set(false) }
        return grown
    }
}

/// Tells a window whose app gives no tree from one that is only loading, by how long it has been
/// without one.
struct TreeWatch {
    /// What to do about a window without a tree.
    enum Step: Equatable {
        /// Nothing yet.
        case fine
        /// Wait up to this long for it.
        case wait(Duration)
        /// Say that it isn't given.
        case say
    }

    /// How long a window must have been without a tree before that is said.
    static let lasting = Duration.seconds(2)
    /// How long to wait for the tree of a window whose app has given one before.
    static let brief = Duration.milliseconds(500)

    private var given: Set<String> = []
    private var bareSince: [UInt32: ContinuousClock.Instant] = [:]

    /// Whether the app on `bus` has given a tree.
    func hasGiven(_ bus: String) -> Bool { given.contains(bus) }

    /// Notes that `window` of the app on `bus` has its tree.
    mutating func saw(window: UInt32, of bus: String) {
        if given.count > 200 { given = [] }
        given.insert(bus)
        bareSince[window] = nil
    }

    /// What to do about `window` of the app on `bus`, seen without a tree.
    mutating func next(window: UInt32, of bus: String, now: ContinuousClock.Instant = .now) -> Step {
        guard let since = bareSince[window] else {
            if bareSince.count > 200 { bareSince = [:] }
            bareSince[window] = now
            return .wait(given.contains(bus) ? Self.brief : Self.lasting)
        }
        return now - since >= Self.lasting ? .say : .fine
    }
}
