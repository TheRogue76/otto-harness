import AppKit
import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// Answering an app's open file panel with a path, through its Go to Folder field.
enum FilePanels {
    /// A file panel an app has open.
    struct Panel {
        var element: AXUIElement
        /// The window it is a sheet of, or the panel's own window.
        var window: WindowService.Window
        var isSheet: Bool
        var isSave: Bool
    }

    /// The app's open file panel, one on `window` before one elsewhere; nil when there is none.
    static func panel(of app: AppRef, on window: WindowService.Window?) -> Panel? {
        let windows = (try? WindowService.windows(of: app)) ?? []
        let ordered = windows.filter { $0.info.id == window?.info.id } + windows.filter { $0.info.id != window?.info.id }
        let found = ordered.compactMap { window -> Panel? in
            let candidates = [window.element] + AX.children(window.element).filter { AX.role($0) == "AXSheet" }
            guard let element = candidates.first(where: { panelKind(AX.string($0, "AXIdentifier")) != nil }) else { return nil }
            return Panel(
                element: element, window: window, isSheet: !CFEqual(element, window.element),
                isSave: panelKind(AX.string(element, "AXIdentifier")) == .save
            )
        }
        return found.first { $0.window.info.id == window?.info.id } ?? found.first
    }

    enum Kind { case open, save }

    /// Which kind of file panel has this accessibility identifier; nil for anything else.
    static func panelKind(_ identifier: String?) -> Kind? {
        switch identifier {
        case "open-panel": .open
        case "save-panel": .save
        default: nil
        }
    }

    /// The file or folder `path` names, `~` as the home folder; an error when it isn't a whole
    /// path or there is nothing there.
    static func file(at path: String) throws -> URL {
        let expanded = (path.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "choose-file needs the whole path, starting with / or ~, not “\(path)”.")
        }
        let url = URL(fileURLWithPath: expanded).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw RPCError(code: RPCErrorCode.notFound, message: "There is no file at \(url.path), so nothing was chosen.")
        }
        return url
    }

    /// How a path was given to the panel.
    struct Choice {
        var via: String
        var session: RealInputSession?
    }

    /// Chooses the file at `url` in `panel` and returns once the panel has closed. Go to Folder is
    /// opened with a key sent to the panel's own process while its window counts as the app's key
    /// window, which leaves the user's app in front; when that doesn't bring it up, with the real
    /// keyboard. The panel is left open when it doesn't take the file.
    static func choose(_ url: URL, in panel: Panel, app: AppRef, context: ActionContext) async throws -> Choice {
        guard let service = await service(of: app) else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s file dialog has no panel process to send the path to.")
        }
        var choice = Choice(via: "background keys")
        let goTo = try KeyCombo.parse("cmd+shift+g", layout: await KeyLayout.current())
        var field = pathField(in: panel)
        for attempt in 0..<2 where field == nil {
            makeKey(panel.window, app: app)
            try await Task.sleep(for: .milliseconds(150 + 200 * attempt))
            ActionService.post(goTo, to: service)
            field = await waitForField(in: panel, timeout: 1.2)
        }
        if field == nil {
            let session = try await RealInputSession.begin(app: app, window: panel.window, context: context, keyboard: true)
            choice = Choice(via: "real input", session: session)
            do {
                try await session.key(goTo)
                field = await waitForField(in: panel, timeout: 2)
            } catch {
                await finish(session)
                throw error
            }
        }
        do {
            guard let field else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s file dialog didn't show its Go to Folder field, so nothing was chosen.")
            }
            try await go(to: url, through: field, in: panel, app: app, service: service, session: choice.session)
            try await confirm(url, in: panel, app: app)
        } catch {
            if let session = choice.session { await finish(session) }
            throw error
        }
        return choice
    }

    private static func finish(_ session: RealInputSession) async {
        await session.end()
        await session.finish()
    }

    /// Makes `window` the one its app sends keys to, without bringing the app to the front.
    private static func makeKey(_ window: WindowService.Window, app: AppRef) {
        _ = SkyLight.focusWithoutRaise(pid: app.pid, window: window.info.id)
        _ = SkyLight.makeKey(pid: app.pid, window: window.info.id)
    }

    /// The process that draws `app`'s file panels, told from another copy's of the same app by
    /// the app it works for.
    @MainActor
    static func service(of app: AppRef) -> pid_t? {
        let services = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == "com.apple.appkit.xpc.openAndSavePanelService" }
        return services.first { ProcessInspector.responsiblePID(of: $0.processIdentifier) == app.pid }?.processIdentifier
    }

    private static func element(_ identifier: String, in panel: Panel) -> AXUIElement? {
        var queue = [panel.element]
        var looked = 0
        while !queue.isEmpty, looked < 600 {
            let element = queue.removeFirst()
            looked += 1
            if AX.string(element, "AXIdentifier") == identifier { return element }
            if !["AXOutline", "AXTable", "AXBrowser", "AXList"].contains(AX.role(element)) { queue += AX.children(element) }
        }
        return nil
    }

    private static func pathField(in panel: Panel) -> AXUIElement? {
        element("GoToWindow", in: panel).flatMap { sheet in AX.children(sheet).first { AX.string($0, "AXIdentifier") == "PathTextField" } }
    }

    private static func waitForField(in panel: Panel, timeout: TimeInterval) async -> AXUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let field = pathField(in: panel) { return field }
            try? await Task.sleep(for: .milliseconds(60))
        }
        return nil
    }

    /// Puts the path in the Go to Folder field and sends Return to it, twice at most, until the
    /// field is gone.
    private static func go(
        to url: URL, through field: AXUIElement, in panel: Panel, app: AppRef, service: pid_t, session: RealInputSession?
    ) async throws {
        let enter = try KeyCombo.parse("return", layout: .us)
        for attempt in 0..<3 {
            guard AX.set(field, "AXValue", url.path as CFString) == .success || attempt > 0 else { break }
            _ = AX.set(field, "AXFocused", kCFBooleanTrue)
            try await Task.sleep(for: .milliseconds(200 + 200 * attempt))
            guard AX.value(field) == url.path else { continue }
            if let session {
                try await session.key(enter)
            } else {
                if attempt > 0 { makeKey(panel.window, app: app) }
                ActionService.post(enter, to: service)
            }
            let deadline = Date().addingTimeInterval(1.5)
            while Date() < deadline {
                if pathField(in: panel) == nil { return }
                try await Task.sleep(for: .milliseconds(60))
            }
        }
        if let close = element("GoToWindow", in: panel).flatMap({ sheet in AX.children(sheet).first { AX.string($0, "AXIdentifier") == "CloseButton" } }) {
            AX.perform(close, "AXPress")
        }
        throw RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s file dialog didn't go to \(url.path); it is still open.")
    }

    /// Presses the panel's Open button once it can be, and waits for the panel to close.
    private static func confirm(_ url: URL, in panel: Panel, app: AppRef) async throws {
        let folder = FileManager.default.displayName(atPath: url.deletingLastPathComponent().path)
        let deadline = Date().addingTimeInterval(3)
        var button: AXUIElement?
        while Date() < deadline {
            if !isOpen(panel) { return }
            let place = element("where popup", in: panel).flatMap(AX.value)
            let isThere = place == nil || place == folder || place == FileManager.default.displayName(atPath: url.path)
            if isThere, let found = element("OKButton", in: panel), (AX.attribute(found, "AXEnabled") as? Bool) == true {
                button = found
                break
            }
            try await Task.sleep(for: .milliseconds(80))
        }
        guard let button else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s file dialog doesn't take \(url.lastPathComponent): its Open button stays disabled. The dialog is still open.")
        }
        AX.perform(button, "AXPress")
        let end = Date().addingTimeInterval(4)
        while Date() < end {
            if !isOpen(panel) { return }
            try await Task.sleep(for: .milliseconds(60))
        }
        throw RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s file dialog didn't close with \(url.lastPathComponent); it may not take it, or be asking something. Look at it.")
    }

    private static func isOpen(_ panel: Panel) -> Bool {
        guard panelKind(AX.string(panel.element, "AXIdentifier")) != nil else { return false }
        guard panel.isSheet else { return AX.elements(AX.application(appPID(of: panel)), "AXWindows").contains { CFEqual($0, panel.element) } }
        return AX.children(panel.window.element).contains { CFEqual($0, panel.element) }
    }

    private static func appPID(of panel: Panel) -> pid_t { panel.window.info.app.pid }

    /// The refs of everything in the panel, for leaving its files out of what a choice changed.
    static func refs(in panel: Panel, app: AppRef) -> Set<String> {
        let registrar = Snapshotter.registrar(for: app)
        var refs: Set<String> = []
        func visit(_ node: RawNode) {
            refs.insert(registrar(node))
            node.children.forEach(visit)
        }
        visit(AXReader(maxNodes: 4000, maxDepth: 60, timeBudget: 1.5, rowsOutOfView: .skip).read(panel.element))
        return refs
    }
}

