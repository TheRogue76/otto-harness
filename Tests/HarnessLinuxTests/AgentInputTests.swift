import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessLinux

struct AgentInputTests {
    /// Writes down what it's sent, and fails to scroll when told to.
    private final class Recorder: RealInput {
        private let log = Mutex<[String]>([])
        private let failsToScroll: Bool

        init(failsToScroll: Bool = false) { self.failsToScroll = failsToScroll }

        var sent: [String] { log.withLock { $0 } }

        private func note(_ event: String) { log.withLock { $0.append(event) } }

        func move(to point: CGPoint) async throws { note("move \(Int(point.x)),\(Int(point.y))") }
        func button(_ button: UInt32, pressed: Bool) async throws { note(pressed ? "press" : "release") }
        func scroll(dx: Double, dy: Double, send: Send) async throws {
            if failsToScroll { throw RPCError(code: RPCErrorCode.failed, message: "gone") }
            try await send(0) { note("scroll") }
        }
        func hold(_ modifiers: UInt32) async throws { note("hold \(modifiers)") }
        func type(_ text: String, send: Send) async throws {
            for word in text.split(separator: "|") { try await send(word.count) { note("type \(word)") } }
        }
        func tap(_ key: String, modifiers: UInt32, send: Send) async throws { try await send(0) { note("tap \(key)") } }
        func flush() async throws { note("flush") }
        func release() async { note("done") }
    }

    /// The windows of a desktop, one list for each look; the last stays.
    private final class Desktop: Sendable {
        private let state: Mutex<(lists: [[CompositorWindow]], looks: Int)>

        init(_ lists: [CompositorWindow]...) { state = Mutex((lists, 0)) }

        var looks: Int { state.withLock { $0.looks } }

        func scene() -> Scene {
            state.withLock { state in
                state.looks += 1
                let windows = state.lists.count > 1 ? state.lists.removeFirst() : state.lists.first ?? []
                return Scene(windows: windows, screens: [CGRect(x: 0, y: 0, width: 1280, height: 800)])
            }
        }
    }

    private func window(_ title: String, _ appID: String, x: Double = 0, stack: Int, focused: Bool = false) -> CompositorWindow {
        CompositorWindow(title: title, appID: appID, frame: CGRect(x: x, y: 0, width: 100, height: 100), focused: focused, visible: true, stack: stack)
    }

    private var editor: CompositorWindow { window("Notes", "org.example.Editor", stack: 0, focused: true) }
    private var panel: CompositorWindow { window("Otto", "io.github.therogue76.Otto", stack: 1) }

    private func input(_ devices: Recorder, _ desktop: Desktop) -> AgentInput {
        AgentInput(devices: devices, own: OwnUI.Build(variant: .release, helper: "/opt/otto/otto-helper"), gate: InputGate(), scene: { desktop.scene() })
    }

    @Test func aPlaceIsLookedAtAgainOnceAQuestionMayHaveComeUpThere() async throws {
        let card = window(TowerAnswerMethod.title, "io.github.therogue76.Otto.Marker", stack: 2)
        let devices = Recorder(), input = input(devices, Desktop([editor], [editor, card]))
        try await input.move(to: CGPoint(x: 50, y: 50))
        try await input.button(0x110, pressed: true)
        try await input.button(0x110, pressed: false)
        #expect(AgentInput.clearance < .milliseconds(TowerAnswerMethod.deaf))
        try await Task.sleep(for: AgentInput.clearance)
        let error = await #expect(throws: RPCError.self) { try await input.button(0x110, pressed: true) }
        #expect(error?.message.contains("only they can answer") == true)
        #expect(devices.sent == ["move 50,50", "press", "release"])
    }

