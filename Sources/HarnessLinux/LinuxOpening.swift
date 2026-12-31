import Foundation
import HarnessCore
import HarnessProtocol

/// Has an app that runs open files and addresses, or a window, by running its command again: most
/// apps hand what they are given to the copy that runs, and end.
struct LinuxOpening {
    var app: ATSPIApp
    /// What the launch named the app by.
    var query: String
    var context: ActionContext

    /// How long a browser gets to take what it is handed.
    static let patience = Duration.seconds(5)
    /// How long a window gets to show what was opened.
    static let showing: TimeInterval = 1.5

    private var ref: AppRef { LinuxDesktop.ref(of: app) }

    /// Opens `items`, files by their whole path or addresses: a browser in a tab of the window it
    /// used last, which must be the one `named` when a window is, another app where it likes.
    /// `windows` are the app's own now.
    func open(_ items: [String], in named: UInt32?, windows: [WindowInfo], timeout: Double) async throws -> LaunchMethod.Result {
        guard let browser = try await browser() else {
            guard named == nil else {
                throw RPCError(
                    code: RPCErrorCode.invalidParams,
                    message: "\(ref.name) picks the window it opens files in itself, so one can't be named. Leave the window out, or open it from inside the window you want."
                )
            }
            let copies = try await copies()
            guard copies.count < 2 else {
                throw RPCError(
                    code: RPCErrorCode.failed,
                    message: "Several copies of \(ref.name) are running (pids \(Self.listed(copies))), and which one opens files can't be chosen, so nothing was opened. Open it from inside the window you want."
                )
            }
            return try await inApp(items, timeout: timeout)
        }
        let aim = try await aim(at: named, in: browser)
        try await ask(opening: items)
        if let own = try await handOver(items, to: browser) { return own }
        let landing = try await landing(of: aim)
        var result = LaunchMethod.Result(app: ref, windows: (try? await LinuxApps.windows(of: ref)) ?? windows, alreadyRunning: true, milliseconds: 0)
        result.notices = [await opened(in: landing.window)] + [landing.others].compactMap(\.self)
        if let window = landing.window { await remember(window) }
        await landing.front?.takeBackWhenTaken()
        return result
    }

    /// Asks the user before the app opens `items`, or a window when there are none.
    private func ask(opening items: [String]) async throws {
        try await context.ask(before: AskedStep(.other(Self.question(opening: items, with: ref.name)), in: ref))
    }

    /// The question before `items`, or just a window, are opened with an app.
    static func question(opening items: [String], with app: String) -> String {
        guard let first = items.first else { return "Open \(app)?" }
        let others = items.count > 1 ? " and \(items.count - 1) more" : ""
        return "Open “\(first)”\(others) with \(app)?"
    }

