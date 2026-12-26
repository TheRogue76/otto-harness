#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Foundation
import HarnessProtocol
import Synchronization

/// The wait for a window to settle after an action that has answered: where it is, and how a later
/// request ends it, hurries it or waits for it.
public final class SettlingWait: Sendable {
    /// The app and the windows that may still be changing.
    struct Place: Sendable {
        var app: AppRef
        /// The windows' IDs; none when it may be any window of the app.
        var windows: Set<UInt32>
    }

    private struct State {
        var place: Place?
        var began: ContinuousClock.Instant?
        var usesRealInput = false
        var cut = false
        var cutForRealInput = false
        var hurried = false
        var hasShown = false
        var settled = false
        var concluded = false
        var finished = false
    }

    /// The most a request waits for another's window to settle.
    static let patience = Duration.seconds(10)

    /// The instance key of the agent that acted.
    let owner: String
    /// The app as the action named it.
    let query: String?
    private let windows: SettlingWindows
    private let state = Mutex(State())

    /// A wait of `owner`'s, which requests on other connections find in `windows` once it says
    /// where it is.
    init(owner: String, query: String? = nil, in windows: SettlingWindows = .shared) {
        self.owner = owner
        self.query = query
        self.windows = windows
    }

    /// Starts a wait of `owner`'s in `app`, in `window` or in any of its windows, that ends when
    /// `settle` returns; for an action that gives no early reply of its own.
    public static func start(owner: String, app: AppRef, window: UInt32?, settle: @escaping @Sendable (SettlingWait) async -> Void) {
        let wait = SettlingWait(owner: owner)
        wait.begin(in: app, window: window)
        Task {
            await settle(wait)
            wait.markSettled()
            wait.finish()
        }
    }

    /// Says which window is settling from now on, nil for any of the app's, and whether the action
    /// used the real mouse or keyboard.
    public func begin(in app: AppRef, window: UInt32?, usingRealInput: Bool = false) {
        let isRunning = state.withLock { state in
            state.place = Place(app: app, windows: Set([window].compactMap(\.self)))
            state.began = .now
            state.usesRealInput = usingRealInput
            return !state.finished
        }
        if isRunning { windows.add(self) }
    }

    /// Adds windows the action opened to those that may still be changing.
    public func spread(to opened: some Sequence<UInt32>) {
        state.withLock { state in
            if state.place?.windows.isEmpty == false { state.place?.windows.formUnion(opened) }
        }
    }

    /// Says that what follows from the action has shown (see `Settle.hasConsequence`).
    public func markShown() {
        state.withLock { $0.hasShown = true }
    }

    /// Says that the window has been read as settled, though the wait may go on for its pixels.
    public func markSettled() {
        state.withLock { if !$0.cut { $0.settled = true } }
    }

    /// Says that what the action did is known and the window is as it leaves it, so that whoever
    /// reads it may, though the action still has the front or the like to give back.
    public func conclude() {
        state.withLock { $0.concluded = true }
    }

    /// Whether another action ended the wait.
    public var isCut: Bool { state.withLock { $0.cut } }

    /// Whether the wait was ended by a request that itself asks for the real mouse or keyboard,
    /// so whoever holds the front for this action may leave it where it is for that request.
    public var isCutForRealInput: Bool { state.withLock { $0.cut && $0.cutForRealInput } }

    /// Whether a request that only reads waits for the window, so whatever follows the reads that
    /// tell whether it has settled is to be skipped.
    public var isHurried: Bool { state.withLock { $0.hurried } }

    var isFinished: Bool { state.withLock { $0.finished } }
    var usesRealInput: Bool { state.withLock { $0.usesRealInput } }
    var hasPlace: Bool { state.withLock { $0.place != nil } }

    /// Whether another request ended the wait or waits for the window.
    public var isWanted: Bool { state.withLock { $0.cut || $0.hurried } }

    var isConcluded: Bool { state.withLock { $0.concluded || $0.finished } }

    /// The action, while something of it may still be on its way: until `Unsettled.limit` after it,
    /// and longer when the wait was cut before the window had settled.
    var unsettled: Unsettled? {
        state.withLock { state in
            guard let began = state.began else { return nil }
            let isCutShort = state.cut && !state.settled
            guard isCutShort || ContinuousClock.now - began < Unsettled.limit else { return nil }
            return Unsettled(since: began, hasShown: state.hasShown, hasSettled: !isCutShort)
        }
    }

    /// The process the action was in, when it named its app as `query` and that process still runs.
    func pid(for query: String) -> Int32? {
        guard self.query == query, let pid = state.withLock({ $0.place?.app.pid }) else { return nil }
        return kill(pid, 0) == 0 || errno == EPERM ? pid : nil
    }

    /// Whether the action was less than `Unsettled.limit` ago.
    var isRecent: Bool {
        guard let began = state.withLock({ $0.began }) else { return false }
        return ContinuousClock.now - began < Unsettled.limit
    }

    /// Whether what `asked` names may still be changing.
    func isIn(_ asked: SettlingWindows.Asked) -> Bool {
        guard let place = state.withLock({ $0.place }), asked.names(place.app) else { return false }
        return place.windows.isEmpty || asked.window.map(place.windows.contains) ?? true
    }

