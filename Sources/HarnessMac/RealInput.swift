import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization

extension ActionContext {
    /// Ends a turn from `takeTurn`, keeping it while the app `pid` shows a menu the step opened.
    public func endTurn(_ token: UUID, holdingMenuOf pid: pid_t? = nil) async {
        await RealInput.Lease.shared.finish(token, holdingMenuOf: pid)
    }

    /// Claims the window, or the simulator or Android device it shows, for this session before
    /// acting in it; unattended runs don't claim.
    public func claim(_ window: WindowService.Window, app: AppRef) async throws {
        if let simulator = window.info.simulator { return try await claim(simulator: simulator) }
        if let android = window.info.android { return try await claim(android: android) }
        let place = "\(app.name) window \(window.info.id) “\(window.info.title)”"
        try await claim(WindowClaims.key(window: window.info.id), place: place)
    }
}

extension InputLease {
    /// Ends a turn, keeping it while the app `pid` shows a menu the turn opened.
    func finish(_ token: UUID, holdingMenuOf pid: pid_t?) {
        guard let pid else { return finish(token, holdingMenuWhile: nil) }
        finish(token, holdingMenuWhile: { MenuExtras.menuOnScreen(pid: pid) })
    }
}

/// Lets the helper show where real input is about to land.
public final class RealInputHooks: @unchecked Sendable {
    public static let shared = RealInputHooks()
    /// Called before the first event of a real-input action, with the global point, a description
    /// and the acting agent (key and display name).
    public var willAct: (@Sendable (_ point: CGPoint, _ description: String, _ owner: String, _ ownerName: String) async -> Void)?
}

/// Real mouse and keyboard events, and the state every real-input session shares.
public enum RealInput {
    /// The lease on the mouse, keyboard and frontmost app.
    typealias Lease = InputLease

    /// Who has the mouse and keyboard and who waits for them.
    public typealias Turns = InputTurns

    /// Has a made-up session hold the mouse and keyboard for 10 s with another waiting behind it,
    /// so the panel's and HUD's waiting lines can be reviewed.
    public static func turnDemo() async -> String {
        guard let grant = try? await Lease.shared.acquire(owner: "Demo Agent#1", name: "Demo Agent · demo-project", timeout: 1) else {
            return "someone has the mouse and keyboard right now; try again in a moment"
        }
        Task {
            let waiter = try? await Lease.shared.acquire(owner: "Demo Agent#2", name: "Demo Agent · other-project", timeout: 15)
            if let waiter { await Lease.shared.release(waiter.token) }
        }
        Task {
            try? await Task.sleep(for: .seconds(10))
            await Lease.shared.release(grant.token)
        }
        return "a made-up Demo Agent session has the mouse and keyboard for 10 s, with another waiting behind it"
    }

    /// Who has the mouse and keyboard right now and who waits for them, in order.
    public static func turns() async -> Turns {
        let status = await Lease.shared.status()
        return Turns(holder: status.holder, waiting: status.waiting)
    }

    private static let clock = NSLock()
    nonisolated(unsafe) private static var lastWarp: CGPoint?

    /// Notes that the harness has just posted an event of the mouse, or of the keyboard when `key`,
    /// for `UserInput` to tell it from the user's.
    static func markSynthetic(key: Bool = false) {
        UserInput.posted(keyboard: key)
    }

    /// Whether the user pressed a key after `start`; keys the harness posted don't count.
    static func userTyped(after start: Date) -> Bool {
        UserInput.happened([.key], after: start)
    }