    /// The app as the browser it is, with the profile it has open; nil when it is none. Throws when
    /// the name it was named by fits several copies of it.
    func browser() async throws -> LinuxBrowser? {
        guard let browser = try LinuxBrowser.running(ref.pid, name: ref.name) else { return nil }
        let copies = pid_t(query) == nil ? try await copies() : []
        guard copies.count < 2 else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "Several copies of \(ref.name) are running (pids \(Self.listed(copies))), and the name fits each, so nothing was opened. Name the one you mean by its pid instead."
            )
        }
        return browser
    }

    private func copies() async throws -> [pid_t] {
        LaunchTarget.copies(of: app, among: try await ATSPI.apps(on: ATSPIBus.shared.connection()))
    }

    private static func listed(_ copies: [pid_t]) -> String {
        copies.map(String.init).joined(separator: ", ")
    }

    /// Where a browser is to open a tab.
    struct Aim {
        /// The browser's windows before it opened one.
        var before: [LaunchWindow]
        /// The window it will use, which is claimed; nil when that can't be told.
        var place: LaunchWindow?
        /// The window of another app that is in front.
        var front: FrontWindow?
    }

    /// Chooses and claims the window `browser` opens its next tab in, which must be the one `named`
    /// when a window is.
    func aim(at named: UInt32?, in browser: LinuxBrowser) async throws -> Aim {
        let before = try await openWindows(whenActive: named, in: browser)
        let place = try await claim(LaunchWindow.choose(among: before, named: named, of: ref))
        return Aim(before: place == nil ? await countingTabs(before) : before, place: place, front: await FrontWindow(besides: ref.pid))
    }

    /// Has `browser` open `items`; the launch of a copy of its own when the one that ran has quit
    /// meanwhile.
    func handOver(_ items: [String], to browser: LinuxBrowser) async throws -> LaunchMethod.Result? {
        try await context.throwIfStopped()
        for command in browser.commands(opening: items) {
            if let own = try await handOver(command) { return own }
        }
        return nil
    }

    /// Where a tab went.
    struct Landing {
        /// Nil when it can't be told.
        var window: LaunchWindow?
        /// What to say when another session works in that window.
        var others: Notice?
        /// The window that had the front, while the browser hasn't taken it.
        var front: FrontWindow?
    }

    /// Finds the window that a tab went in after `aim`, looking every `interval` or until `isIn` says
    /// that it is in the one aimed at, and claims it when it is another.
    func landing(of aim: Aim, every interval: Duration = .milliseconds(100), isIn: () async -> Bool = { false }) async throws -> Landing {
        let after = await afterwards(aim.before, every: interval, isIn: isIn)
        var landed = LaunchWindow.landed(before: aim.before, after: after)
        if landed == nil {
            landed = if let place = aim.place {
                after.first { $0.id == place.id }
            } else {
                LaunchWindow.landed(before: aim.before, after: await countingTabs(after))
            }
        }
        var others: Notice?
        let isBack = await aim.front?.takeBack() == true
        if let landed, landed.id != aim.place?.id { others = try await claim(landedIn: landed) }
        return Landing(window: landed, others: others, front: isBack ? nil : aim.front)
    }

    /// Asks the app, which has no window, to open one and waits for it.
    func openWindow(timeout: Double) async throws -> LaunchMethod.Result {
        var result = LaunchMethod.Result(app: ref, windows: [], alreadyRunning: true, milliseconds: 0)
        if let browser = try LinuxBrowser.running(ref.pid, name: ref.name) {
            try await ask(opening: [])
            if let own = try await handOver(browser.command) { return own }
        } else {
            guard let command = LaunchTarget.command(for: app, named: query) else { return result }
            try await ask(opening: [])
            if case .ownCopy(let own) = try await run(command, timeout: timeout, before: []) { return own }
        }
        let deadline = Date().addingTimeInterval(2)
        repeat {
            try await context.throwIfStopped()
            result.windows = (try? await LinuxApps.windows(of: ref)) ?? []
            if !result.windows.isEmpty, await LinuxApps.hasContent(String(ref.pid)) { break }
            try? await Task.sleep(for: .milliseconds(100))
        } while Date() < deadline
        return result
    }

    /// Has an app that is no browser open `items`.
    private func inApp(_ items: [String], timeout: Double) async throws -> LaunchMethod.Result {
        guard var command = LaunchTarget.command(for: app, named: query) else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(ref.name) runs, and what command starts it can't be told, so nothing was opened. Open it from inside the app."
            )
        }
        command.arguments += items
        let before = try await openWindows()
        try await ask(opening: items)
        var result = LaunchMethod.Result(app: ref, windows: [], alreadyRunning: true, milliseconds: 0)
        switch try await run(command, timeout: timeout, before: before) {
        case .ownCopy(let own): return own
        case .stillRuns(let notice): result.notices = [notice]
        case .handedOver:
            if let landed = LaunchWindow.landed(before: before, after: await afterwards(before)) {
                result.notices = [Notice(kind: "opened", message: "Window \(landed.id) “\(landed.title)” opened or changed its title.")]
            }
        }
        result.windows = (try? await LinuxApps.windows(of: ref)) ?? []
        return result
    }

    /// What came of running the command of an app that runs already.
    private enum Outcome {
        /// The copy that runs has it.
        case handedOver
        /// The command became a copy of its own.
        case ownCopy(LaunchMethod.Result)
        /// The command neither ended nor showed anything.
        case stillRuns(Notice)
    }

    /// Runs the command of an app that is no browser and waits for it to end, to show a window, or
    /// for the app's windows to show something else than in `before`.
    private func run(_ command: LinuxApps.Command, timeout: Double, before: [LaunchWindow]) async throws -> Outcome {
        try await context.throwIfStopped()
        let process = try spawn(command)
        let deadline = Date().addingTimeInterval(timeout > 0 ? timeout : 10)
        while Date() < deadline {
            if let code = process.exitCode {
                guard code == 0 else { throw failed(command, code) }
                return .handedOver
            }
            if let own = await copy(process.pid) { return .ownCopy(own) }
            if let now = try? await openWindows(), LaunchWindow.landed(before: before, after: now) != nil { return .handedOver }
            try await context.throwIfStopped()
            try? await Task.sleep(for: .milliseconds(50))
        }
        return .stillRuns(Notice(
            kind: "stillOpening",
            message: "\(name(of: command)), started to have \(ref.name) open it, still runs as pid \(process.pid) and shows no window, so whether it was opened can't be told. look shows \(ref.name) as it is."
        ))
    }

    /// The launch of a copy of its own that `pid`, started to hand something over, turns out to be;
    /// nil while it shows no window.
    private func copy(_ pid: pid_t) async -> LaunchMethod.Result? {
        guard let own = try? await LinuxApps.runningApp(String(pid)), let windows = try? await LinuxApps.windows(of: own), !windows.isEmpty,
              await LinuxApps.hasContent(String(pid)) else { return nil }
        LinuxDepartures.shared.remember(own)
        return LaunchMethod.Result(
            app: own, windows: windows, alreadyRunning: false, milliseconds: 0,
            notices: LinuxApps.isAlive(ref.pid)
                ? [Notice(kind: "ownCopy", message: "\(ref.name) doesn't hand over to the copy that runs (pid \(ref.pid)): this is another one, pid \(pid).")] : nil
        )
    }

    /// Runs a browser's command and waits until it has handed over to the one that runs.
    /// One that doesn't end is ended, since it would become a second browser, unless the one that ran
    /// has quit meanwhile: then its launch is returned.
    private func handOver(_ command: LinuxApps.Command) async throws -> LaunchMethod.Result? {
        let process = try spawn(command)
        let deadline = ContinuousClock.now + Self.patience
        while process.isRunning, ContinuousClock.now < deadline {
            if await context.shouldAbort() {
                await process.end()
                try await context.throwIfStopped()
            }
            if !LinuxApps.isAlive(ref.pid), let own = await copy(process.pid) { return own }
            try? await Task.sleep(for: .milliseconds(20))
        }
        if let code = process.exitCode {
            guard code == 0 else { throw failed(command, code) }
            return nil
        }
        await process.end()
        throw RPCError(
            code: RPCErrorCode.failed,
            message: "\(ref.name) (pid \(ref.pid)) didn't answer its own command within \(Self.patience.components.seconds) s, so the command was ended and probably nothing was opened. look shows whether something holds it up."
        )
    }

    private func spawn(_ command: LinuxApps.Command) throws -> SpawnedProcess {
        do {
            return try Spawn.app(command.executable, arguments: command.arguments, environment: LinuxProcesses().environmentForCommand(of: ref.pid))
        } catch {
            throw RPCError(code: RPCErrorCode.failed, message: "Couldn't run \(command.executable) to reach \(ref.name): \(error.localizedDescription)")
        }
    }

    private func name(of command: LinuxApps.Command) -> String {
        (command.executable as NSString).lastPathComponent
    }

    private func failed(_ command: LinuxApps.Command, _ code: Int32) -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: "\(name(of: command)), run to have \(ref.name) open it, ended with exit code \(code), so it probably wasn't opened. look shows \(ref.name) as it is."
        )
    }

    /// The app's windows that aren't dialogs, as accessibility shows them now.
    private func openWindows() async throws -> [LaunchWindow] {
        let connection = try await ATSPIBus.shared.connection()
        let items = await LinuxDesktop.topLevels(of: [app], on: connection)[0]
        guard items.isEmpty, let placed = try? await Compositors.current()?.windows(),
              let own = UnlistedWindows.completed([(app: app, windows: items)], with: placed, isWhole: false).first else {
            return LaunchWindow.windows(items, bus: app.bus)
        }
        return LaunchWindow.windows(own.windows, bus: own.app.bus)
    }

    /// A browser's windows, waited for while several are open and none is active: up to a second for
    /// `named`, which may just have been brought forward, or else a moment for any.
    private func openWindows(whenActive named: UInt32?, in browser: LinuxBrowser) async throws -> [LaunchWindow] {
        func read() async throws -> [LaunchWindow] {
            let windows = try await openWindows()
            guard browser.engine == .chromium, windows.count > 1 else { return windows }
            let placed = (try? await Compositors.current()?.windows()) ?? []
            return LaunchWindow.activated(windows, by: placed.filter { $0.pid == ref.pid })
        }
        let deadline = Date().addingTimeInterval(named == nil ? 0.3 : 1)
        var now = try await read()
        while now.count > 1, !now.contains(where: { $0.isActive && (named == nil || $0.id == named) }), Date() < deadline {
            try await context.throwIfStopped()
            try? await Task.sleep(for: .milliseconds(50))
            now = try await read()
        }
        return now
    }

    /// The app's windows once one shows something else than in `before`, `isDone` says so, or after
    /// `showing`.
    private func afterwards(
        _ before: [LaunchWindow], every interval: Duration = .milliseconds(100), isIn isDone: () async -> Bool = { false }
    ) async -> [LaunchWindow] {
        let deadline = Date().addingTimeInterval(Self.showing)
        var now = before
        while Date() < deadline {
            try? await Task.sleep(for: interval)
            let isDone = await isDone()
            now = (try? await openWindows()) ?? now
            if isDone || LaunchWindow.landed(before: before, after: now) != nil { break }
        }
        return now
    }

    /// `windows` with how many tabs each shows.
    private func countingTabs(_ windows: [LaunchWindow]) async -> [LaunchWindow] {
        var counted = windows
        for index in counted.indices {
            guard let place = try? await LinuxDesktop.place(Target(app: String(ref.pid), window: counted[index].id), isTelling: false),
                  let tree = try? await LinuxDesktop.tree(of: place, limit: 8000) else { continue }
            counted[index].tabs = ElementSearch.tabs(in: tree).count
        }
        return counted
    }

    /// Claims the window a tab will go in, or makes sure when it can't be told that no other session
    /// works in one of them; returns that window, nil when it can't be told.
    private func claim(_ choice: LaunchWindow.Choice) async throws -> LaunchWindow? {
        switch choice {
        case .one(let window):
            try await context.claim(WindowClaims.key(window: window.id), place: "\(ref.name)'s window “\(window.title)”")
            return window
        case .any(let windows):
            for window in windows {
                if let holder = await WindowClaims.shared.holder(of: WindowClaims.key(window: window.id), besides: context.owner) {
                    throw WindowClaims.refusal(holder, now: Date())
                }
            }
            return nil
        }
    }

    /// Remembers the tab `window` shows as what this session's own launch left there.
    private func remember(_ window: LaunchWindow) async {
        guard let place = try? await LinuxDesktop.place(Target(app: String(ref.pid), window: window.id), isTelling: false) else { return }
        await BrowserWatch.shared.acted(in: window.id, showing: LinuxDesktop.showingTab(in: place.window.path, of: app, items: place.items))
    }

    /// Claims `window`, which a tab went in though it wasn't expected there; the notice that says so
    /// when another session works in it, which keeps it.
    private func claim(landedIn window: LaunchWindow) async throws -> Notice? {
        let key = WindowClaims.key(window: window.id)
        if let holder = await WindowClaims.shared.holder(of: key, besides: context.owner) {
            return Notice(kind: "openedElsewhere", message: "\(holder.ownerName) is working in that window, where the browser opened it by itself; leave the window to it.")
        }
        try await context.claim(key, place: "\(ref.name)'s window “\(window.title)”")
        return nil
    }

    /// Where a browser shows what it just opened: `window` and the tab showing in it.
    private func opened(in window: LaunchWindow?) async -> Notice {
        guard let window else {
            return Notice(kind: "opened", message: "\(ref.name) took it, but none of its windows shows which one it opened in; windows lists them.")
        }
        guard let result = try? await LinuxDesktop.tabs(.init(target: Target(app: String(ref.pid), window: window.id))) else {
            return Notice(kind: "opened", message: "Opened in window \(window.id) “\(window.title)”.")
        }
        let tab = result.tabs.first { $0.selected == true }.map { ", tab \($0.ref) “\($0.label ?? "")”" } ?? ""
        return Notice(kind: "opened", message: "Opened in window \(result.window.id) “\(result.window.title)”\(tab).")
    }
}

