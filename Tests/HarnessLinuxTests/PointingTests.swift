import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessLinux

struct PointingPlaceTests {
    private static let screen = CGRect(x: 0, y: 0, width: 1280, height: 800)
    private static let area = CGRect(x: 0, y: 32, width: 1280, height: 768)
    private static let note = CGSize(width: 200, height: 34)

    /// The ring, the note and the window round an element, on the screen.
    private static func placed(_ element: CGRect, note: CGSize? = note, area: CGRect = area, screen: CGRect = screen) -> (ring: CGRect, note: CGRect?, window: CGRect) {
        let place = PointingPlace(around: element, note: note, in: area, of: screen)
        let at = place.window.origin
        return (place.ring.offsetBy(dx: at.x, dy: at.y), place.note?.offsetBy(dx: at.x, dy: at.y), place.window)
    }

    @Test func theNoteIsBelowTheRingInTheMiddle() {
        let place = Self.placed(CGRect(x: 600, y: 300, width: 80, height: 34))
        #expect(place.ring == CGRect(x: 594, y: 294, width: 92, height: 46))
        #expect(place.note == CGRect(x: 540, y: 348, width: 200, height: 34))
        #expect(place.window.contains(place.ring.insetBy(dx: -12, dy: -12)))
        #expect(place.window.contains(place.note!))
    }

    @Test func theNoteIsAboveWithoutRoomBelow() {
        let place = Self.placed(CGRect(x: 600, y: 740, width: 80, height: 34))
        #expect(place.note == CGRect(x: 540, y: 692, width: 200, height: 34))
    }

    @Test(arguments: [0.0, 1200.0]) func theNoteStaysOnTheScreenAndTheRingStaysExact(x: Double) {
        let place = Self.placed(CGRect(x: x, y: 300, width: 80, height: 34))
        #expect(place.ring == CGRect(x: x - 6, y: 294, width: 92, height: 46))
        #expect(place.note?.minX == (x == 0 ? 8 : 1072))
        #expect(Self.screen.contains(place.window))
    }

    @Test func aNoteWithNoRoomAboveOrBelowLiesOverTheElement() {
        let place = Self.placed(CGRect(x: 20, y: 40, width: 1240, height: 750))
        #expect(place.note?.maxY == 792)
        #expect(Self.screen.contains(place.window))
    }

    @Test func withoutANoteTheWindowIsTheRingWithItsGlow() {
        let place = Self.placed(CGRect(x: 600, y: 300, width: 80, height: 34), note: nil)
        #expect(place.note == nil)
        #expect(place.window == CGRect(x: 582, y: 282, width: 116, height: 70))
    }

    @Test func anotherScreenKeepsItsOwnEdges() {
        let screen = CGRect(x: -1920, y: 200, width: 1920, height: 1080)
        let place = Self.placed(CGRect(x: -1915, y: 1230, width: 60, height: 40), area: screen, screen: screen)
        #expect(place.note?.origin == CGPoint(x: -1912, y: 1182))
        #expect(screen.contains(place.window))
    }

    @Test func aNoteShowsForAsLongAsItTakesToRead() {
        #expect(PointingPlace.seconds(for: "") == 4)
        #expect(abs(PointingPlace.seconds(for: "It is here") - 4.6) < 0.001)
        #expect(PointingPlace.seconds(for: String(repeating: "a", count: 400)) == 12)
    }

    @Test func aWindowPutAtTheBottomRightReachesItsCorner() {
        let size = PointingPlace.size(reaching: CGPoint(x: 300, y: 200), in: Self.area)
        #expect(size == CGSize(width: 972, height: 594))
        #expect(PointingPlace.size(reaching: CGPoint(x: 1279, y: 799), in: Self.area) == CGSize(width: 1, height: 1))
        let topLeft = CGRect(x: 8, y: 38, width: 32, height: 32), bottomRight = CGRect(x: 1240, y: 762, width: 32, height: 32)
        #expect(PointingPlace.area(from: topLeft, to: bottomRight) == Self.area)
    }
}

