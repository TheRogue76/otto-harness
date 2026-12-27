import Foundation
import HarnessCore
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
    func capture(_ window: CompositorWindow) async throws -> WindowPicture { throw Unused() }
    func activate(_ window: CompositorWindow) async throws { try await raise(window) }
    func arrange(_ window: CompositorWindow, _ change: WindowChange) async throws {
        guard case .fullscreen(let isOn) = change else { return }
        shown.withLock { windows in
            for index in windows.indices where windows[index].id == window.id { windows[index].fullscreen = isOn }
        }
    }
    func devices() async throws -> any RealInput { throw Unused() }
    func scene() async throws -> Scene { Scene(windows: try await windows(), screens: []) }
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

    @Test func aBarBesideTheUsersAppLeavesItTheFocus() async throws {
        let fake = FakeCompositor([Self.editor, Self.bar])
        let window = BarWindow(appID: Self.barID, compositor: fake)
        let front = try #require(try await window.front())
        #expect(await window.showAside(over: front))
        #expect(try await window.holder() == .other)
        try await fake.raise(Self.bar)
        #expect(await window.showAside(over: front))
        #expect(try await window.holder() == .other)
        #expect(await window.showAside(over: nil))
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

    @Test func anotherBuildsWindowIsOneTheUserMayBeIn() async throws {
        let other = Self.window(4, "io.github.therogue76.OttoDev.Tower", focused: true)
        #expect(try await BarWindow(appID: Self.barID, compositor: FakeCompositor([other])).front() != nil)
    }

    @Test func whatTookTheFocusIsToldApart() async throws {
        let fake = FakeCompositor([Self.editor, Self.bar])
        let window = BarWindow(appID: Self.barID, compositor: fake)
        #expect(await window.show(over: try await window.front()))
        let listed = try await window.listed()
        #expect(try await window.taker(since: listed) == nil)
        try await fake.raise(Self.editor)
        guard case .window(let old, isNew: false) = try await window.taker(since: listed) else { Issue.record("the editor was there before"); return }
        fake.shown.withLock { $0.append(Self.window(5, "org.example.Editor")) }
        try await fake.raise(Self.window(5, "org.example.Editor"))
        guard case .window(let new, isNew: true) = try await window.taker(since: listed) else { Issue.record("the window is new"); return }
        #expect(old != new)
        fake.shown.withLock { $0 = [Self.window(6, "io.github.therogue76.Otto.Marker", focused: true), Self.bar] }
        #expect(try await window.taker(since: listed) == .marker)
        fake.shown.withLock { $0 = [Self.bar] }
        #expect(try await window.taker(since: listed, timeout: .milliseconds(20)) == .nobody)
    }

    @Test func aWindowTheBarTookOutOfFullScreenGoesBackToIt() async throws {
        var film = Self.editor
        film.fullscreen = true
        let fake = FakeCompositor([film, Self.bar])
        let window = BarWindow(appID: Self.barID, compositor: fake)
        let front = try #require(try await window.front())
        #expect(await window.show(over: front))
        fake.shown.withLock { $0[0].fullscreen = false }
        #expect(await window.giveFocus(to: front))
        #expect(fake.shown.withLock { $0[0].fullscreen } == true)
    }

    @Test func theFocusGoesBackToTheBarWhileItHasTheUsersKeys() {
        let bar = Self.window(2, OwnUI.barAppID), windows = [Self.editor, bar]
        #expect(OwnUI.keeper(of: Self.editor, in: windows, isClosed: true) == bar)
        #expect(OwnUI.keeper(of: Self.editor, in: windows, isClosed: false) == Self.editor)
        #expect(OwnUI.keeper(of: bar, in: windows, isClosed: false) == nil)
        #expect(OwnUI.keeper(of: Self.editor, in: [Self.editor], isClosed: true) == Self.editor)
    }

    @Test func theUsersOwnRequestWaitsOnlyBriefly() {
        #expect(LinuxSession.wantedQuiet == .milliseconds(1500))
        RequestCaller.$owner.withValue(CallerIdentity.person.instanceKey) { #expect(LinuxSession.wantedQuiet == .milliseconds(200)) }
        RequestCaller.$owner.withValue("claude#12") { #expect(LinuxSession.wantedQuiet == .milliseconds(1500)) }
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