/// A window of a running app that what a launch opens could go in.
struct LaunchWindow: Equatable {
    var id: UInt32
    var title: String
    /// Whether it has the keyboard focus, so that it is the one its app used last.
    var isActive: Bool
    /// How many tabs it shows; nil when they weren't counted.
    var tabs: Int?

    /// Where a browser puts a new tab: in this window, or in any of these.
    enum Choice: Equatable {
        case one(LaunchWindow)
        case any([LaunchWindow])
    }

    /// The windows among the top-level `items` of the app on `bus` that aren't dialogs or popups.
    static func windows(_ items: [ATSPIItem], bus: String) -> [LaunchWindow] {
        items.filter { item in
            AppWindows.isWindow(item) && !item.name.isEmpty && !item.states.contains(.modal)
                && ATSPIRoles.ax(item.role, states: item.states)?.subrole != "AXDialog"
        }.map { LaunchWindow(id: LinuxDesktop.windowID(bus: bus, path: $0.path), title: $0.name, isActive: $0.states.contains(.active)) }
    }

    /// `windows` with that one active, whatever they say themselves, which has the title of the app's
    /// focused one among `placed`, the compositor's; with none when none or several have it.
    static func activated(_ windows: [LaunchWindow], by placed: [CompositorWindow]) -> [LaunchWindow] {
        let focused = placed.first { $0.focused && !$0.minimized }
        let named = windows.indices.filter { index in focused.map { Compositors.isTitle(windows[index].title, of: $0) } ?? false }
        return windows.indices.map { index in
            var window = windows[index]
            window.isActive = named == [index]
            return window
        }
    }

