import Foundation
import HarnessCore
import HarnessProtocol
import HarnessWayland

/// Keeps the modifiers that the user holds out of the input Otto sends. GNOME and KDE have one state of the keys for the
/// whole seat and count each key over all devices, so no other device can let go of one that is held: a scroll with
/// Control down zooms, and a click is another click. Real input waits until they are up.
public actor HeldKeys {
    public static let shared = HeldKeys()

    /// How long things take.
    struct Times {
        /// How long an agent's step waits for the user to let go before it is refused.
        var agents: Duration = .seconds(2)
        /// How long what the user asked for waits, who may go on speaking with the keys down.
        var persons: Duration = .seconds(120)
        /// How often the keys are looked at while they are down.
        var interval: Duration = .milliseconds(10)
        /// After how long the user is told that something waits for them.
        var moment: Duration = .milliseconds(600)
    }

    /// How long after the desktop said that the shortcut was let go of its modifiers may still be down, where nothing
    /// else tells.
    static let trailing: Duration = .milliseconds(300)

    private let times: Times
    private var onWait: (@Sendable (Bool) async -> Void)?
    /// How often what waits for the user was dropped.
    private var drops = 0
    private var keystate: WaylandKeystate?
    /// When KWin was last found not to tell Otto which keys are down.
    private var refused: ContinuousClock.Instant?

    init(times: Times = Times()) { self.times = times }

    /// Has `onWait` told when something the user asked for has waited for them for a moment, and when that is over.
    public func start(onWait: @escaping @Sendable (Bool) async -> Void) { self.onWait = onWait }

    /// Drops what the user asked for and waits for them, since they stopped it.
    public func drop() { drops += 1 }

    /// Waits until the user holds no modifier that would get into what is sent on `compositor`, and says whether it had
    /// to. Throws when they go on holding one, and when what waits is dropped or `isStopped`.
    @discardableResult
    func untilUp(on compositor: any Compositor, isStopped: @Sendable () async -> Bool = { false }) async throws -> Bool {
        try await untilUp(isPersons: RequestCaller.owner == CallerIdentity.personKey, isStopped: isStopped) { await compositor.holdsModifiers() }
    }

    /// The same, with `isHeld` saying whether one is held.
    func untilUp(isPersons: Bool, isStopped: @Sendable () async -> Bool = { false }, isHeld: @Sendable () async -> Bool) async throws -> Bool {
        guard await isHeld() else { return false }
        let (started, dropped) = (ContinuousClock.now, drops)
        var isTold = false
        var failure: RPCError?
        while await isHeld() {
            let passed = ContinuousClock.now - started
            if isPersons, drops != dropped { failure = Self.dropped }
            if await isStopped() { failure = LinuxDesktop.stoppedBefore }
            if passed >= (isPersons ? times.persons : times.agents) { failure = isPersons ? Self.keptOn : Self.inUse }
            if failure != nil { break }
            if isPersons, !isTold, passed >= times.moment {
                isTold = true
                await onWait?(true)
            }
            try? await Task.sleep(for: times.interval)
        }
        if isTold { await onWait?(false) }
        if let failure { throw failure }
        return true
    }

    /// Whether KWin says that a modifier is down; nil when it doesn't tell Otto.
    func kwinHolds() async -> Bool? {
        if let keystate, !keystate.isClosed, let isHeld = try? await keystate.isHeld() { return isHeld }
        guard refused.map({ .now - $0 > .seconds(30) }) ?? true, let connection = try? WaylandConnection.connect() else { return nil }
        do {
            let made = try await WaylandKeystate.make(on: connection)
            keystate = made
            return try await made.isHeld()
        } catch {
            connection.close()
            if case WaylandError.missingGlobal = error { refused = .now }
            return nil
        }
    }

    static let inUse = RPCError(
        code: RPCErrorCode.inputBusy,
        message: "The user holds a key such as Control or Shift, which would change what a click, a scroll or a key does, so nothing was done. Try again in a moment, or use press, set or type, which need no mouse or keyboard."
    )
    static let keptOn = RPCError(code: RPCErrorCode.inputBusy, message: "The keys were held for too long, so nothing was done.")
    static let dropped = RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped it before anything was done.")
}

extension LinuxDesktop {
    /// What `find` finds for a step with real input. While the user holds keys that would get into it, it waits for them
    /// and finds it anew; not for what `needsInput` says needs none.
    static func onceKeysAreUp<Found>(
        context: ActionContext, needsInput: (Found) -> Bool = { _ in true }, _ find: () async throws -> Found
    ) async throws -> Found {
        let found = try await find()
        guard !context.isDryRun, needsInput(found), let compositor = await Compositors.current() else { return found }
        return try await HeldKeys.shared.untilUp(on: compositor, isStopped: context.shouldAbort) ? try await find() : found
    }
}
