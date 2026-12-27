import Foundation
import Synchronization
import Testing
@testable import HarnessLinux
@testable import HarnessWayland

/// A compositor made up for the bar, which does what it is told.
private final class FakeCompositor: Compositor {
    let name = "Fake"
    let shown: Mutex<[CompositorWindow]>
    /// Whether windows get the focus when it is asked for.
    let gives: Bool

    init(_ windows: [CompositorWindow], gives: Bool = true) {
        shown = Mutex(windows)
        self.gives = gives
    }

    struct Unused: Error {}

    func windows() async throws -> [CompositorWindow] { shown.withLock { $0 } }
    func capture(_ window: CompositorWindow) async throws -> (png: Data, scale: Double) { throw Unused() }
    func activate(_ window: CompositorWindow) async throws { try await raise(window) }
    func arrange(_ window: CompositorWindow, _ change: WindowChange) async throws {}
    func input() async throws -> any RealInput { throw Unused() }
    func place(_ window: CompositorWindow, near point: CGPoint) async throws {}

    func raise(_ window: CompositorWindow) async throws {
        guard gives else { return }
        shown.withLock { windows in
            for index in windows.indices { windows[index].focused = windows[index].id == window.id }
        }
    }

    func placeBar(_ window: CompositorWindow, over front: CompositorWindow?) async throws {
        shown.withLock { windows in
            for index in windows.indices where windows[index].id == window.id { windows[index].frame.origin = CGPoint(x: 450, y: 12) }
        }
        try await raise(window)
    }
}

struct BarWindowTests {
    private static let barID = "io.github.therogue76.Otto.Bar"
    private static let editor = window(1, "org.example.Editor", focused: true)
    private static let bar = window(2, barID)

    private static func window(_ id: Int, _ appID: String, focused: Bool = false) -> CompositorWindow {
        CompositorWindow(id: id, pid: 999_999_900 + Int32(id), title: "", appID: appID, frame: CGRect(x: 0, y: 0, width: 380, height: 42), focused: focused, visible: true)
    }

    @Test func theFocusGoesToTheBarAndBack() async throws {
        let fake = FakeCompositor([Self.editor, Self.bar])
        let window = BarWindow(appID: Self.barID, compositor: fake)
        let front = try #require(try await window.front())
        #expect(front.pid == 999_999_901)
        #expect(front.name == "Editor")
        #expect(try await window.holder() == .other)
        #expect(await window.show(over: front))
        #expect(try await window.holder() == .bar)
        #expect(await window.giveFocus(to: front))
        #expect(try await window.holder() == .other)
    }

    @Test func aWindowThatIsGoneIsNoFailureButTheBarKeepsTheFocus() async throws {
        let fake = FakeCompositor([Self.editor, Self.bar])
        let window = BarWindow(appID: Self.barID, compositor: fake)
        let front = try #require(try await window.front())
        #expect(await window.show(over: front))
        fake.shown.withLock { _ = $0.removeFirst() }
        #expect(await !window.giveFocus(to: front))
        fake.shown.withLock { $0 = [Self.window(3, "org.example.Other", focused: true), Self.bar] }
        #expect(await window.giveFocus(to: front))
    }

    @Test func aRefusedFocusIsSaid() async throws {
        let fake = FakeCompositor([Self.editor, Self.bar], gives: false)
        let window = BarWindow(appID: Self.barID, compositor: fake)
        #expect(await !window.show(over: nil, timeout: .milliseconds(100)))
        #expect(await !BarWindow(appID: Self.barID, compositor: FakeCompositor([Self.editor])).show(over: nil, timeout: .milliseconds(50)))
    }

    @Test func ottosOwnWindowsAreNotTheUsers() async throws {
        let panel = Self.window(4, "io.github.therogue76.Otto.Tower", focused: true)
        #expect(try await BarWindow(appID: Self.barID, compositor: FakeCompositor([panel])).front() == nil)
        #expect(try await BarWindow(appID: Self.barID, compositor: FakeCompositor([])).holder() == .nobody)
    }

    @Test func theBarGoesInTheMiddleOfTheFrontWindowsScreen() throws {
        let layout: [String: Any] = ["monitors": [["x": 0, "y": 0, "width": 1920, "height": 1080], ["x": 1920, "y": 200, "width": 1280, "height": 800]]]
        #expect(GnomeCompositor.topCentre(ofMonitor: "1", in: layout) == CGPoint(x: 2560, y: 201))
        #expect(GnomeCompositor.topCentre(ofMonitor: nil, in: layout) == CGPoint(x: 960, y: 1))
        #expect(GnomeCompositor.topCentre(ofMonitor: "7", in: [:]) == .zero)
        let reply = try JSONSerialization.jsonObject(with: Data("""
            [{"visible":true,"focused":false,"output":"A","rect":{"x":0,"y":30,"width":1920,"height":1050}},
            {"visible":false,"output":"A","rect":{"x":0,"y":0,"width":1,"height":1}},
            {"visible":true,"focused":true,"output":"B","rect":{"x":1920,"y":0,"width":1280,"height":800}}]
            """.utf8))
        let areas = SwayIPC.workAreas(inReply: reply)
        #expect(areas.map(\.output) == ["A", "B"])
        #expect(areas[0].y == 30)
        #expect(areas[1].isFocused)
    }
}
