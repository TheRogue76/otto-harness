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

    /// The app's open file panel on `window`, as a sheet or as that window itself; with `elsewhere`,
    /// one of its other windows' when that has none. Nil when there is none.
    static func panel(of app: AppRef, on window: WindowService.Window?, elsewhere: Bool) -> Panel? {
        let windows = (try? WindowService.windows(of: app)) ?? []
        let own = windows.filter { $0.info.id == window?.info.id }
        return (elsewhere ? own + windows.filter { $0.info.id != window?.info.id } : own).lazy.compactMap { window -> Panel? in
            let candidates = [window.element] + AX.children(window.element).filter { AX.role($0) == "AXSheet" }
            guard let element = candidates.first(where: { panelKind(AX.string($0, "AXIdentifier")) != nil }) else { return nil }
            return Panel(
                element: element, window: window, isSheet: !CFEqual(element, window.element),
                isSave: panelKind(AX.string(element, "AXIdentifier")) == .save
            )
        }.first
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
        var notices: [Notice] = []
        var session: RealInputSession?
    }

    /// Chooses the file at `url` in `panel` and returns once the panel has closed with it. Go to
    /// Folder is opened with a key sent to the panel's own process while its window counts as the
    /// app's key window, which leaves the user's app in front; when that doesn't bring it up, with
    /// the real keyboard. It takes a turn with the mouse and keyboard meanwhile, stops when the
    /// user stops the agent, and gives the app's keys back to the window that had them. The panel
    /// is left open when it doesn't take the file.
    static func choose(_ url: URL, in panel: Panel, app: AppRef, context: ActionContext) async throws -> Choice {
        guard let service = await service(of: app) else { throw noService(app) }
        let had = WindowService.focusedWindowID(of: app)
        let isPanels = [panel.window.info.id, WindowService.windowID(of: panel.element)].contains(had)
        if !isPanels, await AppControl.frontmostPID() == app.pid { try await UserActivity.guardFocusChange(for: app.name) }
        let turn = try await context.takeTurn()
        var choice = Choice(via: "background keys", notices: [turn.notice].compactMap(\.self))
        do {
            var route = Route(panel: panel, app: app, service: service, context: context)
            if try await !openField(route) {
                await context.endTurn(turn.token)
                let session = try await RealInputSession.begin(app: app, window: panel.window, context: context, keyboard: true)
                choice.via = "real input"
                choice.session = session
                route.session = session
                guard try await openField(route) else {
                    throw RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s file dialog didn't show its Go to Folder field, so nothing was chosen.")
                }
            }
            try await go(to: url, by: route)
            try await confirm(url, by: route)
        } catch {
            await context.endTurn(turn.token)
            if let session = choice.session {
                await session.end()
                await session.finish()
            }
            if let had, !isPanels { giveKeysBack(to: had, of: app, raising: choice.session != nil) }
            throw error
        }
        await context.endTurn(turn.token)
        if let had, !isPanels { giveKeysBack(to: had, of: app, raising: choice.session != nil) }
        return choice
    }

    /// How keys reach a panel: through its process in the background, or with the real keyboard
    /// when there is a `session`.
    private struct Route {
        var panel: Panel
        var app: AppRef
        var service: pid_t
        var context: ActionContext
        var session: RealInputSession?
    }

    /// Brings up the panel's Go to Folder field unless it shows already; false when it doesn't
    /// come.
    private static func openField(_ route: Route) async throws -> Bool {
        let goTo = try KeyCombo.parse("cmd+shift+g", layout: await KeyLayout.current())
        for attempt in 0..<2 where pathField(in: route.panel) == nil {
            try await check(route.panel, context: route.context)
            if let session = route.session {
                try await session.key(goTo)
            } else {
                makeKey(route.panel, app: route.app)
                try await Task.sleep(for: .milliseconds(150 + 200 * attempt))
                try await check(route.panel, context: route.context)
                ActionService.post(goTo, to: route.service)
            }
            _ = await waitForField(in: route.panel, timeout: 1.2)
        }
        return pathField(in: route.panel) != nil
    }

    /// Throws when the user stopped the agent, or when the panel is gone though nothing was chosen
    /// in it yet.
    private static func check(_ panel: Panel, context: ActionContext) async throws {
        if await context.shouldAbort() {
            throw RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped this agent before a file was chosen; the dialog is as it was left.")
        }
        guard presence(of: panel) != .closed else {
            throw RPCError(code: RPCErrorCode.failed, message: "The file dialog closed before the file was chosen in it, so nothing was chosen; the user or the app may have cancelled it.")
        }
    }

    /// Makes the panel's window, and the panel's own when it is a sheet, the one its app sends keys
    /// to.
    private static func makeKey(_ panel: Panel, app: AppRef) {
        AX.set(panel.window.element, "AXMain", kCFBooleanTrue)
        makeKey(panel.window.info.id, app: app)
        if panel.isSheet, let sheet = WindowService.windowID(of: panel.element), sheet != panel.window.info.id { makeKey(sheet, app: app) }
    }

    /// Makes the window with this ID the one its app sends keys to, without bringing the app to
    /// the front.
    private static func makeKey(_ window: UInt32, app: AppRef) {
        _ = SkyLight.focusWithoutRaise(pid: app.pid, window: window)
        _ = SkyLight.makeKey(pid: app.pid, window: window)
    }

    /// Makes the window that had the app's keys before have them again, and `raising` puts it back
    /// above the app's others, where the real keyboard needed another in front.
    private static func giveKeysBack(to window: UInt32, of app: AppRef, raising: Bool) {
        guard let had = (try? WindowService.windows(of: app))?.first(where: { $0.info.id == window }) else { return }
        if raising { AX.perform(had.element, "AXRaise") }
        AX.set(had.element, "AXMain", kCFBooleanTrue)
        AX.set(had.element, "AXFocused", kCFBooleanTrue)
        makeKey(window, app: app)
    }

    /// A process that draws file panels: the name it has, which names its app, and the process
    /// macOS holds responsible for it.
    struct Service {
        var pid: pid_t
        var name: String
        var responsible: pid_t?
    }

    /// The process that draws the panels of `app`: the one the app is responsible for, or else the
    /// only one named after it, unless `isOtherCopy` says that another copy of the app is
    /// responsible for that. An app started from a terminal isn't responsible for its own.
    static func pick(_ services: [Service], for app: AppRef, isOtherCopy: (pid_t) -> Bool) -> pid_t? {
        if let own = services.first(where: { $0.responsible == app.pid }) { return own.pid }
        let named = services.filter { $0.name.hasSuffix("(\(app.name))") && !($0.responsible.map(isOtherCopy) ?? false) }
        return named.count == 1 ? named[0].pid : nil
    }

    /// The process that draws `app`'s file panels, if it can be told from other apps'.
    @MainActor
    static func service(of app: AppRef) -> pid_t? {
        let running = NSWorkspace.shared.runningApplications
        let services = running.filter { $0.bundleIdentifier == "com.apple.appkit.xpc.openAndSavePanelService" }.map {
            Service(pid: $0.processIdentifier, name: $0.localizedName ?? "", responsible: ProcessInspector.responsiblePID(of: $0.processIdentifier))
        }
        return pick(services, for: app) { pid in
            pid != app.pid && running.contains { $0.processIdentifier == pid && ($0.localizedName == app.name || (app.bundleIdentifier != nil && $0.bundleIdentifier == app.bundleIdentifier)) }
        }
    }

    /// The process to send keys to instead of `app` because `window` shows a file panel; nil when
    /// it shows none, and an error when the panel's process can't be told.
    static func keyTarget(in window: WindowService.Window, of app: AppRef) async throws -> pid_t? {
        guard panel(of: app, on: window, elsewhere: false) != nil else { return nil }
        guard let service = await service(of: app) else { throw noService(app) }
        return service
    }

    private static func noService(_ app: AppRef) -> RPCError {
        RPCError(code: RPCErrorCode.failed, message: "The process that draws \(app.name)'s file dialog can't be told from others, so no keys were sent to it.")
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

    /// Puts the path in the Go to Folder field and sends Return to it, up to three times, until the
    /// field is gone.
    private static func go(to url: URL, by route: Route) async throws {
        let panel = route.panel
        let enter = try KeyCombo.parse("return", layout: .us)
        for attempt in 0..<3 {
            try await check(panel, context: route.context)
            guard let field = pathField(in: panel) else { return }
            AX.set(field, "AXValue", url.path as CFString)
            AX.set(field, "AXFocused", kCFBooleanTrue)
            try await Task.sleep(for: .milliseconds(200 + 200 * attempt))
            try await check(panel, context: route.context)
            guard AX.value(field) == url.path else { continue }
            if let session = route.session {
                try await session.key(enter)
            } else {
                if attempt > 0 { makeKey(panel, app: route.app) }
                ActionService.post(enter, to: route.service)
            }
            let deadline = Date().addingTimeInterval(2)
            while Date() < deadline {
                if pathField(in: panel) == nil { return }
                try await Task.sleep(for: .milliseconds(60))
            }
        }
        if pathField(in: panel) == nil { return }
        if let close = element("GoToWindow", in: panel).flatMap({ sheet in AX.children(sheet).first { AX.string($0, "AXIdentifier") == "CloseButton" } }) {
            AX.perform(close, "AXPress")
        }
        throw RPCError(code: RPCErrorCode.failed, message: "\(route.app.name)'s file dialog didn't go to \(url.path), so nothing was chosen; it is still open.")
    }

    /// What the panel's list of files says of itself.
    struct Selection {
        /// The files selected in it, by the URLs the panel gives them.
        var files: [URL]
        /// Whether one is drawn dimmed, as what the panel isn't there to choose is; Go to Folder
        /// selects that all the same, and Open would hand it to the app.
        var isDimmed = false
        /// The folder of the files it shows; nil when it shows none.
        var folder: URL?
    }

    /// The panel's list of files, whichever way it shows them: what has its process's focus.
    private static func list(_ route: Route) -> AXUIElement? {
        AX.element(AX.application(route.service), "AXFocusedUIElement").flatMap { isInside($0, route.panel.element) ? $0 : nil }
    }

    /// The elements that stand for files in `element`, up to `limit`, itself included.
    private static func files(in element: AXUIElement, limit: Int) -> [AXUIElement] {
        var found: [AXUIElement] = []
        func visit(_ node: AXUIElement, _ depth: Int) {
            guard found.count < limit, depth < 6 else { return }
            if AX.attribute(node, "AXURL") is URL { return found.append(node) }
            AX.children(node).forEach { visit($0, depth + 1) }
        }
        visit(element, 0)
        return found
    }

    private static func url(of file: AXUIElement) -> URL? {
        (AX.attribute(file, "AXURL") as? URL).map { ($0 as NSURL).filePathURL ?? $0 }
    }

    /// What is selected in the panel, and the folder it shows; nil when its process doesn't say
    /// which list has the focus.
    private static func selection(_ route: Route) -> Selection? {
        guard let list = list(route) else { return nil }
        let items = AX.elements(list, "AXSelectedRows") + AX.elements(list, "AXSelectedChildren")
        let named = items.compactMap { files(in: $0, limit: 1).first }
        return Selection(
            files: named.compactMap(url), isDimmed: named.contains(where: isDimmed),
            folder: files(in: list, limit: 1).first.flatMap(url)?.deletingLastPathComponent()
        )
    }

    /// Makes `files` the ones selected in the panel's list, none when it is empty.
    private static func select(_ files: [AXUIElement], in list: AXUIElement) {
        for attribute in ["AXSelectedRows", "AXSelectedChildren"] where ActionService.isSettable(list, attribute) {
            AX.set(list, attribute, files as CFArray)
        }
    }

    /// Goes to the folder `url` is in and selects it there, for an empty one, which shows nothing
    /// that says where it is.
    private static func selectInItsFolder(_ url: URL, by route: Route) async throws {
        guard url.path != "/", try await openField(route) else { return }
        try await go(to: url.deletingLastPathComponent(), by: route)
        for _ in 0..<20 {
            try await check(route.panel, context: route.context)
            if let list = list(route), let file = files(in: list, limit: 5000).first(where: { self.url(of: $0).map { isSame($0, as: url) } ?? false }) {
                var item = file
                while let parent = AX.element(item, "AXParent"), !CFEqual(parent, list), AX.role(parent) != "AXList" { item = parent }
                select([item], in: list)
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private static func isInside(_ element: AXUIElement, _ holder: AXUIElement) -> Bool {
        var current: AXUIElement? = element
        for _ in 0..<40 {
            guard let node = current else { return false }
            if CFEqual(node, holder) { return true }
            current = AX.element(node, "AXParent")
        }
        return false
    }

    /// Whether a file is disabled, as in icon view, or its name is drawn with less than half of the
    /// usual ink, as in the others.
    private static func isDimmed(_ name: AXUIElement) -> Bool {
        if (AX.attribute(name, "AXEnabled") as? Bool) == false { return true }
        var range = CFRange(location: 0, length: 1)
        var value: CFTypeRef?
        guard let parameter = AXValueCreate(.cfRange, &range),
              AXUIElementCopyParameterizedAttributeValue(name, "AXAttributedStringForRange" as CFString, parameter, &value) == .success,
              let text = value as? NSAttributedString, text.length > 0,
              let color = text.attribute(NSAttributedString.Key("AXForegroundColor"), at: 0, effectiveRange: nil).map({ $0 as CFTypeRef }),
              CFGetTypeID(color) == CGColor.typeID else { return false }
        return (color as! CGColor).alpha < 0.5
    }

    /// Whether two URLs are of the same file, by path or by what is on the disk; `url` may be a
    /// link to it.
    static func isSame(_ selected: URL, as url: URL) -> Bool {
        let selected = (selected as NSURL).filePathURL ?? selected
        func identity(_ url: URL) -> (any NSObjectProtocol)? { (try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier }
        return [url, url.resolvingSymlinksInPath()].contains { wanted in
            if wanted.standardizedFileURL.path == selected.standardizedFileURL.path { return true }
            guard let left = identity(wanted), let right = identity(selected) else { return false }
            return left.isEqual(right)
        }
    }

    /// Why the panel shouldn't have Open pressed with `selection` for the file at `url`; nil when
    /// it can be. With nothing selected Open chooses the folder that the panel shows.
    static func refusal(of selection: Selection?, for url: URL, in name: String) -> String? {
        guard let selection else { return "\(name)'s file dialog doesn't say what is selected in it, so Open wasn't pressed." }
        if selection.files.isEmpty {
            if let folder = selection.folder, isSame(folder, as: url) { return nil }
            return "\(name)'s file dialog has nothing selected and doesn't show \(url.path), so Open wasn't pressed."
        }
        guard selection.files.count == 1, isSame(selection.files[0], as: url) else {
            return "\(name)'s file dialog has something else selected than \(url.path), so Open wasn't pressed."
        }
        return selection.isDimmed ? "\(name)'s file dialog doesn't take \(url.lastPathComponent): it shows it dimmed, as what can't be chosen there." : nil
    }

    /// Presses the panel's Open button once what is selected is the file asked for, and waits for
    /// the panel to close. A file that was selected in the folder asked for is deselected first,
    /// since Go to Folder leaves it so and Open would choose it.
    private static func confirm(_ url: URL, by route: Route) async throws {
        let (panel, name) = (route.panel, route.app.name)
        let started = Date()
        let deadline = started.addingTimeInterval(8)
        var wentToParent = false
        while true {
            try await check(panel, context: route.context)
            let selection = selection(route)
            let refusal = refusal(of: selection, for: url, in: name)
            if refusal == nil, let button = element("OKButton", in: panel), (AX.attribute(button, "AXEnabled") as? Bool) == true {
                try await check(panel, context: route.context)
                AX.perform(button, "AXPress")
                break
            }
            let isTheFile = selection.map { $0.files.count == 1 && isSame($0.files[0], as: url) } ?? false
            guard Date() < deadline, refusal == nil || !isTheFile else {
                let why = refusal ?? "\(name)'s file dialog doesn't take \(url.lastPathComponent): its Open button stays disabled."
                throw RPCError(code: RPCErrorCode.failed, message: "\(why) The dialog is still open.")
            }
            if let selection, refusal != nil {
                if !selection.files.isEmpty, selection.files.allSatisfy({ isSame($0.deletingLastPathComponent(), as: url) }), let list = list(route) {
                    select([], in: list)
                } else if selection.files.isEmpty, selection.folder == nil, !wentToParent, Date().timeIntervalSince(started) > 1.5, isFolder(url) {
                    wentToParent = true
                    try await selectInItsFolder(url, by: route)
                }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        let end = Date().addingTimeInterval(8)
        while Date() < end {
            if presence(of: panel) == .closed { return }
            try await Task.sleep(for: .milliseconds(60))
        }
        throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s file dialog didn't close with \(url.lastPathComponent); it may not take it, or be asking something. Look at it.")
    }

    private static func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// Whether a panel is showing.
    enum Presence {
        case open, closed
        /// The app didn't answer.
        case unknown
    }

    /// What the answer to a read of what holds the panel says of it: only a list without it, or a
    /// holder that is gone, means that it closed.
    static func presence(_ error: AXError, isListed: Bool) -> Presence {
        switch error {
        case .success: isListed ? .open : .closed
        case .noValue, .invalidUIElement: .closed
        default: .unknown
        }
    }

    private static func presence(of panel: Panel) -> Presence {
        let pid = panel.window.info.app.pid
        guard ProcessInspector.exists(pid) else { return .closed }
        var value: CFTypeRef?
        let error = panel.isSheet
            ? AXUIElementCopyAttributeValue(panel.window.element, "AXChildren" as CFString, &value)
            : AXUIElementCopyAttributeValue(AX.application(pid), "AXWindows" as CFString, &value)
        return presence(error, isListed: (value as? [AXUIElement] ?? []).contains { CFEqual($0, panel.element) })
    }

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
    static func chooseFile(_ params: ActMethod.Params, context: ActionContext) async throws -> ActionResult {
        let url = try FilePanels.file(at: try required(params.value, "choose-file needs the path of a file"))
        let (app, window, panel) = try await Settle.lookingAgain(in: params.target, context: context) { try await openPanel(params.target) }
        try await context.claim(panel.window, app: app)
        let shown = panel.isSheet || panel.window.info.id != window.info.id ? window : ownerWindow(of: panel, app: app)
        let hidden = FilePanels.refs(in: panel, app: app)
        let before = shown.map { Settle.Capture.take(window: $0, app: app).leavingOut(hidden, window: panel.isSheet ? nil : panel.window.info.id) }
        let choice = try await FilePanels.choose(url, in: panel, app: app, context: context)
        await choice.session?.end()
        var result = ActionResult(
            app: app, window: (shown ?? window).info, element: nil, performed: "chose \(url.path) in \(app.name)'s file dialog, which closed",
            via: choice.via, notices: choice.notices + (choice.session?.notices ?? [])
        )
        ActionEffect.judge(&result, step: .element(.chooseFile), checked: false, outcome: .took)
        if let before, let shown {
            await Settle.finish(&result, before: before, window: shown, app: app, early: context.early)
        }
        context.early?.conclude(result)
        if let notice = await choice.session?.finish(handingOn: context.early?.wait.isCutForRealInput == true) { result.notices.append(notice) }
        return result
    }

    /// The app and window `target` names, and the open file dialog there; an error when there is none
    /// that opens files.
    private static func openPanel(_ target: Target) async throws -> (AppRef, WindowService.Window, FilePanels.Panel) {
        let (app, window) = try await TargetResolver.resolve(target)
        try OwnUI.refuse(app)
        guard !window.isSimulator else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "choose-file answers the file dialogs of Mac apps; a simulator has none.")
        }
        let isNamed = target.window != nil
        guard let panel = FilePanels.panel(of: app, on: window, elsewhere: !isNamed) else {
            let other = isNamed ? FilePanels.panel(of: app, on: nil, elsewhere: true) : nil
            throw RPCError(code: RPCErrorCode.failed, message: other.map {
                "Window \(window.info.id) “\(window.info.title)” has no file dialog open; the one that is open is in window \($0.window.info.id) “\($0.window.info.title)”."
            } ?? "\(app.name) has no file dialog open; press the button that opens it first.")
        }
        guard !panel.isSave else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s dialog is for saving, and choose-file only answers one that opens files; set its name field and press Save.")
        }
        return (app, window, panel)
    }

    /// The app's window to look at after a panel in a window of its own closes: its main window,
    /// or else its first.
    static func ownerWindow(of panel: FilePanels.Panel, app: AppRef) -> WindowService.Window? {
        let others = ((try? WindowService.windows(of: app)) ?? []).filter { $0.info.id != panel.window.info.id && !$0.info.minimized }
        return others.first { $0.info.main } ?? others.first
    }
}