struct PopUpsTests {
    /// A window with a button that has a menu and one that has a popover, both open or both closed.
    private static func window(isOpen: Bool) -> RawNode {
        func size(_ frame: CGRect) -> CGRect { isOpen ? frame : .zero }
        let item = RawNode(key: "copy", role: "AXMenuItem", title: "Save a copy", frame: size(CGRect(x: 20, y: 60, width: 100, height: 30)))
        let menu = RawNode(key: "menu", role: "AXMenu", frame: size(CGRect(x: 10, y: 50, width: 120, height: 80)), children: [item])
        let label = RawNode(key: "label", role: "AXStaticText", title: "File", frame: CGRect(x: 18, y: 14, width: 40, height: 20))
        let file = RawNode(key: "file", role: "AXButton", title: "File", frame: CGRect(x: 10, y: 10, width: 60, height: 34), children: [label, menu])
        let inside = RawNode(key: "inside", role: "AXButton", title: "Share", frame: size(CGRect(x: 200, y: 60, width: 100, height: 30)))
        let more = RawNode(key: "more", role: "AXCheckBox", title: "More", frame: CGRect(x: 200, y: 10, width: 60, height: 34), children: [inside])
        let row = RawNode(key: "row", role: "AXButton", title: "Row", frame: CGRect(x: 10, y: 70, width: 300, height: 34))
        return RawNode(key: "window", role: "AXWindow", frame: CGRect(x: 0, y: 0, width: 500, height: 400), children: [file, more, row])
    }

    @Test func whatIsOpenLiesAboveTheWindow() {
        let open = PopUps(in: Self.window(isOpen: true), around: "row") { _ in true }
        #expect(open.frames == [CGRect(x: 10, y: 50, width: 120, height: 80), CGRect(x: 200, y: 60, width: 100, height: 30)])
        #expect(!open.holdElement)
    }

    @Test(arguments: ["copy", "inside", "menu"]) func whatAMenuOrPopoverHoldsIsInIt(key: String) {
        #expect(PopUps(in: Self.window(isOpen: true), around: key) { _ in true }.holdElement)
    }

    @Test func whatIsClosedHidesNothing() {
        #expect(PopUps(in: Self.window(isOpen: false), around: "row") { _ in true }.frames.isEmpty)
        #expect(PopUps(in: Self.window(isOpen: true), around: "row") { _ in false }.frames.isEmpty)
    }

    @Test func aMenuBarIsntOpenByItself() {
        let menu = RawNode(key: "file", role: "AXMenu", title: "File", frame: CGRect(x: 0, y: 0, width: 60, height: 30))
        let bar = RawNode(key: "bar", role: "AXMenuBar", frame: CGRect(x: 0, y: 0, width: 500, height: 30), children: [menu])
        #expect(PopUps(in: bar, around: "file") { _ in true } == PopUps(in: menu, around: "none") { _ in true })
    }
}

struct PointingWindowTests {
    private static let markerID = "io.github.therogue76.Otto.Marker"
    private static let own = OwnUI.Build(variant: .release, helper: "/opt/otto/otto-helper")
    private static let spot = CGPoint(x: 340, y: 217)

    private static func window(_ id: Int, _ title: String, appID: String = "org.example.App", frame: CGRect = CGRect(x: 100, y: 100, width: 700, height: 500), stack: Int?) -> CompositorWindow {
        CompositorWindow(id: id, title: title, appID: appID, frame: frame, focused: id == 1, visible: true, stack: stack)
    }

    private static let notes = window(1, "Notes", stack: 1)

    private static func obstacle(_ windows: [CompositorWindow], at spot: CGPoint = spot) -> PointingObstacle? {
        PointingObstacle.at(spot, of: notes, in: Scene(windows: windows, screens: [CGRect(x: 0, y: 0, width: 1280, height: 800)]), own: own)
    }

    @Test func aPlaceTheUserSeesHasNothingBeforeIt() {
        #expect(Self.obstacle([Self.notes]) == nil)
        #expect(Self.obstacle([Self.notes, Self.window(2, "Below", stack: 0)]) == nil)
        #expect(Self.obstacle([Self.notes, Self.window(2, "Beside", frame: CGRect(x: 500, y: 100, width: 300, height: 300), stack: 2)]) == nil)
    }

    @Test func whatLiesOverItHidesIt() {
        let cover = Self.window(2, "Letters", stack: 2), top = Self.window(3, "Photos", stack: 3), unknown = Self.window(4, "Untold", stack: nil)
        #expect(Self.obstacle([Self.notes, cover]) == .behind(cover))
        #expect(Self.obstacle([Self.notes, top, cover]) == .behind(top))
        #expect(Self.obstacle([Self.notes, unknown]) == .behind(unknown))
    }

    @Test func ottosSeeThroughWindowsHideNothingAndItsOthersDo() {
        for title in TowerMarkMethod.seeThroughTitles {
            #expect(Self.obstacle([Self.notes, Self.window(2, title, appID: Self.markerID, stack: 2)]) == nil)
            #expect(Self.obstacle([Self.notes, Self.window(2, title, stack: 2)]) != nil)
        }
        let panel = Self.window(2, TowerMarkMethod.drivingTitle, appID: Self.markerID, stack: 2)
        #expect(Self.obstacle([Self.notes, panel]) == .behind(panel))
    }

