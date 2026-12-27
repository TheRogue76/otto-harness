import Foundation
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessLinux

struct OwnUITests {
    private let release = OwnUI.Build(variant: .release, helper: "/opt/otto/otto-helper")
    private let dev = OwnUI.Build(variant: .dev, helper: "/opt/otto-dev/otto-helper")

    private func window(
        _ title: String, appID: String?, x: Double = 0, stack: Int? = nil, focused: Bool = false, configure: (inout CompositorWindow) -> Void = { _ in }
    ) -> CompositorWindow {
        var window = CompositorWindow(
            title: title, appID: appID, frame: CGRect(x: x, y: 0, width: 100, height: 100), focused: focused, visible: true, stack: stack
        )
        configure(&window)
        return window
    }

    private var editor: CompositorWindow { window("Notes", appID: "org.example.Editor", stack: 1) }

    private func panel(stack: Int?) -> CompositorWindow { window("Otto", appID: "io.github.therogue76.Otto", stack: stack) }

    private func marker(_ title: String, stack: Int?) -> CompositorWindow { window(title, appID: "io.github.therogue76.Otto.Marker", stack: stack) }

    @Test func everyWindowOfTheSameBuildIsItsOwnWhoeverStartedIt() {
        for id in ["io.github.therogue76.Otto", "io.github.therogue76.Otto.Marker", "io.github.therogue76.Otto.Setup"] {
            #expect(release.owns(appID: id, pid: nil))
            #expect(!dev.owns(appID: id, pid: nil))
        }
    }

    @Test func eachBuildLeavesTheOthersWindowsAlone() {
        for id in ["io.github.therogue76.OttoDev", "io.github.therogue76.OttoDev.Marker"] {
            #expect(dev.owns(appID: id, pid: nil))
            #expect(!release.owns(appID: id, pid: nil))
        }
    }

    @Test func appsNamedLikeOttoArentOtto() {
        for id in ["io.github.therogue76.Ottoman", "io.github.therogue76.HarnessFixture", "org.example.Otto", "Otto", "otto-tower", ""] {
            #expect(!release.owns(appID: id, pid: nil))
            #expect(!dev.owns(appID: id, pid: nil))
        }
        #expect(!release.owns(AppRef(name: "Otto", bundleIdentifier: nil, pid: -1)))
    }

    @Test func aProgramTellsWhereThereIsNoAppID() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("own-ui-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let programs = folder.appendingPathComponent("libexec"), links = folder.appendingPathComponent("bin")
        for (pid, name) in [(11, "otto-helper"), (12, "otto-tower"), (13, "editor")] {
            let process = folder.appendingPathComponent("proc/\(pid)")
            try FileManager.default.createDirectory(at: process, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: programs, withIntermediateDirectories: true)
            let program = programs.appendingPathComponent(name)
            try Data().write(to: program)
            try FileManager.default.createSymbolicLink(at: process.appendingPathComponent("exe"), withDestinationURL: program)
        }
        try FileManager.default.createSymbolicLink(at: links, withDestinationURL: programs)
        let build = OwnUI.Build(variant: .release, helper: links.appendingPathComponent("otto-helper").path)
        let processes = LinuxProcesses(procRoot: folder.appendingPathComponent("proc").path)
        #expect(build.owns(appID: nil, pid: 11, processes: processes))
        #expect(build.owns(appID: nil, pid: 12, processes: processes))
        #expect(!build.owns(appID: nil, pid: 13, processes: processes))
        #expect(!build.owns(appID: nil, pid: 14, processes: processes))
        #expect(!build.owns(appID: "io.github.therogue76.OttoDev", pid: 12, processes: processes))
        for (variant, isOwn) in [("release", true), ("dev", false)] {
            try Data("OTTO_VARIANT=\(variant)\0".utf8).write(to: folder.appendingPathComponent("proc/12/environ"))
            #expect(build.owns(appID: nil, pid: 12, processes: processes) == isOwn)
        }
    }

    @Test func nothingThatStartsOttoIsLaunched() throws {
        let refused: [(String, [String], [String])] = [
            ("/usr/libexec/otto-harness/otto-helper", ["--window"], []), ("/opt/otto-dev/otto-tower", [], []),
            ("/usr/bin/env", ["OTTO_VARIANT=release", "/opt/otto/otto-helper"], []), ("/usr/bin/gtk-launch", [], ["io.github.therogue76.Otto"]),
            ("/usr/bin/gio", [], ["launch", "/usr/share/applications/io.github.therogue76.OttoDev.desktop"]),
        ]
        for (program, own, given) in refused {
            #expect(throws: RPCError.self, "\(program)") { try OwnUI.refuse(starting: .init(executable: program, arguments: own), arguments: given) }
        }
        try OwnUI.refuse(starting: .init(executable: "/usr/bin/ottoman", arguments: ["--window"]), arguments: ["otto", "/home/sam/otto-notes.txt"])
    }

    @Test func theWindowStaysShutAfterAnAgentsStepInTheAppMenu() throws {
        let now = ContinuousClock.now
        OwnUI.noteStep(in: "/usr/bin/plasmashell", owner: CallerIdentity.personKey, at: now)
        OwnUI.noteStep(in: "/usr/bin/gnome-calculator", owner: "agent", at: now)
        OwnUI.noteStep(in: nil, owner: "agent", at: now)
        try OwnUI.refuseWindowAfterShellStep(at: now)
        OwnUI.noteStep(in: "/usr/bin/plasmashell", owner: "agent", at: now)
        #expect(throws: RPCError.self) { try OwnUI.refuseWindowAfterShellStep(at: now + .seconds(4)) }
        try OwnUI.refuseWindowAfterShellStep(at: now + .seconds(5))
    }

