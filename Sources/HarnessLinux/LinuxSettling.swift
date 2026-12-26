import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol

/// Waiting for a window to settle after an action, and for what isn't there yet.
extension LinuxDesktop {
    /// How long a patient early read waits for the app's first change.
    static let patience = Duration.milliseconds(300)
    /// When an action through accessibility that GTK carries out late, a press or a menu choice,
    /// reads the window for its early reply.
    static let patientPacer = SettlePacer(quiet: .milliseconds(50), silent: patience)
    /// When any other action does: once the app's changes pause, or after the same time with none.
    static let earlyPacer = SettlePacer(quiet: .milliseconds(50), silent: .milliseconds(50))

    /// A watch on the changes the place's app reports from now, for `settle`; nil when its events
    /// can't be listened for.
    static func watch(_ place: Place) async -> ChangeWatch? {
        await ATSPIChanges.shared.watch(place.app.bus, on: place.connection)
    }

    /// What an action reads for its early reply once `pacer` says so: once the app's changes
    /// pause, or after the pacer's `silent` time when it reports none or can't be listened to.
    static func earlyRead<Reading>(_ changes: ChangeWatch?, pacer: SettlePacer, read: () async -> Reading) async -> Reading {
        if let changes { return await pacer.settle(changes, read: read).reading }
        await pacer.sleep(pacer.silent)
        return await read()
    }

    /// One read of the app after an action.
    struct Look {
        var items: [ATSPIItem] = []
        /// The acted-on window's tree; nil when the window is gone.
        var tree: RawNode?
        /// The elements of `tree`, as results list them.
        var nodes: [(ref: String, node: UINode)] = []
        var windows = AppWindows(windows: [])
        /// The IDs of the windows that show, also of those without a title.
        var shown: Set<UInt32> = []
        /// What the windows that opened show, as text.
        var opened: [String] = []

        /// What counts as a change between two looks: content and state, not position.
        var signature: [String] {
            nodes.map { Self.signature($0.ref, $0.node) } + shown.sorted().map { "window \($0)" } + windows.windows.map(\.title) + opened
        }

        /// An element's content and state as text.
        static func signature(_ ref: String, _ node: UINode) -> String {
            "\(ref)|\(node.role)|\(node.label ?? "")|\(node.value ?? "")|\(node.enabled ?? true)|\(node.focused ?? false)|\(node.selected ?? false)"
        }
    }

    /// The place's app as it is now, with the content of windows that aren't in `known`; nothing at
    /// all when it has quit, and nil when it can't be read.
    static func look(at place: Place, known: Set<UInt32>) async -> Look? {
        guard let items = try? await ATSPI.items(of: place.app.bus, on: place.connection) else {
            return await hasQuit(place.ref, within: .milliseconds(100)) ? Look() : nil
        }
        var now = place
        now.items = items
        var look = Look(items: items, windows: AppWindows(items: items, bus: place.app.bus), shown: AppWindows.shown(items, bus: place.app.bus))
        look.tree = try? await tree(of: now, limit: 4000)
        look.nodes = look.tree.map { flatten($0, place: place) } ?? []
        for item in items where AppWindows.isWindow(item) {
            let window = windowID(bus: place.app.bus, path: item.path)
            guard look.shown.contains(window), !known.contains(window) else { continue }
            now.window = item
            if let tree = try? await tree(of: now, limit: 1000) { look.opened += places(of: tree) }
        }
        return look
    }

    /// The window as it was before an action, for its result to say what changed since.
    struct Baseline {
        var place: Place
        /// The element acted on.
        var acted: ATSPIKey?
        /// The refs of the acted-on element and what is in it.
        var own: Set<String>
        var nodes: [(ref: String, node: UINode)]
        var windows: AppWindows
        var shown: Set<UInt32>