    @Test func aWindowThatIsntShowingHidesIt() {
        #expect(Self.obstacle([]) == .gone)
        #expect(Self.obstacle([Self.notes], at: CGPoint(x: 1300, y: 200)) == .offScreen)
        for change: (inout CompositorWindow) -> Void in [{ $0.minimized = true }, { $0.visible = false }, { $0.isElsewhere = true }] {
            var hidden = Self.notes
            change(&hidden)
            #expect(Self.obstacle([hidden]) == .notShowing)
        }
    }

    @Test func aRefusalSaysWhatToDo() {
        func text(_ obstacle: PointingObstacle) -> String { obstacle.refusal(of: "button “Export”", own: Self.own).message }
        #expect(text(.notShowing).contains("Bring its window forward first (window activate)"))
        #expect(text(.behind(Self.window(2, "Letters", stack: 2))).contains("behind “Letters”"))
        #expect(text(.behind(Self.window(2, "", stack: 2))).contains("behind another window"))
        #expect(text(.behind(Self.window(2, TowerMarkMethod.drivingTitle, appID: Self.markerID, stack: 2))).contains("8 s after"))
        #expect(text(.behind(Self.window(2, "Ask Otto", appID: "io.github.therogue76.Otto", stack: 2))).contains("in words"))
        #expect(text(.offScreen).contains("window move"))
        #expect(text(.gone).contains("closed"))
    }

    /// A desktop with one app window, on which the ring's window goes where it is put, and the marker app.
    private final class Desktop: Compositor {
        struct State {
            var windows: [CompositorWindow]
            var steps: [TowerMarkMethod.Pointing] = []
        }

        struct Unused: Error {}

        let name = "Fake"
        let state: Mutex<State>
        /// The stages the marker app doesn't answer.
        let silent: Set<TowerMarkMethod.Pointing.Stage>

        init(silent: Set<TowerMarkMethod.Pointing.Stage> = []) {
            state = Mutex(State(windows: [notes]))
            self.silent = silent
        }

        var stages: [TowerMarkMethod.Pointing.Stage] { state.withLock { $0.steps.map(\.stage) } }
        var shown: TowerMarkMethod.Pointing? { state.withLock { $0.steps.last { $0.stage == .show } } }

        func change(_ id: Int, _ change: (inout CompositorWindow) -> Void) {
            state.withLock { state in
                for index in state.windows.indices where state.windows[index].id == id { change(&state.windows[index]) }
            }
        }

        /// Does a step as the marker app does.
        func take(_ step: TowerMarkMethod.Pointing, for window: PointingWindow) async {
            state.withLock { state in
                state.steps.append(step)
                let ring = PointingWindowTests.window(9, TowerMarkMethod.pointingTitle, appID: markerID, frame: CGRect(x: 0, y: 0, width: 200, height: 34), stack: 9)
                switch step.stage {
                case .lay: state.windows = state.windows.filter { $0.id != 9 } + [ring]
                case .size: for index in state.windows.indices where state.windows[index].id == 9 { state.windows[index].frame.size = CGSize(width: step.window!.width, height: step.window!.height) }
                case .end: state.windows.removeAll { $0.id == 9 }
                case .show, .clear: break
                }
            }
            guard !silent.contains(step.stage) else { return }
            await window.took(.init(token: "", id: step.id, stage: step.stage, note: step.stage == .lay && !step.note.isEmpty ? Size(width: 200, height: 34) : nil))
        }

        func windows() async throws -> [CompositorWindow] { state.withLock { $0.windows } }
        func scene() async throws -> Scene { Scene(windows: try await windows(), screens: [CGRect(x: 0, y: 0, width: 1280, height: 800)]) }
        func capture(_ window: CompositorWindow) async throws -> WindowPicture { throw Unused() }
        func activate(_ window: CompositorWindow) async throws {}
        func devices() async throws -> any RealInput { throw Unused() }
        func place(_ window: CompositorWindow, near point: CGPoint) async throws {}
        func placeBar(_ window: CompositorWindow, over front: CompositorWindow?) async throws {}
        func raise(_ window: CompositorWindow) async throws {}
        func arrange(_ window: CompositorWindow, _ change: WindowChange) async throws {}
        func placeCard(_ window: CompositorWindow, space: Double, over front: CompositorWindow?, clearOf bar: CGRect?) async throws -> Double { 0 }

        func putPointing(at frame: CGRect, in area: CGRect, resize: @Sendable (CGSize) async throws -> CompositorWindow) async throws {
            let own = try await resize(frame.size)
            change(own.id) { $0.frame.origin = frame.origin }
        }
    }

