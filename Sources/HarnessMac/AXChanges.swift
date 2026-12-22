import ApplicationServices
import Foundation
import HarnessCore

/// Listens for the accessibility notifications an app posts when its UI changes, from the first
/// action on the app until it has gone a while without one.
actor AXChanges {
    static let shared = AXChanges()

    /// The notifications asked for: the ones that tell what an action changed.
    static let notifications = [
        "AXFocusedUIElementChanged", "AXFocusedWindowChanged", "AXMainWindowChanged", "AXWindowCreated", "AXSheetCreated",
        "AXDrawerCreated", "AXMenuOpened", "AXMenuClosed", "AXValueChanged", "AXTitleChanged", "AXLayoutChanged",
        "AXRowCountChanged", "AXSelectedRowsChanged", "AXSelectedChildrenChanged", "AXSelectedTextChanged", "AXCreated",
        "AXUIElementDestroyed", "AXRowExpanded", "AXRowCollapsed", "AXElementBusyChanged", "AXLoadComplete",
    ]
    /// How long an app's notifications are listened for after the last action on it, and how
    /// long an app that refused to be observed is left alone before it's asked again.
    static let idle = Duration.seconds(60)

    /// The counter an observer's callback adds to, handed to it as its refcon.
    private final class CounterBox: Sendable {
        let counter = ChangeCounter()
    }

    /// An app's observer and the box its callback counts into, kept alive together.
    private final class Observation: @unchecked Sendable {
        let observer: AXObserver
        let box: CounterBox

        init(observer: AXObserver, box: CounterBox) {
            self.observer = observer
            self.box = box
        }
    }

    /// Where observing one app stands.
    private enum Observing {
        case starting(Task<Observation?, Never>)
        case on(Observation)
    }

    /// Hands the observers' run loop from its thread to whoever starts it.
    private final class LoopHandoff: @unchecked Sendable {
        var loop: CFRunLoop?
    }

    /// The run loop the observers post on, turning forever on a thread of its own.
    private nonisolated(unsafe) static let loop: CFRunLoop = startLoop()

    private var apps: [pid_t: Observing] = [:]
    private var used: [pid_t: ContinuousClock.Instant] = [:]
    private var refused: [pid_t: ContinuousClock.Instant] = [:]
    private var sweeping = false

    /// A watch on the changes the app reports from now, or nil when it can't be observed or
    /// refused to be within `idle`.
    func watch(_ pid: pid_t) async -> ChangeWatch? {
        if let since = refused[pid] {
            guard ContinuousClock.now - since >= Self.idle else { return nil }
            refused[pid] = nil
        }
        switch apps[pid] {
        case .on(let observation):
            used[pid] = .now
            return ChangeWatch(observation.box.counter)
        case .starting(let task):
            return await task.value.map { ChangeWatch($0.box.counter) }
        case nil:
            let task = Task.detached { Self.start(pid) }
            apps[pid] = .starting(task)
            guard let observation = await task.value else {
                apps[pid] = nil
                refused[pid] = .now
                return nil
            }
            apps[pid] = .on(observation)
            used[pid] = .now
            if !sweeping {
                sweeping = true
                Task { await self.sweep() }
            }
            return ChangeWatch(observation.box.counter)
        }
    }

    /// Stops observing the apps that went `idle` without an action or quit, until none are left.
    private func sweep() async {
        while !used.isEmpty {
            try? await Task.sleep(for: .seconds(15))
            let now = ContinuousClock.now
            for (pid, last) in used where now - last >= Self.idle || !Self.isRunning(pid) {
                guard case .on(let observation) = apps[pid] else { continue }
                used[pid] = nil
                apps[pid] = nil
                Self.stop(observation)
            }
            refused = refused.filter { pid, since in now - since < Self.idle && Self.isRunning(pid) }
        }
        sweeping = false
    }

    /// Whether process `pid` still exists.
    private static func isRunning(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0 || errno != ESRCH
    }

    /// Makes an observer for the app and asks it for `notifications`; nil when the app refuses
    /// the observer or every notification.
    private static func start(_ pid: pid_t) -> Observation? {
        var made: AXObserver?
        let created = AXObserverCreate(pid, { _, _, _, refcon in
            guard let refcon else { return }
            Unmanaged<CounterBox>.fromOpaque(refcon).takeUnretainedValue().counter.note()
        }, &made)
        guard created == .success, let observer = made else { return nil }
        let box = CounterBox()
        let refcon = Unmanaged.passUnretained(box).toOpaque()
        let app = AX.application(pid)
        AX.setTimeout(app, seconds: 1)
        var registered = 0
        for name in notifications {
            let error = AXObserverAddNotification(observer, app, name as CFString, refcon)
            if error == .success || error == .notificationAlreadyRegistered { registered += 1 }
            if error == .cannotComplete { break }
        }
        guard registered > 0 else { return nil }
        let observation = Observation(observer: observer, box: box)
        CFRunLoopAddSource(loop, AXObserverGetRunLoopSource(observer), .defaultMode)
        return observation
    }

    /// Takes the observer's source off the run loop, on the loop's own thread so no callback is
    /// running when the observation is let go.
    private static func stop(_ observation: Observation) {
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observation.observer), .defaultMode)
        }
        CFRunLoopWakeUp(loop)
    }

    /// Starts the thread whose run loop the observers post on, and returns that run loop.
    private static func startLoop() -> CFRunLoop {
        let ready = DispatchSemaphore(value: 0)
        let handoff = LoopHandoff()
        let thread = Thread {
            let current = CFRunLoopGetCurrent()
            let keepAlive = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + 1e9, 1e9, 0, 0) { _ in }
            CFRunLoopAddTimer(current, keepAlive, .defaultMode)
            handoff.loop = current
            ready.signal()
            while true { CFRunLoopRun() }
        }
        thread.name = "otto.ax-changes"
        thread.qualityOfService = .userInitiated
        thread.start()
        ready.wait()
        return handoff.loop!
    }
}
