#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization

/// The real mouse and keyboard for one step of an agent, on every compositor. It keeps them out of
/// Otto's own windows, stops when the gate closes, and lets go of what a step holds when the step is
/// cut short.
final class AgentInput: Sendable {
    /// What the step holds down, what it has sent and what it has made sure of.
    private struct State {
        var buttons: Set<UInt32> = []
        var modifiers: UInt32 = 0
        var point: CGPoint?
        /// The point found clear of Otto's windows, and when.
        var clear: (point: CGPoint, at: ContinuousClock.Instant)?
        var mayType = false
        /// Whether anything but the pointer's place has changed.
        var hasActed = false
        /// Whether something was sent that the compositor hasn't been waited for since.
        var isUnderWay = false

        /// Marks the modifiers as let go of; false when none were held.
        mutating func releaseModifiers() -> Bool {
            defer { modifiers = 0 }
            return modifiers != 0
        }
    }

    /// How long a window of the marker app gets to go elsewhere: compositors show one in the middle
    /// of the screen, or give it the focus, for a moment before it is put in its place.
    static let patience = Duration.milliseconds(500)

    /// How long a point counts as clear of Otto's windows, which has to be less than a question for the
    /// user takes no clicks for after it shows.
    static let clearance = Duration.milliseconds(TowerAnswerMethod.deaf / 2)

    private let devices: any RealInput
    private let own: OwnUI.Build
    private let gate: InputGate
    private let scene: @Sendable () async throws -> Scene
    private let state = Mutex(State())

    init(
        devices: any RealInput, own: OwnUI.Build = OwnUI.current, gate: InputGate = OwnUI.keyboard,
        scene: @escaping @Sendable () async throws -> Scene
    ) {
        self.devices = devices
        self.own = own
        self.gate = gate
        self.scene = scene
        gate.enter(ObjectIdentifier(self)) { [weak self] in await self?.quiet() }
    }

    /// Moves the pointer; throws instead for a point on no screen, where it would stop at the edge over something else.
    func move(to point: CGPoint) async throws {
        try await lettingGo {
            try await checkScreen(point)
            try await gate.pass(orThrow: refusal) {
                state.withLock { $0.isUnderWay = true }
                try await devices.move(to: point)
            }
            state.withLock { $0.point = point }
        }
    }

    /// Presses or releases a button; throws instead of pressing it where a window of Otto's is on
    /// top, and when the button to release was let go of already because the gate closed.
    func button(_ button: UInt32, pressed: Bool) async throws {
        guard pressed else {
            return try await gate.letGo {
                guard state.withLock({ $0.buttons.remove(button) }) != nil else { throw refusal }
                try await devices.button(button, pressed: false)
            }
        }
        try await lettingGo {
            try await checkPointer()
            try await send {
                state.withLock { _ = $0.buttons.insert(button) }
                try await devices.button(button, pressed: true)
            }
        }
    }

    /// Scrolls; throws instead where a window of Otto's is on top.
    func scroll(dx: Double, dy: Double) async throws {
        try await lettingGo {
            try await checkPointer()
            try await devices.scroll(dx: dx, dy: dy) { _, part in try await send(part) }
        }
    }

    /// Holds modifiers (XKB's masks) until set to 0.
    func hold(_ modifiers: UInt32) async throws {
        guard modifiers != 0 else {
            return try await gate.letGo {
                guard state.withLock({ $0.releaseModifiers() }) else { return }
                try await devices.hold(0)
            }
        }
        gate.noteKeys()
        try await gate.pass(orThrow: refusal) {
            state.withLock { ($0.modifiers, $0.isUnderWay) = (modifiers, true) }
            try await devices.hold(modifiers)
        }
    }

    /// Types text; throws instead when a window of Otto's has the keyboard, and says how much was
    /// typed when it's cut short.
    func type(_ text: String) async throws {
        var typed = 0
        try await lettingGo {
            try await checkKeyboard()
            try await devices.type(text) { characters, part in
                try await gate.pass(orThrow: typed == 0 ? refusal : Self.cutShort(after: typed, of: text.count)) {
                    noteActed()
                    gate.noteKeys()
                    try await part()
                }
                typed += characters
            }
        }
    }

    /// Taps a key by XKB keysym name, holding modifiers; throws instead when a window of Otto's has
    /// the keyboard.
    func tap(_ key: String, modifiers: UInt32) async throws {
        try await lettingGo {
            try await checkKeyboard()
            guard key == "Escape", modifiers == 0 else { return try await press(key, modifiers) }
            try await EscapeKey.shared.lettingThrough {
                try await self.press(key, modifiers)
                try await self.flush()
            }
        }
    }

    private func press(_ key: String, _ modifiers: UInt32) async throws {
        try await devices.tap(key, modifiers: modifiers) { _, part in
            gate.noteKeys()
            try await send(part)
        }
    }

    /// Waits until the compositor has handled everything sent.
    func flush() async throws {
        try await devices.flush()
        state.withLock { $0.isUnderWay = false }
    }

    /// Hands the devices back after the step, with nothing held or on its way.
    func release() async {
        await quiet()
        await gate.letGo { await devices.release() }
        gate.leave(ObjectIdentifier(self))
    }

    /// Sends one part of the step, unless the gate is closed.
    private func send(_ part: () async throws -> Void) async throws {
        try await gate.pass(orThrow: refusal) {
            noteActed()
            try await part()
        }
    }