    private static func pointing(on desktop: Desktop) async -> PointingWindow {
        let window = PointingWindow(own: own, compositor: { desktop })
        await window.connect { [unowned window] in
            PointingWindow.Overlay(appID: markerID) { step in await desktop.take(step, for: window) }
        }
        return window
    }

    private static func target(isStill: Bool = true, isStopped: Bool = false) -> PointingWindow.Target {
        PointingWindow.Target(window: notes, part: CGRect(x: 200, y: 100, width: 80, height: 34), name: "button “Export”", isStill: { isStill }, isStopped: { isStopped })
    }

    /// Whether the marker app is told to take the ring away soon.
    private static func ends(_ desktop: Desktop) async -> Bool {
        for _ in 0..<100 {
            if desktop.stages.last == .end { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    @Test func theRingGoesRoundTheElementOnTheScreen() async throws {
        let desktop = Desktop(), window = await Self.pointing(on: desktop)
        try await window.show(Self.target(), note: "It is here")
        let own = try await desktop.windows().first { $0.id == 9 }, ring = try #require(desktop.shown?.ring), label = try #require(desktop.shown?.label)
        #expect(own!.frame.minX + ring.x == 294 && own!.frame.minY + ring.y == 194)
        #expect(ring.width == 92 && ring.height == 46)
        #expect(own!.frame.minY + label.y == 248)
        #expect(await window.isUp(in: CGRect(x: 300, y: 200, width: 10, height: 10)))
        #expect(await !window.isUp(in: CGRect(x: 900, y: 600, width: 10, height: 10)))
        await window.takeAway()
        #expect(desktop.stages.last == .end)
        #expect(await !window.isUp(in: Self.notes.frame))
    }

    @Test func itGoesOnceItsWindowMovesOrIsCovered() async throws {
        let changes: [@Sendable (Desktop) -> Void] = [
            { $0.change(1) { $0.frame.origin.x += 40 } },
            { $0.change(1) { $0.frame.size.width += 40 } },
            { $0.change(1) { $0.minimized = true } },
            { $0.state.withLock { $0.windows.append(Self.window(2, "Letters", stack: 12)) } },
            { $0.state.withLock { $0.windows.removeAll { $0.id == 1 } } }
        ]
        for change in changes {
            let desktop = Desktop(), window = await Self.pointing(on: desktop)
            try await window.show(Self.target(), note: "")
            change(desktop)
            #expect(await Self.ends(desktop))
            #expect(await !window.isUp(in: Self.notes.frame))
        }
    }

    @Test func nothingIsClaimedThatDidntShow() async {
        for desktop in [Desktop(silent: [.show]), Desktop()] {
            let window = await Self.pointing(on: desktop)
            if desktop.silent.isEmpty { desktop.change(1) { $0.minimized = true } }
            await #expect(throws: RPCError.self) { try await window.show(Self.target(), note: "Here") }
            #expect(desktop.stages.last == .end)
            #expect(await !window.isUp(in: Self.notes.frame))
        }
    }

    @Test func whatMovedOrWasStoppedIsntRinged() async {
        for target in [Self.target(isStill: false), Self.target(isStopped: true)] {
            let desktop = Desktop(), window = await Self.pointing(on: desktop)
            await #expect(throws: RPCError.self) { try await window.show(target, note: "Here") }
            #expect(!desktop.stages.contains(.show))
        }
    }

    @Test func aNewerRingReplacesTheOneBefore() async throws {
        let desktop = Desktop(), window = await Self.pointing(on: desktop)
        try await window.show(Self.target(), note: "First")
        try await window.show(Self.target(), note: "Second")
        #expect(desktop.shown?.note == "Second")
        try await Task.sleep(for: .milliseconds(400))
        #expect(desktop.stages.last == .show)
        await window.takeAway()
    }

    @Test func aPictureOfTheScreenIsTakenWithTheRingClear() async throws {
        let desktop = Desktop(), window = await Self.pointing(on: desktop)
        try await window.show(Self.target(), note: "Here")
        #expect(try await window.cleared(in: Self.notes.frame) { desktop.stages.last } == .clear)
        #expect(desktop.stages.last == .show)
        #expect(try await window.cleared(in: CGRect(x: 1000, y: 700, width: 50, height: 50)) { desktop.stages.last } == .show)
        await window.takeAway()
    }

    @Test func withoutADesktopOrAPanelItSaysSo() async {
        let nowhere = PointingWindow(own: Self.own, compositor: { nil })
        await #expect(throws: RPCError.self) { try await nowhere.ready() }
        let bare = PointingWindow(own: Self.own, compositor: { Desktop() })
        await #expect { try await bare.ready() } throws: { ($0 as? RPCError)?.message.contains("isn't installed") == true }
    }
}