        init(_ tree: RawNode, place: Place, acted: ATSPIKey? = nil) {
            self.place = place
            self.acted = acted
            own = Self.refs(of: acted, in: tree, place: place)
            nodes = flatten(tree, place: place)
            windows = AppWindows(items: place.items, bus: place.app.bus)
            shown = AppWindows.shown(place.items, bus: place.app.bus)
        }

        /// Whether `look` shows the acted-on window gone and no other left.
        func isEmpty(_ look: Look) -> Bool {
            look.windows.windows.isEmpty && !look.shown.contains(place.info.id)
        }

        private static func refs(of acted: ATSPIKey?, in tree: RawNode, place: Place) -> Set<String> {
            guard let acted, let element = node(withKey: acted, in: tree) else { return [] }
            return Set(flatten(element, place: place).map(\.ref))
        }

        private func hasOtherWindows(_ look: Look) -> Bool {
            look.shown != shown || look.windows.windows != windows.windows
        }

        /// Whether `look` shows an effect: more than the focus moving, unless the focus is one.
        func hasEffect(in look: Look, focus: FocusMeaning) -> Bool {
            if hasOtherWindows(look) || Settle.showsEffect(before: nodes, after: look.nodes) { return true }
            return focus == .effect && look.nodes.map { Look.signature($0.ref, $0.node) } != nodes.map { Look.signature($0.ref, $0.node) }
        }

        /// Whether `look` shows an effect outside the acted-on element other than controls that
        /// turned disabled. What the element itself holds doesn't say that whatever follows from it
        /// has come, and an app that checks a text disables its button until it has.
        func hasConsequence(in look: Look, focus: FocusMeaning) -> Bool {
            if focus == .effect { return hasEffect(in: look, focus: focus) }
            let own = own.union(look.tree.map { Self.refs(of: acted, in: $0, place: place) } ?? [])
            return hasOtherWindows(look) || LinuxDesktop.hasConsequence(
                before: nodes.filter { !own.contains($0.ref) }, after: look.nodes.filter { !own.contains($0.ref) }
            )
        }

        /// Puts what `look` shows into `result`: what changed in the window, the windows that opened
        /// or closed, and where the keyboard focus went when it left the acted-on window.
        func report(_ look: Look, in result: inout ActionResult) async {
            if look.tree != nil {
                let changes = Settle.diff(before: nodes, after: look.nodes)
                result.changes = Array(changes.prefix(40))
                result.moreChanges = max(0, changes.count - 40)
            }
            result.notices += AppWindows.notices(before: windows, after: look.windows, acted: place.info.id)
            result.focus = await focus(in: look)
        }

        /// The focus in `look` when it moved to another window than the acted-on one.
        func focus(in look: Look) async -> FocusMove? {
            guard let path = AppWindows.movedFocus(before: windows, after: look.windows, acted: place.window.path) else { return nil }
            return await focusMove(to: path, items: look.items, place: place)
        }
    }

    /// Whether `after` shows an effect since `before` other than elements that turned disabled.
    static func hasConsequence(before: [(ref: String, node: UINode)], after: [(ref: String, node: UINode)]) -> Bool {
        let disabled = Set(after.filter { $0.node.enabled == false }.map(\.ref))
        return Settle.showsEffect(before: before.map { element in
            guard disabled.contains(element.ref) else { return element }
            var node = element.node
            node.enabled = false
            return (element.ref, node)
        }, after: after)
    }