extension ActionService {
    /// Chooses a file in the app's open file dialog and says what the window made of it.
    static func chooseFile(_ params: ActMethod.Params, app: AppRef, window: WindowService.Window, context: ActionContext) async throws -> ActionResult {
        let url = try FilePanels.file(at: try required(params.value, "choose-file needs the path of a file"))
        guard !window.isSimulator else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "choose-file answers the file dialogs of Mac apps; a simulator has none.")
        }
        guard let panel = FilePanels.panel(of: app, on: window) else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) has no file dialog open; press the button that opens it first.")
        }
        guard !panel.isSave else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s dialog is for saving, and choose-file only answers one that opens files; set its name field and press Save.")
        }
        try await context.claim(panel.window, app: app)
        let shown = panel.isSheet || panel.window.info.id != window.info.id ? window : ownerWindow(of: panel, app: app)
        let hidden = FilePanels.refs(in: panel, app: app)
        let before = params.diff ? shown.map { Settle.Capture.take(window: $0, app: app).leavingOut(hidden, window: panel.isSheet ? nil : panel.window.info.id) } : nil
        let choice = try await FilePanels.choose(url, in: panel, app: app, context: context)
        await choice.session?.end()
        var result = ActionResult(
            app: app, window: (shown ?? window).info, element: nil, performed: "chose \(url.path) in \(app.name)'s file dialog, which closed",
            via: choice.via, notices: choice.session?.notices ?? []
        )
        ActionEffect.judge(&result, step: .element(.chooseFile), checked: false, outcome: .took)
        if let before, let shown {
            await Settle.finish(&result, before: before, window: shown, app: app, live: context.live)
        }
        if let notice = await choice.session?.finish(handingOn: context.live?.isCutForRealInput == true) { result.notices.append(notice) }
        return result
    }

    /// The app's window to look at after a panel in a window of its own closes: its main window,
    /// or else its first.
    private static func ownerWindow(of panel: FilePanels.Panel, app: AppRef) -> WindowService.Window? {
        let others = ((try? WindowService.windows(of: app)) ?? []).filter { $0.info.id != panel.window.info.id && !$0.info.minimized }
        return others.first { $0.info.main } ?? others.first
    }
}