    private func noteActed() {
        state.withLock { ($0.hasActed, $0.isUnderWay) = (true, true) }
    }

    /// Why the step goes no further while the gate is closed.
    private var refusal: RPCError {
        state.withLock { $0.hasActed } ? Self.stoppedPartway : InputGate.nothingDone
    }

    /// Throws when a drag would begin or end in a window of Otto's or on no screen.
    func checkDrag(from start: CGPoint, to end: CGPoint) async throws {
        for point in [start, end] { try await checkScreen(point) }
        try await checkClear(start, end)
    }

    /// Throws when `point` is on no screen, and notes when it is found clear of Otto's windows. On its way, a drag may cross
    /// a gap between two screens.
    private func checkScreen(_ point: CGPoint) async throws {
        guard state.withLock({ $0.buttons.isEmpty }) else { return }
        let scene = try await scene()
        guard scene.isOnScreen(point) else { throw Self.offScreen(point) }
        if own.cover(at: point, in: scene.windows) == nil { state.withLock { $0.clear = (point, .now) } }
    }

    private func checkPointer() async throws {
        guard let point = state.withLock({ $0.point }) else { return }
        try await checkClear(point, nil)
    }

    /// Throws when a press at `point`, unless it was found clear a moment ago in this step, or the end of a drag at
    /// `end` would be in a window of Otto's.
    private func checkClear(_ point: CGPoint, _ end: CGPoint?) async throws {
        let isClear = state.withLock { $0.clear.map { $0.point == point && .now - $0.at < Self.clearance } ?? false }
        guard !isClear || end != nil else { return }
        try await waitOut { scene in
            for spot in [point, end].compactMap(\.self) {
                if let window = own.cover(at: spot, in: scene.windows) { return (window, Self.covered(spot, by: window)) }
            }
            return nil
        }
        state.withLock { $0.clear = (point, .now) }
    }

    /// Throws when a window of Otto's has the keyboard, which is looked at once in a step.
    private func checkKeyboard() async throws {
        guard !state.withLock({ $0.mayType }) else { return }
        try await waitOut { scene in
            own.holder(ofKeyboardIn: scene.windows).map { ($0, Self.focused) }
        }
        state.withLock { $0.mayType = true }
    }

    /// Throws what `find` says is in the way in the scene, once a window of the marker app has had time
    /// to go elsewhere.
    private func waitOut(_ find: (Scene) -> (window: CompositorWindow, error: RPCError)?) async throws {
        let deadline = ContinuousClock.now + Self.patience
        while let found = find(try await scene()) {
            if gate.isClosed { throw refusal }
            guard FrontWindow.isMarker(found.window), ContinuousClock.now < deadline else { throw found.error }
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    static func covered(_ point: CGPoint, by window: CompositorWindow) -> RPCError {
        let advice = window.title == TowerMarkMethod.drivingTitle
            ? "It goes 8 s after an agent's last step; press needs no mouse."
            : window.title == TowerAnswerMethod.title ? "It asks the user something, and only they can answer."
            : "Press needs no mouse, and window move takes the window you're working in out from under it."
        return RPCError(
            code: RPCErrorCode.failed,
            message: "(\(Int(bounded: point.x)), \(Int(bounded: point.y))) is covered by a window of \(HarnessProduct.displayName)'s own, “\(window.title)”, which is for the user, so the mouse wasn't used there. \(advice)"
        )
    }

    static func offScreen(_ point: CGPoint) -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: "(\(Int(bounded: point.x)), \(Int(bounded: point.y))) isn't on any screen. Scroll it into view, or move or resize the window."
        )
    }

    static let stoppedPartway = RPCError(
        code: RPCErrorCode.failed,
        message: "The user opened \(HarnessProduct.displayName)'s bar, so the step stopped partway. Look at what it did, and go on once the bar is closed."
    )

    static func cutShort(after typed: Int, of total: Int) -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: "The user opened \(HarnessProduct.displayName)'s bar, so only the first \(typed) of \(total) characters were typed. Type the rest once it's closed."
        )
    }

    static let focused = RPCError(
        code: RPCErrorCode.failed,
        message: "A window of \(HarnessProduct.displayName)'s own has the keyboard, and it is for the user, so nothing was typed. Try again once it's closed."
    )

    /// Runs `body`, and when it fails lets go of what the step holds before the error goes on.
    private func lettingGo(_ body: () async throws -> Void) async throws {
        do {
            try await body()
        } catch {
            await letGo()
            throw error
        }
    }

    /// Releases the buttons and modifiers the step holds.
    private func letGo() async {
        await gate.letGo {
            let (buttons, modifiers) = state.withLock { state in
                let buttons = state.buttons
                state.buttons = []
                return (buttons, state.releaseModifiers())
            }
            for button in buttons { try? await devices.button(button, pressed: false) }
            if modifiers { try? await devices.hold(0) }
            if modifiers || !buttons.isEmpty { state.withLock { $0.isUnderWay = true } }
        }
    }

    /// Lets go of what the step holds and waits for what it has sent.
    private func quiet() async {
        await letGo()
        if state.withLock({ $0.isUnderWay }) { try? await flush() }
    }
}

extension Compositor {
    /// The real mouse and keyboard for one step of an agent, once the user holds no key that would get into it.
    func input() async throws -> AgentInput {
        try await HeldKeys.shared.untilUp(on: self)
        return AgentInput(devices: try await devices()) { try await scene() }
    }
}