    /// Moves the cursor to `point` without an event and remembers where.
    static func warpCursor(to point: CGPoint) {
        clock.withLock { lastWarp = point }
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// Where the harness last warped the cursor to, if it has.
    static var lastWarpedCursor: CGPoint? {
        clock.withLock { lastWarp }
    }

    /// Seconds since the user's own mouse or keyboard input, ignoring events the harness posted.
    public static func secondsSinceUserInput() -> Double {
        UserInput.seconds()
    }

    /// Waits until the user has left the mouse and keyboard alone for `quiet` seconds; false when
    /// they didn't within `timeout`. Throws when they stop the agent of `context` meanwhile.
    static func waitForUserIdle(quiet: Double = 1.0, timeout: Double = 8, context: ActionContext) async throws -> Bool {
        let isIdle = await waitForUserIdle(quiet: quiet, timeout: timeout, unless: context.shouldAbort)
        try await context.throwIfStopped()
        return isIdle
    }

    private static func waitForUserIdle(quiet: Double, timeout: Double, unless isStopped: () async -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        let quiet = UserActivity.pause(quiet)
        while secondsSinceUserInput() < quiet {
            if Date() > deadline { return false }
            if await isStopped() { return false }
            try? await Task.sleep(for: .seconds(min(0.15, quiet / 4)))
        }
        return true
    }

    static var cursorLocation: CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    /// Left-hand modifier keys, in the order they're pressed.
    static let modifierKeys: [(code: CGKeyCode, flag: CGEventFlags, symbol: String)] = [
        (59, .maskControl, "⌃"), (58, .maskAlternate, "⌥"), (56, .maskShift, "⇧"), (55, .maskCommand, "⌘"),
    ]
    /// Right-hand modifier keys, in the same order.
    static let rightModifierKeys: [(code: CGKeyCode, flag: CGEventFlags, symbol: String)] = [
        (62, .maskControl, "⌃"), (61, .maskAlternate, "⌥"), (60, .maskShift, "⇧"), (54, .maskCommand, "⌘"),
    ]

    /// Posts a key combination as a keyboard would: modifiers down, the key, modifiers up.
    public static func postCombo(keyCode: CGKeyCode, flags: CGEventFlags, source: CGEventSource?) {
        let modifiers = modifierKeys.filter { flags.contains($0.flag) }
        var held: CGEventFlags = []
        for modifier in modifiers {
            held.insert(modifier.flag)
            postKey(modifier.code, down: true, flags: held, source: source)
        }
        postKey(keyCode, down: true, flags: held, source: source)
        postKey(keyCode, down: false, flags: held, source: source)
        for modifier in modifiers.reversed() {
            held.remove(modifier.flag)
            postKey(modifier.code, down: false, flags: held, source: source)
        }
    }

    static func postKey(_ code: CGKeyCode, down: Bool, flags: CGEventFlags, source: CGEventSource?) {
        let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
        markSynthetic(key: true)
    }

    /// Holds Control down as the user would who still holds a shortcut, for trying what that does to input.
    public static func holdControl(for seconds: Double) {
        let source = CGEventSource(stateID: .hidSystemState)
        postKey(59, down: true, flags: .maskControl, source: source)
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            postKey(59, down: false, flags: [], source: source)
        }
    }

    /// Whether the user holds the shortcut they speak with, whose keys are then down on purpose.
    public static let shortcutIsHeld = Mutex(false)

    /// Releases modifier keys macOS reports as held while the user is idle, and returns their
    /// symbols.
    static func releaseStaleModifiers(source: CGEventSource?) -> [String] {
        guard !shortcutIsHeld.withLock({ $0 }) else { return [] }
        guard CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .flagsChanged) > 1 else { return [] }
        let held = (modifierKeys + rightModifierKeys).filter { CGEventSource.keyState(.hidSystemState, key: $0.code) }
        guard !held.isEmpty else { return [] }
        var flags = held.reduce(into: CGEventFlags()) { $0.insert($1.flag) }
        for key in held.reversed() {
            flags.remove(key.flag)
            postKey(key.code, down: false, flags: flags, source: source)
        }
        return held.map(\.symbol)
    }
}