    /// Ends the wait: the action reads once more and finishes. `forRealInput` says the request
    /// that ended it asks for the real mouse or keyboard (see `isCutForRealInput`).
    func cut(forRealInput: Bool = false) {
        state.withLock { state in
            if !state.cut { state.cutForRealInput = forRealInput }
            state.cut = true
        }
    }

    /// Asks the action to finish the reads that tell whether the window has settled and skip what
    /// comes after them.
    func hurry() {
        state.withLock { $0.hurried = true }
    }

    /// Ends the wait for everyone who waits for it.
    func finish() {
        state.withLock { $0.finished = true }
        windows.remove(self)
    }

    /// Waits for `duration`, returning as soon as the wait is cut, or hurried too when
    /// `wakingWhenHurried`.
    public func sleep(for duration: Duration, wakingWhenHurried: Bool = false) async {
        await poll(for: duration) { self.isCut || (wakingWhenHurried && self.isHurried) }
    }

    /// Returns once the action has finished with everything it gives back, or after `patience`.
    func ended(within patience: Duration = SettlingWait.patience) async {
        await poll(for: patience) { self.isFinished }
    }

    /// Returns once the window may be read, or after `patience`.
    func readable(within patience: Duration = SettlingWait.patience) async {
        await poll(for: patience) { self.isConcluded }
    }

    private func poll(for duration: Duration, until isDone: () -> Bool) async {
        let deadline = ContinuousClock.now + duration
        while !isDone(), !Task.isCancelled {
            let left = deadline - .now
            guard left > .zero else { return }
            try? await Task.sleep(for: min(left, .milliseconds(2)))
        }
    }
}

/// An action something of which may still be on its way, for the one after it that doesn't find what
/// it needs.
public struct Unsettled: Sendable {
    /// How long after an action something it does may still be on its way.
    public static let limit = Duration.seconds(2)

    /// When the wait for its window began.
    public var since: ContinuousClock.Instant
    /// Whether what follows from it had shown (see `Settle.hasConsequence`).
    public var hasShown: Bool
    /// Whether its window had settled.
    public var hasSettled = false
    /// When a later action began than this one, which has shown all it does.
    public var later: ContinuousClock.Instant?

    /// How much of `limit` is left.
    public var left: Duration { left(after: since) }

    /// How much longer something is worth looking for that couldn't be used because of `error`:
    /// `limit` after the last action for what is there but disabled, since an app that checks what it
    /// was given enables its button only then, whatever else has shown; as long after this action
    /// for what is missing, when nothing that follows from it had shown; and nil when that had.
    func left(for error: any Error) -> Duration? {
        if (error as? RPCError)?.code == RPCErrorCode.disabled { return left(after: later ?? since) }
        return hasShown ? nil : left
    }

    private func left(after start: ContinuousClock.Instant) -> Duration {
        max(.zero, Self.limit - (ContinuousClock.now - start))
    }

    /// The one of `actions` to look by: the last of those that may still show something, with when
    /// the last of all began.
    static func last(of actions: [Unsettled]) -> Unsettled? {
        let byTime = actions.sorted { $0.since < $1.since }
        guard let last = byTime.last else { return nil }
        guard var open = byTime.last(where: { !$0.hasShown || !$0.hasSettled }) else { return last }
        if open.since < last.since { open.later = last.since }
        return open
    }
}

/// The windows still settling after an action, whoever acted and on whichever connection.
public final class SettlingWindows: Sendable {
    public static let shared = SettlingWindows()

    /// What a request names: an app and perhaps one of its windows.
    struct Asked: Sendable {
        /// The app as the request names it.
        var query: String
        /// The process that name means; nil when that isn't known.
        var pid: Int32?
        var window: UInt32?

        /// Whether the name means `app`: by its process when that is known, else by its name,
        /// bundle ID or process ID.
        func names(_ app: AppRef) -> Bool {
            if let pid { return pid == app.pid }
            return [app.name, app.bundleIdentifier, String(app.pid)].contains { $0?.caseInsensitiveCompare(query) == .orderedSame }
        }
    }

    private let state = Mutex<[SettlingWait]>([])
    /// The waits that have ended, for as long as something of their actions may still come.
    private let recent = Mutex<[SettlingWait]>([])

    init() {}

    var waits: [SettlingWait] { state.withLock { $0 } }

    /// Whether an action is still settling its window or giving something back.
    public var isBusy: Bool { !waits.isEmpty }

    func add(_ wait: SettlingWait) {
        state.withLock { waits in
            if !waits.contains(where: { $0 === wait }) { waits.append(wait) }
        }
    }

    func remove(_ wait: SettlingWait) {
        state.withLock { $0.removeAll { $0 === wait } }
        recent.withLock { waits in
            waits.removeAll { !$0.isRecent }
            if wait.isRecent { waits.append(wait) }
        }
    }

    /// The waits that have ended and something of whose actions may still come.
    var ended: [SettlingWait] { recent.withLock { $0 }.filter(\.isRecent) }

    /// Ends every wait and returns once the actions have given back what they hold, or after
    /// `patience`; for a helper that quits.
    public func endAll(within patience: Duration) async {
        let running = waits
        running.forEach { $0.cut() }
        let deadline = ContinuousClock.now + patience
        for wait in running { await wait.ended(within: max(.zero, deadline - .now)) }
    }
}