    /// Waits for the window to settle after an action, puts what changed into `result` and returns
    /// the window's tree as it is then; nil when it is gone or can't be read. With `reply` the action
    /// answers with what the first read shows: once the changes that `changes` watches pause, or
    /// soon after the action, or for a `patient` one after as long as GTK takes to carry it out. Each
    /// later read that differs goes out too. Meanwhile requests find the wait: one that acts cuts it,
    /// and it reads once more; one that reads waits until it ends. `acted` is the element acted on,
    /// `focus` says what a focus that moved means for this action, and `noting` adds to the early
    /// reply what the window's tree says.
    @discardableResult
    static func settle(
        _ result: inout ActionResult, before: RawNode, place: Place, changes: ChangeWatch?, context: ActionContext, early reply: EarlyReply?,
        patient: Bool = false, acted: ATSPIKey? = nil, focus: FocusMeaning = .mention, noting: ((inout ActionResult, RawNode) -> Void)? = nil
    ) async -> RawNode? {
        let started = ContinuousClock.now
        let wait = reply?.wait
        beginWait(wait, in: place, usingRealInput: result.via.hasPrefix("virtual"))
        let portal = PortalWatch(place.ref.pid)
        let baseline = Baseline(before, place: place, acted: acted)
        var began = started
        var latest = await earlyRead(changes, pacer: patient ? patientPacer : earlyPacer) {
            began = .now
            return await look(at: place, known: baseline.shown)
        }
        if let reply {
            var answer = result
            answer.settledMilliseconds = milliseconds(since: started)
            if let latest {
                await baseline.report(latest, in: &answer)
                if baseline.isEmpty(latest), !LinuxApps.isAlive(place.ref.pid) { answer.notices.append(quitNotice(place.ref)) }
                if let tree = latest.tree { noting?(&answer, tree) }
                wait?.spread(to: latest.shown.subtracting(baseline.shown))
                if baseline.hasConsequence(in: latest, focus: focus) { wait?.markShown() }
            }
            ActionEffect.judgeEarly(&answer, focusConfirms: focus != .nothing)
            reply.reply(answer)
        }
        var sent = latest
        var pace = SettlePace(firstRead: began - started, isKnown: result.effect == "confirmed")
        pace.hasShown = latest.map { baseline.hasEffect(in: $0, focus: focus) } ?? false
        while latest.map(baseline.isEmpty) != true {
            if let wait { await wait.sleep(for: SettlePace.interval) } else { try? await Task.sleep(for: SettlePace.interval) }
            began = .now
            let isPortalBusy = await portal.isOpening(for: context.owner, on: place.connection)
            if let look = await look(at: place, known: baseline.shown) {
                pace.isStill = !isPortalBusy && look.signature == latest?.signature
                pace.hasShown = pace.hasShown || baseline.hasEffect(in: look, focus: focus)
                if baseline.hasConsequence(in: look, focus: focus) { wait?.markShown() }
                wait?.spread(to: look.shown.subtracting(baseline.shown))
                if let reply {
                    let later = sent.map { $0.tree == nil || look.tree == nil ? [] : Settle.diff(before: $0.nodes, after: look.nodes) } ?? []
                    reply.send(later, focus: await baseline.focus(in: look))
                }
                sent = look
                latest = look
            } else {
                pace.isStill = false
            }
            if wait?.isCut == true || pace.hasSettled(at: began - started) { break }
            if ContinuousClock.now - started >= SettlePace.limit { break }
            if await context.shouldAbort() { break }
        }
        await portal.end()
        wait?.markSettled()
        guard let latest else { return nil }
        result.settledMilliseconds = milliseconds(since: started)
        await baseline.report(latest, in: &result)
        if baseline.isEmpty(latest), let quit = await quit(of: place.ref, wait: wait) { result.notices.append(quit) }
        return latest.tree
    }

    /// Says from when a window may be changing: a read of it on any connection waits from then on.
    /// Actions say so before they are carried out, so that no read falls in between, and again when
    /// they have been.
    static func beginWait(_ wait: SettlingWait?, in place: Place, usingRealInput: Bool = false) {
        wait?.begin(in: place.ref, window: place.info.id, usingRealInput: usingRealInput)
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        Int((ContinuousClock.now - start) / .milliseconds(1))
    }