    @Test func theTopmostWindowAtAPointCounts() {
        let spot = CGPoint(x: 50, y: 50)
        #expect(release.cover(at: spot, in: [editor, panel(stack: 2)])?.title == "Otto")
        #expect(release.cover(at: spot, in: [editor, panel(stack: 0)]) == nil)
        #expect(release.cover(at: CGPoint(x: 150, y: 50), in: [editor, panel(stack: 2)]) == nil)
        #expect(dev.cover(at: spot, in: [editor, panel(stack: 2)]) == nil)
    }

    @Test func clicksGoThroughTheMarkerButNotTheDrivingPanel() {
        let spot = CGPoint(x: 50, y: 50)
        let outline = marker(TowerMarkMethod.markerTitle, stack: 3)
        #expect(release.cover(at: spot, in: [editor, outline]) == nil)
        #expect(release.cover(at: spot, in: [editor, marker(TowerMarkMethod.pointingTitle, stack: 5)]) == nil)
        #expect(release.cover(at: spot, in: [editor, panel(stack: 2), outline])?.title == "Otto")
        #expect(release.cover(at: spot, in: [editor, outline, marker(TowerMarkMethod.drivingTitle, stack: 4)])?.title == TowerMarkMethod.drivingTitle)
    }

    @Test func windowsThatDontShowCoverNothing() {
        let spot = CGPoint(x: 50, y: 50)
        let hidden: [(inout CompositorWindow) -> Void] = [{ $0.minimized = true }, { $0.visible = false }, { $0.isElsewhere = true }]
        for hide in hidden {
            #expect(release.cover(at: spot, in: [editor, window("Otto", appID: "io.github.therogue76.Otto", stack: 2, configure: hide)]) == nil)
        }
    }

    @Test func aTitleBarTheCompositorDrawsCoversToo() {
        let framed = window("Otto", appID: "io.github.therogue76.Otto", stack: 2) { $0.outer = CGRect(x: 0, y: -30, width: 100, height: 130) }
        #expect(release.cover(at: CGPoint(x: 50, y: -10), in: [framed]) != nil)
    }

    @Test func withoutAnOrderOnlyTheDrivingPanelCovers() {
        let spot = CGPoint(x: 50, y: 50)
        let other = window("Notes", appID: "org.example.Editor")
        #expect(release.cover(at: spot, in: [other, panel(stack: nil)]) == nil)
        #expect(release.cover(at: spot, in: [other, marker(TowerMarkMethod.drivingTitle, stack: nil)]) != nil)
        #expect(dev.cover(at: spot, in: [other, marker(TowerMarkMethod.drivingTitle, stack: nil)]) == nil)
        #expect(release.cover(at: spot, in: [other, marker(TowerAnswerMethod.title, stack: nil)]) != nil)
    }

    @Test func theKeyboardIsLookedForInItsOwnWindowsOnly() {
        let focused = window("Otto", appID: "io.github.therogue76.Otto", focused: true)
        #expect(release.holder(ofKeyboardIn: [editor, focused]) == focused)
        #expect(dev.holder(ofKeyboardIn: [editor, focused]) == nil)
        #expect(release.holder(ofKeyboardIn: [window("Notes", appID: "org.example.Editor", focused: true), panel(stack: 2)]) == nil)
    }

    @Test func aPointIsOnAScreenOrInAGapBetweenThem() {
        let screens = [CGRect(x: 0, y: 0, width: 1280, height: 800), CGRect(x: 1400, y: 200, width: 800, height: 600)]
        let scene = Scene(windows: [], screens: screens)
        #expect([(1279.0, 799.0), (1300, 300), (1400, 100), (1500, 300), (-1, 5), (600, 800)].map { scene.isOnScreen(CGPoint(x: $0.0, y: $0.1)) } == [true, false, false, true, false, false])
        #expect(Scene(windows: [], screens: []).isOnScreen(CGPoint(x: -50, y: 5)))
        #expect(scene.part(onScreen: CGRect(x: 1000, y: 700, width: 1000, height: 400)) == CGRect(x: 1400, y: 700, width: 600, height: 100))
        #expect(scene.part(onScreen: CGRect(x: 0, y: 900, width: 100, height: 100)) == nil)
    }

    @Test func compositorsSayWhatIsOnTopAndWhatIsElsewhere() throws {
        let below = #"{"id": 1, "x": 0, "y": 0, "width": 10, "height": 10, "stack": 0, "elsewhere": true}"#
        let above = #"{"id": 2, "x": 0, "y": 0, "width": 10, "height": 10, "stack": 1, "elsewhere": false}"#
        let old = #"{"id": 3, "x": 0, "y": 0, "width": 10, "height": 10}"#
        let list = try JSONSerialization.jsonObject(with: Data("[\(below), \(above), \(old)]".utf8))
        #expect(KWinCompositor.windows(from: ["windows": list]).map(\.isElsewhere) == [true, false, false])
        #expect(KWinCompositor.windows(from: ["windows": list]).map(\.stack) == [0, 1, nil])
        #expect(GnomeCompositor.windows(from: list).map(\.stack) == [0, 1, 2])
        #expect(GnomeCompositor.screens(from: ["monitors": [["x": 5, "y": 6, "width": 70, "height": 80]]]) == [CGRect(x: 5, y: 6, width: 70, height: 80)])
    }

    @Test func theHelpersVariantIsTheOneItWasStartedWith() {
        #expect(HarnessVariant.ofHelper(environment: ["OTTO_VARIANT": "dev"]) == .dev)
        #expect(HarnessVariant.ofHelper(environment: [:]) == .release)
    }
}