/// The front a run of real-input steps hands from one step to the next: when a step's wait is
/// cut by the same agent's next real-input request, the step leaves its app in front and holds
/// here the app that had the front before it, for the next step to give back when the run ends.
/// What isn't taken within `patience` is given back once the mouse and keyboard are free (see
/// `RealInputSession.giveBackFront(to:from:named:keepFront:)`), or dropped if they aren't free
/// within `busyLimit`.
actor FrontHandOff {
    /// What a step handed on: the app to give the front back to, and the step's app, which it
    /// left in front.
    struct Held: Sendable, Equatable {
        var previous: pid_t
        var target: pid_t
        var targetName: String
    }

    static let shared = FrontHandOff()
    /// How long a held front waits for the next step to take it.
    static let patience: Duration = .milliseconds(1500)
    /// How long an untaken front waits for another session's turn to end before it is dropped.
    static let busyLimit: Duration = .seconds(30)

    private var held: [String: (id: UUID, front: Held)] = [:]

    /// Holds `front` for the agent `owner`, replacing whatever it held.
    func hold(_ front: Held, for owner: String) {
        let id = UUID()
        held[owner] = (id, front)
        Task { await self.expire(owner, id: id) }
    }

    /// What `owner` held, now no longer held; nil when nothing was.
    func take(for owner: String) -> Held? {
        held.removeValue(forKey: owner)?.front
    }

    /// Gives back the front held as `id` for `owner` if nobody takes it within `patience`.
    private func expire(_ owner: String, id: UUID) async {
        try? await Task.sleep(for: Self.patience)
        let deadline = ContinuousClock.now + Self.busyLimit
        while held[owner]?.id == id {
            let free = await RealInput.Lease.shared.status().holder == nil
            guard let entry = held[owner], entry.id == id else { return }
            if free {
                held[owner] = nil
                _ = await RealInputSession.giveBackFront(to: entry.front.previous, from: entry.front.target, named: entry.front.targetName)
                return
            }
            if ContinuousClock.now >= deadline {
                held[owner] = nil
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}

/// The window a drag ends in when it isn't the one it starts in, and that window's app.
struct DropTarget {
    var app: AppRef
    var window: WindowService.Window
}

/// The window under a screen point: its app and window server ID.
struct WindowHit: Equatable {
    var pid: pid_t
    var appName: String
    var windowID: CGWindowID
}

/// One foreground step with real input: holds the lease from bringing the app forward until the
/// result has settled, checks the user is idle and the target is really under the point, aborts if
/// the user moves the mouse, types or stops the agent, puts the cursor back, and gives the front
/// back to the app that had it.
final class RealInputSession {
    enum Button { case left, right, middle }

    let app: AppRef
    /// The window the action starts in.
    let window: WindowService.Window?
    let context: ActionContext
    /// Whether the session only types, leaving the cursor alone.
    private let keyboardOnly: Bool
    private let savedCursor: CGPoint
    /// Where the session's events have put the cursor.
    private var trail: CursorTrail
    /// When the session started; keys pressed after it, other than the harness's, are the user's.
    private let started = Date()
    /// Where an unfinished drag started; ending the session there cancels the drag instead of dropping.
    private var dragStart: CGPoint?
    private let source = CGEventSource(stateID: .hidSystemState)
    private var buttonDown: (Button, CGPoint)?
    /// Modifiers held for a click or drag, released at the end.
    private var heldFlags: CGEventFlags = []
    /// Things the caller should pass on in its result.
    private(set) var notices: [Notice] = []
    /// The session's turn with the mouse and keyboard.
    private let token: UUID
    /// The app that was frontmost before the session brought its app forward.
    private var previousFront: pid_t?
    /// Whether the session waited for another to finish, so a picture taken before it started
    /// may be out of date.
    private(set) var waited = false
    private var finished = false

    private init(app: AppRef, window: WindowService.Window?, context: ActionContext, keyboardOnly: Bool, token: UUID) {
        self.token = token
        self.app = app
        self.window = window
        self.context = context
        self.keyboardOnly = keyboardOnly
        savedCursor = RealInput.cursorLocation
        trail = CursorTrail(resting: [savedCursor] + [RealInput.lastWarpedCursor].compactMap { $0 })
    }

    /// Starts a session: takes the lease, waits for the user to be idle, releases stale modifiers
    /// and brings the app to the front, with a drag's `drop` window right behind it. When the
    /// agent's previous step handed the front on (see `FrontHandOff`) and its app is still in
    /// front, the app to give the front back to is the one that had it before that step;
    /// otherwise what was handed on is dropped. If the session can't start after taking it, it is
    /// held again so it is given back.
    static func begin(
        app: AppRef, window: WindowService.Window?, context: ActionContext, keyboard: Bool, drop: DropTarget? = nil
    ) async throws -> RealInputSession {
        if context.backgroundOnly {
            throw PolicyEnforcer.backgroundOnly("step needs the real \(keyboard ? "keyboard" : "mouse"), which it doesn't use")
        }
        if let window, window.info.otherSpace == true {
            throw RPCError(code: RPCErrorCode.failed, message: WindowService.otherSpaceRealInputMessage(window.info))
        }
        try WindowService.requireAccessibility()
        guard CGPreflightPostEventAccess() else {
            throw RPCError(code: RPCErrorCode.permissionMissing, message: "\(HarnessProduct.displayName) can't post input events; ask the user to check Accessibility in `\(HarnessProduct.commandName) doctor`.")
        }
        try ScreenLock.check()
        if keyboard, Permissions.secureInputEnabled {
            throw RPCError(code: RPCErrorCode.failed, message: "Secure Input is on (a password field has focus), so macOS blocks synthetic typing.")
        }
        if keyboard, await MainActor.run(body: { NSApplication.shared.keyWindow?.styleMask.contains(.nonactivatingPanel) == true }) {
            throw RPCError(code: RPCErrorCode.failed, message: "The user has the keyboard in a window of \(HarnessProduct.displayName)'s own, so nothing was typed. Try again in a moment.")
        }
        let grant = try await RealInput.Lease.shared.acquire(owner: context.owner, name: context.ownerName)
        var handedOn: FrontHandOff.Held?
        do {
            guard try await RealInput.waitForUserIdle(context: context) else {
                throw RPCError(code: RPCErrorCode.failed, message: "The user is using the mouse or keyboard, so no real input was sent. Try again in a moment.")
            }
            if await context.shouldAbort() {
                throw RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped this agent.")
            }
            let session = RealInputSession(app: app, window: window, context: context, keyboardOnly: keyboard, token: grant.token)
            session.waited = grant.wait != nil
            if let wait = grant.wait, wait.seconds >= 0.3 {
                session.notices.append(Notice(
                    kind: "waitedForInput",
                    message: String(format: "Waited %.1f s for %@ to finish with the mouse and keyboard.", wait.seconds, wait.behind)
                ))
            }
            let front = await AppControl.frontmostPID()
            handedOn = await FrontHandOff.shared.take(for: context.owner)
            session.previousFront = frontToGiveBack(front: front, target: app.pid, handedOn: handedOn, own: getpid())
            let released = RealInput.releaseStaleModifiers(source: session.source)
            if !released.isEmpty {
                session.notices.append(Notice(kind: "modifiers", message: "macOS reported \(released.joined()) as held with no key pressed (a lost key-up); released it first so input isn't read as shortcuts."))
            }
            try await session.bringToFront(window: window, drop: drop)
            return session
        } catch {
            if let handedOn { await FrontHandOff.shared.hold(handedOn, for: context.owner) }
            await RealInput.Lease.shared.release(grant.token)
            throw error
        }
    }

    /// The app a session gives the front back to when it ends: the one that had it before the
    /// step that handed it on, when that step's app is still `front`; otherwise `front`, unless
    /// that is the session's own app or `own`, the helper.
    static func frontToGiveBack(front: pid_t?, target: pid_t, handedOn: FrontHandOff.Held?, own: pid_t) -> pid_t? {
        if let handedOn, front == handedOn.target {
            return handedOn.previous == target ? nil : handedOn.previous
        }
        return front == target || front == own ? nil : front
    }

    /// Releases any held button and modifiers and puts the cursor back where the user left it. The
    /// session keeps the lease until `finish`.
    func end(restoreCursor: Bool = true) async {
        if let (button, point) = buttonDown {
            if let start = dragStart {
                RealInput.postKey(53, down: true, flags: [], source: source)
                RealInput.postKey(53, down: false, flags: [], source: source)
                post(type: dragType(button), at: start, button: button)
                post(type: upType(button), at: start, button: button)
                dragStart = nil
            } else {
                post(type: upType(button), at: point, button: button)
            }
        }
        releaseModifiers()
        if restoreCursor, !keyboardOnly {
            RealInput.warpCursor(to: savedCursor)
        }
    }

    /// Ends the foreground step once its result has settled: gives the front back to the app
    /// that had it (unless `keepFront`, a menu is open, someone else took the front, or the user
    /// is typing) and hands the turn to the next session in line, or, with `holdOpenMenu`, keeps
    /// it while a menu the step opened stays open. Returns a notice when it gave the front back.
    /// With `handingOn`, when the step's wait was cut by the agent's next real-input request, the
    /// step's app stays in front if it still is, and the app to give the front back to is held in
    /// `FrontHandOff` for that request; the turn is handed on all the same.
    @discardableResult
    func finish(keepFront: Bool = false, holdOpenMenu: Bool = false, handingOn: Bool = false) async -> Notice? {
        guard !finished else { return nil }
        finished = true
        let notice: Notice?
        if handingOn, let previous = previousFront,
           Self.handsOnFront(previous: previous, frontmost: await AppControl.frontmostPID(), target: app.pid, keepFront: keepFront) {
            await FrontHandOff.shared.hold(FrontHandOff.Held(previous: previous, target: app.pid, targetName: app.name), for: context.owner)
            notice = nil
        } else {
            notice = await giveBackFront(keepFront: keepFront)
        }
        await RealInput.Lease.shared.finish(token, holdingMenuOf: holdOpenMenu ? app.pid : nil)
        return notice
    }

    private func giveBackFront(keepFront: Bool) async -> Notice? {
        guard let previous = previousFront else { return nil }
        return await Self.giveBackFront(to: previous, from: app.pid, named: app.name, keepFront: keepFront)
    }

    /// Gives the front back to the app `previous` after a step that brought `target`, named
    /// `targetName`, forward, when `shouldGiveBackFront` says to, `previous` still runs and the
    /// user isn't typing; returns the notice saying so, or nil when it left the front as it is.
    static func giveBackFront(to previous: pid_t, from target: pid_t, named targetName: String, keepFront: Bool = false) async -> Notice? {
        let menuOpen = MenuExtras.menuOnScreen(pid: target)
        guard shouldGiveBackFront(
            previous: previous, frontmost: await AppControl.frontmostPID(), target: target, menuOpen: menuOpen, keepFront: keepFront
        ), let running = NSRunningApplication(processIdentifier: previous), !running.isTerminated,
              (try? await UserActivity.guardFocusChange(for: running.localizedName ?? "the previous app")) != nil else { return nil }
        _ = AX.set(AX.application(previous), "AXFrontmost", kCFBooleanTrue)
        return Notice(kind: "frontRestored", message: "Gave the front back to \(running.localizedName ?? "the app that had it"); \(targetName) stays as it is behind it.")
    }

    /// Whether a step whose wait was cut by the agent's next real-input request leaves its app in
    /// front for that request instead of giving the front back: it brought the app forward from
    /// another, the app is still in front, and the action didn't ask to keep the front anyway.
    static func handsOnFront(previous: pid_t, frontmost: pid_t?, target: pid_t, keepFront: Bool) -> Bool {
        previous != target && !keepFront && frontmost == target
    }

    /// Whether to give the front back after a step: the session brought its app forward, it's
    /// still in front, no menu is open in it, and the action didn't ask to keep it there.
    static func shouldGiveBackFront(previous: pid_t?, frontmost: pid_t?, target: pid_t, menuOpen: Bool, keepFront: Bool) -> Bool {
        guard let previous, previous != target, !keepFront, !menuOpen else { return false }
        return frontmost == target
    }

    private func bringToFront(window: WindowService.Window?, drop: DropTarget?) async throws {
        if let drop {
            try await raise(drop.app, window: drop.window)
            if drop.app.pid != app.pid { await waitUntilFrontmost(drop.app.pid) }
        }
        try await raise(app, window: window)
        try? await Task.sleep(for: .milliseconds(250))
        guard await AppControl.frontmostPID() == app.pid else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) couldn't be brought to the front (a system dialog may be in the way), so no real input was sent.")
        }
        if let window, !window.isSimulator {
            let deadline = Date().addingTimeInterval(1.5)
            while !WindowService.isDrawnFull(window.info), Date() < deadline {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard WindowService.isDrawnFull(window.info) else {
                throw RPCError(
                    code: RPCErrorCode.failed,
                    message: "\(app.name)'s window is drawn smaller than its frame, as in Stage Manager's strip, and didn't come back to full size, so no real input was sent. press and clicks in the background reach it there; or click its thumbnail first."
                )
            }
        }
    }

    /// Activates `owner` (once the user stops typing) and raises its window above its others.
    private func raise(_ owner: AppRef, window: WindowService.Window?) async throws {
        if await AppControl.frontmostPID() != owner.pid {
            try await UserActivity.guardFocusChange(for: owner.name)
            _ = AX.set(AX.application(owner.pid), "AXFrontmost", kCFBooleanTrue)
        }
        if let window {
            if window.info.minimized { _ = AX.set(window.element, "AXMinimized", kCFBooleanFalse) }
            _ = AX.perform(window.element, "AXRaise")
        }
    }

    private func waitUntilFrontmost(_ pid: pid_t, timeout: Double = 1) async {
        let deadline = Date().addingTimeInterval(timeout)
        while await AppControl.frontmostPID() != pid, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        try? await Task.sleep(for: .milliseconds(100))
    }

    /// Throws unless `point` is on a screen and a click there would reach the target app; `verb`
    /// says what didn't happen when it wouldn't. With `menuExtra`, a point in the menu bar is taken
    /// as reaching the extra drawn there whatever accessibility finds at it, since it places extras
    /// macOS hid behind « where the ones it shows are drawn.
    func checkTarget(_ point: CGPoint, doing verb: String = "clicked", menuExtra: Bool = false) throws {
        guard NSScreen.screens.contains(where: { Self.cgFrame(of: $0).contains(point) }) else {
            throw RPCError(code: RPCErrorCode.failed, message: "(\(Int(bounded: point.x)), \(Int(bounded: point.y))) isn't on any screen.")
        }
        if let info = window?.info { try Self.checkShown(point, in: info, doing: verb) }
        let own = OwnWindows.cover(at: point)
        if own == .window {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "(\(Int(bounded: point.x)), \(Int(bounded: point.y))) is covered by a window of \(HarnessProduct.displayName)'s own, which is for the user, so nothing was \(verb)."
            )
        }
        if menuExtra, Self.inMenuBar(point) { return }
        var hit: AXUIElement?
        var pid: pid_t = 0
        if own == .none, AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
           let hit, AXUIElementGetPid(hit, &pid) == .success, pid != getpid() {
            if pid == app.pid { return }
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "another app"
            throw RPCError(code: RPCErrorCode.failed, message: "(\(Int(bounded: point.x)), \(Int(bounded: point.y))) is covered by \(name), so nothing was \(verb).")
        }
        let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        for window in windows {
            guard let owner = window[kCGWindowOwnerPID as String] as? pid_t, owner != getpid(),
                  (window[kCGWindowLayer as String] as? Int ?? 0) == 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let rect = CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            guard rect.contains(point) else { continue }
            if owner == app.pid { return }
            let name = window[kCGWindowOwnerName as String] as? String ?? "another app"
            throw RPCError(code: RPCErrorCode.failed, message: "(\(Int(bounded: point.x)), \(Int(bounded: point.y))) is covered by \(name), so nothing was \(verb).")
        }
        throw RPCError(code: RPCErrorCode.failed, message: "No window of \(app.name) is under (\(Int(bounded: point.x)), \(Int(bounded: point.y))).")
    }

    /// Throws unless `point` is on a screen and the window under it is the drop window, so a drop
    /// there lands in it rather than in something covering it.
    func checkDrop(_ point: CGPoint, on drop: DropTarget) throws {
        let onScreen = NSScreen.screens.contains { Self.cgFrame(of: $0).contains(point) }
        if onScreen { try Self.checkShown(point, in: drop.window.info, doing: "dragged") }
        if let refusal = Self.dropRefusal(
            at: point, onScreen: onScreen, hit: onScreen ? Self.windowHit(at: point) : nil,
            destination: drop.window.info, source: window?.info, actor: app
        ) {
            throw RPCError(code: RPCErrorCode.failed, message: refusal)
        }
    }

    /// Throws when `point`, inside `window`, is on a part of it macOS doesn't show.
    static func checkShown(_ point: CGPoint, in window: WindowInfo, doing verb: String) throws {
        guard isHiddenOnOtherDisplay(
            point, window: window.frame.cgRect, screens: NSScreen.screens.map(cgFrame), separateSpaces: NSScreen.screensHaveSeparateSpaces
        ) else { return }
        let x = Int(bounded: (point.x - window.frame.x).rounded())
        let y = Int((point.y - window.frame.y).rounded())
        throw RPCError(
            code: RPCErrorCode.failed,
            message: "(\(x), \(y)) in \(window.app.name)'s window is on another display, where macOS doesn't show that part of the window: with a separate Space for each display, a window shows only on the display holding most of it. Nothing was \(verb); move the window onto one display (window move) and try again."
        )
    }

    /// Whether `point`, inside `window`, is on a display other than the one holding most of the
    /// window, where macOS doesn't draw the window while each display has its own Spaces.
    static func isHiddenOnOtherDisplay(_ point: CGPoint, window: CGRect, screens: [CGRect], separateSpaces: Bool) -> Bool {
        guard separateSpaces, window.contains(point),
              let home = screens.max(by: { $0.intersection(window).area < $1.intersection(window).area }),
              home.intersection(window).area > 0 else { return false }
        return !home.contains(point)
    }

    /// Why a drop at a global point wouldn't land in `destination`, given the window under it, or
    /// nil when it would. `source` is the window the drag starts in and `actor` its app.
    static func dropRefusal(
        at point: CGPoint, onScreen: Bool, hit: WindowHit?, destination: WindowInfo, source: WindowInfo?, actor: AppRef
    ) -> String? {
        let x = Int(bounded: (point.x - destination.frame.x).rounded())
        let y = Int((point.y - destination.frame.y).rounded())
        let place = "The drop point (\(x), \(y)) in \(destination.name(besides: actor))"
        guard onScreen else { return "\(place) isn't on any screen, so nothing was dragged." }
        guard let hit else {
            return "\(place) has no window under it (\(destination.app.name) may be hidden, or the window on another Space), so nothing was dragged."
        }
        if hit.pid == destination.app.pid, hit.windowID == destination.id { return nil }
        if let source, hit.pid == source.app.pid, hit.windowID == source.id {
            return "\(place) is covered by the window the drag starts in, so nothing was dragged; move the windows apart (window move) and try again."
        }
        if hit.pid == destination.app.pid {
            return "\(place) is covered by another \(hit.appName) window (\(hit.windowID)), so nothing was dragged."
        }
        return "\(place) is covered by \(hit.appName), so nothing was dragged; move the windows apart (window move) and try again."
    }

    /// The app window under a global point, ignoring the harness's own overlays; nil when there's none.
    static func windowHit(at point: CGPoint) -> WindowHit? {
        let own = OwnWindows.cover(at: point)
        if own == .window { return WindowHit(pid: getpid(), appName: HarnessProduct.displayName, windowID: 0) }
        var hit: AXUIElement?
        var pid: pid_t = 0
        if own == .none, AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
           let hit, AXUIElementGetPid(hit, &pid) == .success, pid != getpid(),
           let window = topLevelWindow(of: hit), let id = WindowService.windowID(of: window) {
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "another app"
            return WindowHit(pid: pid, appName: name, windowID: id)
        }
        let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        for window in windows {
            guard let owner = window[kCGWindowOwnerPID as String] as? pid_t, owner != getpid(),
                  (window[kCGWindowLayer as String] as? Int ?? 0) == 0,
                  let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = window[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let rect = CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            guard rect.contains(point) else { continue }
            return WindowHit(pid: owner, appName: window[kCGWindowOwnerName as String] as? String ?? "another app", windowID: id)
        }
        return nil
    }

    /// The window an element is in, as its app lists it: past sheets, drawers and popovers.
    static func topLevelWindow(of element: AXUIElement) -> AXUIElement? {
        var current = AX.element(element, "AXWindow") ?? element
        for _ in 0..<64 {
            guard let parent = AX.element(current, "AXParent") else {
                return AX.role(current) == "AXWindow" ? current : nil
            }
            if AX.role(parent) == "AXApplication" { return current }
            current = parent
        }
        return nil
    }

    /// Throws if the user stopped the agent, moved the mouse, typed or brought another app to the
    /// front; puts the cursor back when the system moved it back to where it rested.
    func checkInterruption() async throws {
        if await context.shouldAbort() { throw Self.stoppedPartway }
        if let cursor = CGEvent(source: nil)?.location {
            switch trail.place(of: cursor) {
            case .moved:
                throw RPCError(code: RPCErrorCode.failed, message: "The user moved the mouse, so the action stopped partway.")
            case .resting:
                if let latest = trail.latest { move(to: latest) }
            case .placed, .behind:
                break
            }
        }
        if RealInput.userTyped(after: started) {
            try? await Task.sleep(for: .milliseconds(150))
            if await context.shouldAbort() { throw Self.stoppedPartway }
            throw RPCError(code: RPCErrorCode.failed, message: "The user typed, so the action stopped partway.")
        }
        if await AppControl.frontmostPID() != app.pid {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) stopped being frontmost, so the action stopped partway.")
        }
    }

    private static var stoppedPartway: RPCError {
        RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped this agent partway through the action.")
    }

    func move(to point: CGPoint) {
        post(type: buttonDown.map { dragType($0.0) } ?? .mouseMoved, at: point, button: buttonDown?.0 ?? .left)
    }

    func click(at point: CGPoint, button: Button = .left, count: Int = 1, flags: CGEventFlags = [], menuExtra: Bool = false) async throws {
        try checkTarget(point, menuExtra: menuExtra)
        move(to: point)
        try await pause(0.05)
        pressModifiers(flags)
        defer { releaseModifiers() }
        for index in 1...max(1, count) {
            post(type: downType(button), at: point, button: button, clickState: index, flags: flags)
            buttonDown = (button, point)
            post(type: upType(button), at: point, button: button, clickState: index, flags: flags)
            buttonDown = nil
            if index < count { try await pause(0.06) }
        }
    }

    /// Holds the left button down at a point for `hold` seconds: a long press.
    func press(at point: CGPoint, hold: Double, flags: CGEventFlags = []) async throws {
        try checkTarget(point, doing: "pressed")
        move(to: point)
        try await pause(0.05)
        pressModifiers(flags)
        defer { releaseModifiers() }
        post(type: .leftMouseDown, at: point, button: .left, clickState: 1, flags: flags)
        buttonDown = (.left, point)
        try await pause(hold)
        post(type: .leftMouseUp, at: point, button: .left, clickState: 1, flags: flags)
        buttonDown = nil
    }

    /// Presses at `start`, moves to `end` and releases there; with `drop`, `end` must be in that window.
    func drag(
        from start: CGPoint, to end: CGPoint, hold: Double, duration: Double, flags: CGEventFlags = [], drop: DropTarget? = nil
    ) async throws {
        try checkTarget(start, doing: "dragged")
        if let drop {
            try checkDrop(end, on: drop)
        } else if let info = window?.info, info.frame.cgRect.contains(end) {
            try checkTarget(end, doing: "dragged")
        }
        move(to: start)
        try await pause(0.08)
        try await checkInterruption()
        pressModifiers(flags)
        defer { releaseModifiers() }
        post(type: .leftMouseDown, at: start, button: .left, clickState: 1, flags: flags)
        buttonDown = (.left, start)
        dragStart = start
        try await pause(max(hold, 0.05))
        let steps = max(12, Int(bounded: duration / 0.016))
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let eased = t * t * (3 - 2 * t)
            let point = CGPoint(x: start.x + (end.x - start.x) * eased, y: start.y + (end.y - start.y) * eased)
            try await checkInterruption()
            post(type: .leftMouseDragged, at: point, button: .left, flags: flags)
            buttonDown = (.left, point)
            try await Task.sleep(for: .seconds(duration / Double(steps)))
        }
        try await pause(0.12)
        post(type: .leftMouseUp, at: end, button: .left, clickState: 1, flags: flags)
        buttonDown = nil
        dragStart = nil
    }

    func hover(at point: CGPoint, dwell: Double) async throws {
        try checkTarget(point, doing: "hovered over")
        move(to: point)
        let deadline = Date().addingTimeInterval(dwell)
        while Date() < deadline {
            try await pause(0.1)
        }
    }

    /// Scrolls by `dx`, `dy` pixels at `point`, which must reach the app, or `drop`'s window when given.
    func scroll(at point: CGPoint, dx: Double, dy: Double, drop: DropTarget? = nil) async throws {
        if let drop { try checkDrop(point, on: drop) } else { try checkTarget(point, doing: "scrolled") }
        move(to: point)
        try await pause(0.05)
        let steps = BackgroundClick.wheelSteps(dx: dx, dy: dy)
        for step in steps {
            let event = CGEvent(
                scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                wheel1: step.dy, wheel2: step.dx, wheel3: 0
            )
            event?.location = point
            event?.flags = heldFlags
            event?.post(tap: .cghidEventTap)
            RealInput.markSynthetic()
            try await pause(0.016)
        }
    }

    func key(_ combo: KeyCombo) async throws {
        try await checkFrontmost()
        RealInput.postCombo(keyCode: combo.keyCode, flags: combo.flags, source: source)
    }

    func type(_ text: String) async throws {
        for (index, unit) in text.utf16.enumerated() {
            if index % 20 == 0 { try await checkFrontmost() }
            for keyDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: keyDown)
                var character = unit
                event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &character)
                event?.flags = []
                event?.post(tap: .cghidEventTap)
            }
            RealInput.markSynthetic(key: true)
            try await Task.sleep(for: .milliseconds(8))
        }
    }

    private func checkFrontmost() async throws {
        if await context.shouldAbort() {
            throw RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped this agent partway through typing.")
        }
        guard await AppControl.frontmostPID() == app.pid else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) stopped being frontmost, so typing stopped (keys would have gone elsewhere).")
        }
    }

    private func pressModifiers(_ flags: CGEventFlags) {
        for modifier in RealInput.modifierKeys where flags.contains(modifier.flag) && !heldFlags.contains(modifier.flag) {
            heldFlags.insert(modifier.flag)
            RealInput.postKey(modifier.code, down: true, flags: heldFlags, source: source)
        }
    }

    private func releaseModifiers() {
        guard !heldFlags.isEmpty else { return }
        for modifier in RealInput.modifierKeys.reversed() where heldFlags.contains(modifier.flag) {
            heldFlags.remove(modifier.flag)
            RealInput.postKey(modifier.code, down: false, flags: heldFlags, source: source)
        }
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
        try await checkInterruption()
    }

    private func post(type: CGEventType, at point: CGPoint, button: Button, clickState: Int = 0, flags: CGEventFlags = []) {
        let mouseButton: CGMouseButton = switch button {
        case .left: .left
        case .right: .right
        case .middle: .center
        }
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: mouseButton) else { return }
        if clickState > 0 { event.setIntegerValueField(.mouseEventClickState, value: Int64(clickState)) }
        event.flags = flags.union(heldFlags)
        event.post(tap: .cghidEventTap)
        RealInput.markSynthetic()
        trail.post(point)
    }

    private func downType(_ button: Button) -> CGEventType {
        switch button { case .left: .leftMouseDown; case .right: .rightMouseDown; case .middle: .otherMouseDown }
    }

    private func upType(_ button: Button) -> CGEventType {
        switch button { case .left: .leftMouseUp; case .right: .rightMouseUp; case .middle: .otherMouseUp }
    }

    private func dragType(_ button: Button) -> CGEventType {
        switch button { case .left: .leftMouseDragged; case .right: .rightMouseDragged; case .middle: .otherMouseDragged }
    }

    /// The screen's frame in event coordinates, top-left origin of the primary display.
    /// Whether `point`, in global display coordinates, is in the menu bar at the top of its screen.
    static func inMenuBar(_ point: CGPoint) -> Bool {
        NSScreen.screens.contains { screen in
            let frame = cgFrame(of: screen)
            let height = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
            return frame.contains(point) && point.y < frame.minY + height
        }
    }

    static func cgFrame(of screen: NSScreen) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
    }
}