    /// Which of `windows` the browser `app` puts a new tab in: its only one, or the active one. Throws
    /// when `named` isn't that window, since no other can be made the one used last without giving it
    /// the focus.
    static func choose(among windows: [LaunchWindow], named: UInt32?, of app: AppRef) throws -> Choice {
        let next = windows.count == 1 ? windows[0] : windows.first(where: \.isActive)
        guard let named, named != next?.id else { return next.map(Choice.one) ?? .any(windows) }
        guard let window = windows.first(where: { $0.id == named }) else {
            throw RPCError(code: RPCErrorCode.notFound, message: "\(app.name) has no window \(named) a tab could open in; windows lists them.")
        }
        guard next != nil || !windows.contains(where: { $0.id != named && $0.title == window.title }) else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(app.name) opens tabs in the window that was used last, and several of its windows are called “\(window.title)”, so whether that is window \(named) can't be told and nothing was opened. Leave the window out; the reply says where it opened."
            )
        }
        throw RPCError(
            code: RPCErrorCode.failed,
            message: "\(app.name) opens tabs in the window that was used last, and window \(named) “\(window.title)” isn't it as far as can be told, so nothing was opened. Bring it forward with window activate, then try again."
        )
    }

    /// The window that something was opened in, by what differs between `before` and `after`: a new
    /// one, or the only one with more tabs or else another title; nil when there is none or it can't
    /// be told.
    static func landed(before: [LaunchWindow], after: [LaunchWindow]) -> LaunchWindow? {
        let had = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let new = after.filter { had[$0.id] == nil }
        let grown = after.filter { window in window.tabs.flatMap { now in had[window.id]?.tabs.map { now > $0 } } ?? false }
        let renamed = after.filter { had[$0.id]?.title != $0.title }
        let changed = [new, grown, renamed].first { !$0.isEmpty } ?? []
        return changed.count == 1 ? changed[0] : nil
    }
}
