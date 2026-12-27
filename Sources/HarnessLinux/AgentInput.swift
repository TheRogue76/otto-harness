#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization

/// The real mouse and keyboard for one step of an agent, on every compositor. It keeps them out of
/// Otto's own windows, and lets go of what a step holds when the step is cut short.
final class AgentInput: Sendable {
    /// What the step holds down and what it has made sure of.
    private struct State {
        var buttons: Set<UInt32> = []
        var modifiers: UInt32 = 0
        var point: CGPoint?
        /// The point found clear of Otto's windows.
        var clear: CGPoint?
        var mayType = false
    }

    /// How long a window of the marker app gets to go elsewhere: compositors show one in the middle
    /// of the screen, or give it the focus, for a moment before it is put in its place.
    static let patience = Duration.milliseconds(500)

    private let devices: any RealInput
    private let own: OwnUI.Build
    private let scene: @Sendable () async throws -> Scene
    private let state = Mutex(State())

    init(devices: any RealInput, own: OwnUI.Build = OwnUI.current, scene: @escaping @Sendable () async throws -> Scene) {
        self.devices = devices
        self.own = own
        self.scene = scene
    }

    func move(to point: CGPoint) async throws {
        try await lettingGo {
            try await devices.move(to: point)
            state.withLock { $0.point = point }
        }
    }

    /// Presses or releases a button; throws instead of pressing it where a window of Otto's is on
    /// top.
    func button(_ button: UInt32, pressed: Bool) async throws {
        guard pressed else {
            state.withLock { _ = $0.buttons.remove(button) }
            return try await devices.button(button, pressed: false)
        }
        try await lettingGo {
            try await checkPointer()
            state.withLock { _ = $0.buttons.insert(button) }
            try await devices.button(button, pressed: true)
        }
    }

    /// Scrolls; throws instead where a window of Otto's is on top.
    func scroll(dx: Double, dy: Double) async throws {
        try await lettingGo {
            try await checkPointer()
            try await devices.scroll(dx: dx, dy: dy)
        }
    }

    /// Holds modifiers (XKB's masks) until set to 0.
    func hold(_ modifiers: UInt32) async throws {
        state.withLock { $0.modifiers = modifiers }
        try await devices.hold(modifiers)
    }

    /// Types text; throws instead when a window of Otto's has the keyboard.
    func type(_ text: String) async throws {
        try await lettingGo {
            try await checkKeyboard()
            try await devices.type(text)
        }
    }

    /// Taps a key by XKB keysym name, holding modifiers; throws instead when a window of Otto's has
    /// the keyboard.
    func tap(_ key: String, modifiers: UInt32) async throws {
        try await lettingGo {
            try await checkKeyboard()
            try await devices.tap(key, modifiers: modifiers)
        }
    }

    /// Waits until the compositor has handled everything sent.
    func flush() async throws {
        try await devices.flush()
    }

    /// Hands the devices back after the step, with nothing held.
    func release() async {
        await letGo()
        await devices.release()
    }

    /// Throws when a drag would begin or end in a window of Otto's.
    func checkDrag(from start: CGPoint, to end: CGPoint) async throws {
        try await checkClear(start, end)
    }

    private func checkPointer() async throws {
        guard let point = state.withLock({ $0.point }) else { return }
        try await checkClear(point, nil)
    }

    /// Throws when a press at `point`, unless it was found clear in this step, or the end of a drag at
    /// `end` would be in a window of Otto's.
    private func checkClear(_ point: CGPoint, _ end: CGPoint?) async throws {
        guard state.withLock({ $0.clear != point }) || end != nil else { return }
        try await waitOut { scene in
            for spot in [point, end].compactMap(\.self).map(scene.landing) {
                if let window = own.cover(at: spot, in: scene.windows) { return (window, Self.covered(spot, by: window)) }
            }
            return nil
        }
        state.withLock { $0.clear = point }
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
            guard FrontWindow.isMarker(found.window), ContinuousClock.now < deadline else { throw found.error }
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    static func covered(_ point: CGPoint, by window: CompositorWindow) -> RPCError {
        let advice = window.title == TowerMarkMethod.drivingTitle
            ? "It goes 8 s after an agent's last step; press needs no mouse."
            : "Press needs no mouse, and window move takes the window you're working in out from under it."
        return RPCError(
            code: RPCErrorCode.failed,
            message: "(\(Int(bounded: point.x)), \(Int(bounded: point.y))) is covered by a window of \(HarnessProduct.displayName)'s own, “\(window.title)”, which is for the user, so the mouse wasn't used there. \(advice)"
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
        let held = state.withLock { state in
            defer { (state.buttons, state.modifiers) = ([], 0) }
            return state
        }
        for button in held.buttons { try? await devices.button(button, pressed: false) }
        if held.modifiers != 0 { try? await devices.hold(0) }
    }
}

extension Compositor {
    /// The real mouse and keyboard for one step of an agent.
    func input() async throws -> AgentInput {
        AgentInput(devices: try await devices()) { try await scene() }
    }
}
