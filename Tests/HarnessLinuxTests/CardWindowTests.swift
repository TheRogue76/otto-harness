import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessLinux

struct CardWindowTests {
    private static let area = CGRect(x: 0, y: 30, width: 1280, height: 770)
    private static let size = CGSize(width: 380, height: 140)

    @Test func theCardIsAtTheTopInTheMiddle() {
        #expect(CardPlace.origin(of: Self.size, in: Self.area, clearOf: nil) == CGPoint(x: 450, y: 100))
        #expect(CardPlace.origin(of: Self.size, in: Self.area.offsetBy(dx: 1280, dy: 0), clearOf: nil).x == 1730)
    }

    @Test func theCardGoesBelowTheBar() {
        let short = CGRect(x: 450, y: 42, width: 380, height: 40), tall = CGRect(x: 450, y: 42, width: 380, height: 200)
        #expect(CardPlace.origin(of: Self.size, in: Self.area, clearOf: short) == CGPoint(x: 450, y: 100))
        #expect(CardPlace.origin(of: Self.size, in: Self.area, clearOf: tall) == CGPoint(x: 450, y: 254))
        #expect(CardPlace.origin(of: Self.size, in: Self.area, clearOf: tall.offsetBy(dx: 1280, dy: 0)) == CGPoint(x: 450, y: 100))
    }

    @Test func theCardGoesBesideABarWithNoRoomBelow() {
        let bar = CGRect(x: 450, y: 42, width: 380, height: 700)
        #expect(CardPlace.origin(of: Self.size, in: Self.area, clearOf: bar) == CGPoint(x: 842, y: 100))
        #expect(CardPlace.origin(of: Self.size, in: Self.area, clearOf: bar.offsetBy(dx: 300, dy: 0)) == CGPoint(x: 358, y: 100))
    }

    @Test func aSmallScreenKeepsTheAnswersInSight() {
        let small = CGRect(x: 0, y: 0, width: 640, height: 180)
        #expect(CardPlace.origin(of: Self.size, in: small, clearOf: nil).y == 40)
        #expect(CardPlace.origin(of: CGSize(width: 380, height: 300), in: small, clearOf: nil).y == 0)
    }

    /// A compositor made up for the card, which does what it is told.
    private final class FakeCompositor: Compositor {
        let name = "Fake"
        let shown: Mutex<[CompositorWindow]>

        init(_ windows: [CompositorWindow]) { shown = Mutex(windows) }

        struct Unused: Error {}

        var focusedID: Int? { shown.withLock { windows in windows.first(where: \.focused)?.id } }

        func state(_ id: Int) -> CompositorWindow? { shown.withLock { windows in windows.first { $0.id == id } } }

        func change(_ id: Int, _ change: (inout CompositorWindow) -> Void) {
            shown.withLock { windows in
                for index in windows.indices where windows[index].id == id { change(&windows[index]) }
            }
        }

        func windows() async throws -> [CompositorWindow] { shown.withLock { $0 } }
        func capture(_ window: CompositorWindow) async throws -> (png: Data, scale: Double) { throw Unused() }
        func activate(_ window: CompositorWindow) async throws { focus(window.id) }
        func devices() async throws -> any RealInput { throw Unused() }
        func scene() async throws -> Scene { Scene(windows: try await windows(), screens: []) }
        func place(_ window: CompositorWindow, near point: CGPoint) async throws {}
        func placeBar(_ window: CompositorWindow, over front: CompositorWindow?) async throws {}
        func raise(_ window: CompositorWindow) async throws { focus(window.id) }

        func arrange(_ window: CompositorWindow, _ change: WindowChange) async throws {
            if case .fullscreen(let isOn) = change { self.change(window.id) { $0.fullscreen = isOn } }
        }

        func placeCard(_ window: CompositorWindow, space: Double, over front: CompositorWindow?, clearOf bar: CGRect?) async throws -> Double {
            change(window.id) { $0.frame.origin = CGPoint(x: 450, y: bar == nil ? 70 : 200) }
            return 0
        }

        func focus(_ id: Int) {
            shown.withLock { windows in
                for index in windows.indices { windows[index].focused = windows[index].id == id }
            }
        }
    }

    private static let markerID = "io.github.therogue76.Otto.Marker"
    private static let editor = CompositorWindow(id: 1, title: "Notes", appID: "org.example.Notes", frame: area, focused: true, visible: true)
    private static let card = CompositorWindow(
        id: 2, title: TowerAnswerMethod.title, appID: markerID, frame: CGRect(x: 0, y: 0, width: 380, height: 140), focused: false, visible: true
    )

    @Test func theUsersWindowKeepsTheFocus() async {
        let desktop = FakeCompositor([Self.editor, Self.card]), window = CardWindow(appID: Self.markerID, compositor: desktop)
        await window.prepare()
        #expect(await window.comesUp(within: .milliseconds(100)))
        desktop.focus(2)
        #expect(await window.settle())
        #expect(desktop.focusedID == 1)
        #expect(desktop.state(2)?.frame.origin == CGPoint(x: 450, y: 70))
    }

    @Test func theFocusGoesToWhereTheUserWentMeanwhile() async {
        let other = CompositorWindow(id: 3, title: "Mail", appID: "org.example.Mail", frame: Self.area, focused: false, visible: true)
        let desktop = FakeCompositor([Self.editor, other, Self.card]), window = CardWindow(appID: Self.markerID, compositor: desktop)
        await window.prepare()
        desktop.focus(3)
        #expect(await window.settle())
        desktop.focus(2)
        await window.finish()
        #expect(desktop.focusedID == 3)
    }

    @Test func aFullScreenWindowIsOneAgainOnceItIsAnswered() async {
        let desktop = FakeCompositor([Self.editor, Self.card]), window = CardWindow(appID: Self.markerID, compositor: desktop)
        desktop.change(1) { $0.fullscreen = true }
        await window.prepare()
        #expect(await window.settle())
        #expect(desktop.state(1)?.fullscreen == false)
        await window.finish()
        #expect(desktop.state(1)?.fullscreen == true)
    }

    @Test func aCardThatIsGoneIsSaid() async {
        let window = CardWindow(appID: Self.markerID, compositor: FakeCompositor([Self.editor]))
        #expect(await !window.comesUp(within: .milliseconds(40)))
        #expect(await !window.settle())
    }
}