    @Test func nothingIsSentForAPointOnNoScreen() async throws {
        let devices = Recorder(), input = input(devices, Desktop([editor]))
        let error = await #expect(throws: RPCError.self) { try await input.move(to: CGPoint(x: -339, y: 260)) }
        #expect(error?.message.hasPrefix("(-339, 260) isn't on any screen.") == true)
        await #expect(throws: RPCError.self) { try await input.checkDrag(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 50, y: 900)) }
        #expect(devices.sent.isEmpty)
        try await input.move(to: CGPoint(x: 50, y: 50))
        try await input.button(0x110, pressed: true)
        try await input.move(to: CGPoint(x: 50, y: 900))
        #expect(devices.sent == ["move 50,50", "press", "move 50,900"])
        try await input.button(0x110, pressed: false)
    }

    @Test func aPressWhereOttoIsOnTopIsntSent() async throws {
        let devices = Recorder(), input = input(devices, Desktop([editor, panel]))
        try await input.move(to: CGPoint(x: 50, y: 50))
        let error = await #expect(throws: RPCError.self) { try await input.button(0x110, pressed: true) }
        #expect(error?.message.contains("“Otto”") == true)
        await #expect(throws: RPCError.self) { try await input.scroll(dx: 0, dy: 5) }
        #expect(devices.sent == ["move 50,50"])
    }

    @Test func aPressBesideItIsSentAfterOneLook() async throws {
        let devices = Recorder(), desktop = Desktop([editor, panel]), input = input(devices, desktop)
        try await input.move(to: CGPoint(x: 150, y: 50))
        for _ in 0..<2 {
            try await input.button(0x110, pressed: true)
            try await input.button(0x110, pressed: false)
        }
        #expect(devices.sent == ["move 150,50", "press", "release", "press", "release"])
        #expect(desktop.looks == 1)
    }

    @Test func aDragThatEndsInOttoIsntBegun() async throws {
        let input = input(Recorder(), Desktop([editor, panel]))
        await #expect(throws: RPCError.self) { try await input.checkDrag(from: CGPoint(x: 150, y: 50), to: CGPoint(x: 50, y: 50)) }
        try await input.checkDrag(from: CGPoint(x: 150, y: 50), to: CGPoint(x: 250, y: 50))
    }

    @Test func keysArentSentWhileOttoHasTheKeyboard() async throws {
        let devices = Recorder(), input = input(devices, Desktop([window("Otto", "io.github.therogue76.Otto", stack: 1, focused: true)]))
        let error = await #expect(throws: RPCError.self) { try await input.type("hello") }
        #expect(error?.message == AgentInput.focused.message)
        await #expect(throws: RPCError.self) { try await input.tap("Return", modifiers: 0) }
        #expect(devices.sent.isEmpty)
    }

    @Test func theKeyboardIsLookedAtOnceInAStep() async throws {
        let desktop = Desktop([editor, panel]), input = input(Recorder(), desktop)
        for letter in ["a", "b", "c"] { try await input.type(letter) }
        try await input.tap("Return", modifiers: 0)
        #expect(desktop.looks == 1)
    }

    @Test func theMarkerAppGetsAMomentToGoElsewhere() async throws {
        let passing = window(TowerMarkMethod.drivingTitle, "io.github.therogue76.Otto.Marker", stack: 2, focused: true)
        let devices = Recorder(), desktop = Desktop([editor, passing], [editor, passing], [editor]), input = input(devices, desktop)
        try await input.type("hello")
        #expect(devices.sent == ["type hello"])
        #expect(desktop.looks == 3)
        let stays = self.input(Recorder(), Desktop([editor, passing]))
        try await stays.move(to: CGPoint(x: 50, y: 50))
        await #expect(throws: RPCError.self) { try await stays.button(0x110, pressed: true) }
    }

    @Test func whatIsHeldIsLetGoWhenTheStepFails() async throws {
        let devices = Recorder(failsToScroll: true), input = input(devices, Desktop([editor]))
        try await input.hold(4)
        try await input.move(to: CGPoint(x: 50, y: 50))
        try await input.button(0x110, pressed: true)
        await #expect(throws: RPCError.self) { try await input.scroll(dx: 0, dy: 5) }
        await input.release()
        #expect(devices.sent == ["hold 4", "move 50,50", "press", "release", "hold 0", "flush", "done"])
    }
}