    /// Whether the app's process has ended, or does so within `limit`.
    static func hasQuit(_ app: AppRef, within limit: Duration) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while LinuxApps.isAlive(app.pid) {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    /// The notice that the app quit, for one whose last window has closed, which it may do up to
    /// half a second later; nil when it goes on running, or `wait` is cut first.
    static func quit(of app: AppRef, wait: SettlingWait?) async -> Notice? {
        let deadline = ContinuousClock.now + .milliseconds(500)
        while LinuxApps.isAlive(app.pid) {
            guard ContinuousClock.now < deadline, wait?.isCut != true else { return nil }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return quitNotice(app)
    }

    private static func quitNotice(_ app: AppRef) -> Notice {
        Notice(kind: "appQuit", message: "\(app.name) quit.")
    }

    /// What `find` finds in what `target` names, looked for again while the window may still be
    /// changing because of the action before this one (see `Stillness.lookingAgain`). `find` must
    /// do nothing to the app. `reading` gives what tells,
    /// besides the window's own content, that something came.
    static func lookingAgain<Found>(
        in target: Target, context: ActionContext, reading: () async -> [String] = { [] }, _ find: () async throws -> Found
    ) async throws -> Found {
        try await lookingAgain(context: context) {
            guard let content = await self.reading(of: target) else { return nil }
            return content + (await reading())
        } _: {
            try await find()
        }
    }

    /// The same, with `read` giving what the window shows. What is disabled is looked for again
    /// after every change even when the action before has shown an effect, since that may have been
    /// only the start of a check. When the user stops the agent it ends soon, as that counts as a
    /// change.
    static func lookingAgain<Found>(
        context: ActionContext, read: () async -> [String]?, _ find: () async throws -> Found
    ) async throws -> Found {
        var unsettled = context.unsettled
        do {
            return try await find()
        } catch let error as RPCError where unsettled != nil && canStillCome(error) {
            if error.code == RPCErrorCode.disabled { unsettled?.hasShown = false }
        }
        return try await Stillness.lookingAgain(after: unsettled, canStillCome: canStillCome) {
            await context.shouldAbort() ? [] : await read()
        } find: {
            if await context.shouldAbort() { throw stoppedBefore }
            return try await find()
        }
    }

    static let stoppedBefore = RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped this agent before the action was carried out.")

    /// Whether what an error says is missing, out of reach or disabled may be there once the
    /// window has settled.
    static func canStillCome(_ error: any Error) -> Bool {
        guard let error = error as? RPCError else { return false }
        return [RPCErrorCode.notFound, RPCErrorCode.ambiguous, RPCErrorCode.disabled, RPCErrorCode.failed].contains(error.code)
    }

    /// Reads the window `target` names, or the app's front one, until two reads in a row show the
    /// same, at the same places, and `least` has passed, for up to `limit`; whether it came to that.
    /// An app that has quit or has no window counts as still. It stops when `wait` is cut or
    /// `aborted` says so.
    static func untilStill(
        _ target: Target, least: Duration = .milliseconds(250), limit: Duration, wait: SettlingWait? = nil,
        aborted: @Sendable () async -> Bool = { false }
    ) async -> Bool {
        await Stillness.reached(every: SettlePace.interval, least: least, limit: limit) { duration in
            if let wait { await wait.sleep(for: duration) } else { try? await Task.sleep(for: duration) }
            guard wait?.isCut != true, !Task.isCancelled else { return false }
            return !(await aborted())
        } read: {
            await reading(of: target)
        }
    }

    /// What the window `target` names, or the app's front one, shows now and where, with the windows
    /// that show, to compare with another reading; empty when there is no window, and nil when it
    /// can't be read.
    private static func reading(of target: Target) async -> [String]? {
        do {
            let place = try await place(target)
            let windows = AppWindows.shown(place.items, bus: place.app.bus).sorted().map { "window \($0)" }
            return places(of: try await tree(of: place, limit: 8000)) + windows
        } catch let error as RPCError where error.code == RPCErrorCode.notFound {
            return []
        } catch {
            return nil
        }
    }

    /// Everything in a tree as text, with its content, state and place.
    static func places(of tree: RawNode) -> [String] {
        var lines: [String] = []
        func visit(_ node: RawNode) {
            let frame = node.frame.map { "\($0.minX),\($0.minY),\($0.width),\($0.height)" } ?? ""
            let states = [node.enabled, node.focused, node.selected].map { $0.map(String.init) ?? "" }.joined(separator: ",")
            lines.append("\(node.role)|\(node.label ?? "")|\(node.value ?? "")|\(states)|\(frame)")
            node.children.forEach(visit)
        }
        visit(tree)
        return lines
    }

    /// Waits up to `limit` for the pixels of the window `target` names to hold still; at once where
    /// the compositor can't give them, or could only after asking the user.
    static func untilPixelsHoldStill(_ target: Target, limit: Duration) async {
        guard let compositor = await Compositors.current(), await LinuxPermissions.canCaptureUnasked(compositor),
              let placed = try? await place(target).placed else { return }
        _ = await Stillness.reached(every: .milliseconds(150), limit: limit) { try? await compositor.capture(placed).png }
    }

    /// `wait` for a window to hold still: two reads the same at the same places, then its pixels for
    /// up to a second.
    static func waitUntilStill(_ params: WaitMethod.Params) async throws -> WaitMethod.Result {
        guard !params.gone else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Say what is to go: --text, --role, --id or a ref.")
        }
        let started = ContinuousClock.now
        let window = try await place(params.target).info
        let isStill = await untilStill(params.target, limit: .seconds(params.timeout))
        if isStill { await untilPixelsHoldStill(params.target, limit: .seconds(1)) }
        let now = try? await place(params.target).info
        return WaitMethod.Result(satisfied: isStill, node: nil, window: now ?? window, milliseconds: milliseconds(since: started))
    }
}

/// Watches for a dialog the desktop's portal opens for an app in a process of its own, so that
/// reads of it wait until it holds still too. It never holds up whoever asks: a portal that is busy
/// can take many seconds to answer.
actor PortalWatch {
    private let app: Int32
    private let before: Task<Set<PortalRequests.Request>, Never>
    private var followed: Set<UInt32> = []
    private var check: Task<Void, Never>?
    private var isPending = false
    private var hasEnded = false

    init(_ app: Int32) {
        self.app = app
        before = Task { await PortalRequests.open().filter { $0.requester == app } }
    }

    /// Whether, by the last answer there is, the app asked the portal for something since the watch
    /// began and no dialog shows for it yet. For each dialog that does, a wait of `owner`'s begins,
    /// that ends when it holds still.
    func isOpening(for owner: String, on connection: DBusConnection) -> Bool {
        if check == nil, !hasEnded {
            check = Task {
                isPending = await look(for: owner, on: connection)
                check = nil
            }
        }
        return isPending
    }

    /// Ends the watch: no dialog is followed that hasn't been seen by now.
    func end() {
        hasEnded = true
    }

    private func look(for owner: String, on connection: DBusConnection) async -> Bool {
        let requests = await PortalRequests.open().filter { $0.requester == app }.subtracting(before.value)
        guard !requests.isEmpty, let apps = try? await ATSPI.apps(on: connection) else { return false }
        let backends = Set(requests.map(\.backend))
        var isShown = false
        for backend in apps where backend.pid.map(backends.contains) == true {
            for dialog in await FileDialog.dialogs(of: backend, on: connection) {
                isShown = true
                let window = LinuxDesktop.windowID(bus: backend.bus, path: dialog.path)
                guard !hasEnded, followed.insert(window).inserted else { continue }
                SettlingWait.start(owner: owner, app: LinuxDesktop.ref(of: backend), window: window) { wait in
                    _ = await Stillness.reached(every: SettlePace.interval, least: SettlePace.least, limit: SettlePace.limit) { duration in
                        await wait.sleep(for: duration)
                        return !wait.isCut
                    } read: {
                        await dialog.reading()
                    }
                }
            }
        }
        return !isShown
    }
}
