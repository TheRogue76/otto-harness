import ApplicationServices
import Foundation
import HarnessProtocol
import Testing
@testable import HarnessCore
@testable import HarnessMac

@Suite struct ControlActionsTests {
    private func element(_ role: String, _ actions: [String] = []) -> ResolvedElement {
        ResolvedElement(element: AX.application(getpid()), raw: RawNode(role: role, actions: actions), visible: nil)
    }

    @Test func whichControlsAreSetWithoutText() {
        for role in ["AXCheckBox", "AXRadioButton", "AXSlider", "AXIncrementor", "AXPopUpButton", "AXMenuButton"] {
            #expect(ActionService.setsWithoutText(element(role), onSimulator: false))
        }
        for role in ["AXTextField", "AXTextArea", "AXComboBox"] {
            #expect(!ActionService.setsWithoutText(element(role), onSimulator: false))
        }
        #expect(ActionService.setsWithoutText(element("AXCheckBox"), onSimulator: true))
        #expect(ActionService.setsWithoutText(element("AXSlider", ["AXIncrement"]), onSimulator: true))
        #expect(!ActionService.setsWithoutText(element("AXSlider"), onSimulator: true))
        #expect(!ActionService.setsWithoutText(element("AXPopUpButton"), onSimulator: true))
    }

    @Test func onlyAMenuButtonIsOpenedByShowingItsMenu() {
        #expect(ControlActions.openingActions(role: "AXPopUpButton") == ["AXPress", "AXShowMenu"])
        #expect(ControlActions.openingActions(role: "AXComboBox") == ["AXPress"])
        #expect(ControlActions.openingActions(role: "AXButton") == ["AXPress"])
    }

    @Test func aCheckboxHasNoOptions() {
        #expect(ControlActions.opens(element("AXPopUpButton")) && ControlActions.opens(element("AXComboBox")))
        #expect(!ControlActions.opens(element("AXCheckBox")))
    }

    @Test func aFilePanelIsKnownByItsIdentifier() {
        #expect(FilePanels.panelKind("open-panel") == .open)
        #expect(FilePanels.panelKind("save-panel") == .save)
        #expect(FilePanels.panelKind("Open") == nil && FilePanels.panelKind(nil) == nil)
    }

    @Test func aPathIsWholeAndNamesSomethingThatIsThere() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("choose-file-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data().write(to: folder.appendingPathComponent("a b.txt"))
        #expect(try FilePanels.file(at: folder.path + "/x/../a b.txt").lastPathComponent == "a b.txt")
        #expect(try FilePanels.file(at: "~").path == NSHomeDirectory())
        #expect(try FilePanels.file(at: folder.path).lastPathComponent == folder.lastPathComponent)
        for (path, code) in [(folder.path + "/none.txt", RPCErrorCode.notFound), ("a b.txt", RPCErrorCode.invalidParams), ("", RPCErrorCode.invalidParams)] {
            do {
                _ = try FilePanels.file(at: path)
                Issue.record("\(path) should be refused")
            } catch let error as RPCError {
                #expect(error.code == code)
            }
        }
    }

    @Test func aPanelIsClosedOnlyWhenItsHolderSaysSo() {
        #expect(FilePanels.presence(.success, isListed: true) == .open)
        #expect(FilePanels.presence(.success, isListed: false) == .closed)
        #expect(FilePanels.presence(.invalidUIElement, isListed: false) == .closed)
        for error in [AXError.cannotComplete, .failure, .apiDisabled, .notImplemented] {
            #expect(FilePanels.presence(error, isListed: false) == .unknown)
        }
    }

    @Test func onlyTheFileAskedForIsOpened() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("choose-same-\(UUID().uuidString)")
        let other = folder.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let asked = folder.appendingPathComponent("letter.txt")
        let namesake = other.appendingPathComponent("letter.txt")
        let link = folder.appendingPathComponent("link.txt")
        try Data("a".utf8).write(to: asked)
        try Data("a".utf8).write(to: namesake)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: asked)
        let reference = try #require((asked as NSURL).fileReferenceURL())
        #expect(FilePanels.isSame(asked, as: asked) && FilePanels.isSame(reference, as: asked))
        #expect(FilePanels.isSame(asked, as: link) && FilePanels.isSame(link, as: link))
        #expect(!FilePanels.isSame(namesake, as: asked) && !FilePanels.isSame(folder, as: asked))
        func refusal(_ files: [URL], dimmed: Bool = false) -> String? {
            FilePanels.refusal(of: .init(files: files, isDimmed: dimmed), for: asked, in: "Fixture")
        }
        #expect(refusal([reference]) == nil)
        #expect(refusal([namesake])?.contains("something else selected") == true)
        #expect(refusal([asked, namesake])?.contains("something else selected") == true)
        #expect(refusal([folder])?.contains("something else selected") == true)
        #expect(refusal([asked], dimmed: true)?.contains("dimmed") == true)
        func folderRefusal(_ files: [URL], showing: URL?) -> String? {
            FilePanels.refusal(of: .init(files: files, folder: showing), for: folder, in: "Fixture")
        }
        #expect(folderRefusal([], showing: folder) == nil && folderRefusal([folder], showing: nil) == nil)
        #expect(folderRefusal([asked], showing: folder)?.contains("something else selected") == true)
        #expect(folderRefusal([], showing: other)?.contains("nothing selected") == true && folderRefusal([], showing: nil) != nil)
        #expect(FilePanels.refusal(of: nil, for: asked, in: "Fixture")?.contains("doesn't say what is selected") == true)
    }

    @Test func thePanelsProcessIsTheAppsOwn() {
        let app = AppRef(name: "Browser", bundleIdentifier: "com.example.browser", pid: 10)
        func service(_ pid: pid_t, _ name: String, _ responsible: pid_t?) -> FilePanels.Service { .init(pid: pid, name: "Panels (\(name))", responsible: responsible) }
        func pick(_ services: [FilePanels.Service]) -> pid_t? { FilePanels.pick(services, for: app) { $0 == 20 } }
        #expect(pick([service(1, "Browser", 20), service(2, "Browser", 10)]) == 2)
        #expect(pick([service(1, "Browser", 20)]) == nil)
        #expect(pick([service(1, "Browser", 99), service(3, "Notes", 98)]) == 1)
        #expect(pick([service(1, "Browser", nil)]) == 1)
        #expect(pick([service(1, "Browser", 99), service(2, "Browser", nil)]) == nil)
        #expect(pick([service(3, "Notes", 98)]) == nil)
    }

    @Test func theListBesideTheControlIsItsOwn() {
        let control = CGRect(x: 100, y: 100, width: 120, height: 24)
        let below = CGRect(x: 100, y: 126, width: 200, height: 90)
        let above = CGRect(x: 90, y: 40, width: 140, height: 50)
        let elsewhere = CGRect(x: 600, y: 126, width: 200, height: 90)
        let far = CGRect(x: 100, y: 500, width: 200, height: 90)
        #expect(ControlActions.nearest(to: control, among: [elsewhere, below, far]) == 1)
        #expect(ControlActions.nearest(to: control, among: [far, nil, above]) == 2)
        #expect(ControlActions.nearest(to: control, among: [elsewhere, far, nil]) == nil)
        #expect(ControlActions.nearest(to: control, among: [CGRect(x: 100, y: 124, width: 9, height: 0)]) == nil)
    }

    @Test func aLabelSaysAChoiceOnlyWhenItIsThatOrChangedToHoldIt() {
        #expect(ControlActions.showsChoice("Fig", before: "Fruit: none", now: "Fruit: Fig"))
        #expect(ControlActions.showsChoice("Fig", before: "Fig", now: "Fig"))
        #expect(!ControlActions.showsChoice("Fig", before: "Fruit: Fig", now: "Fruit: Fig"))
        #expect(!ControlActions.showsChoice("Fig", before: "Fruit", now: "Figures"))
        #expect(!ControlActions.showsChoice("Archive", before: "More", now: "More") && !ControlActions.showsChoice("Archive", before: "More", now: nil))
    }

    @Test func theListScrolledIsTheLastItems() {
        let same: (Int, Int) -> Bool = { $0 == $1 }
        #expect(CollectService.scrolledWithLast([1, 1, 2, 2], isSame: same) == [2, 3])
        #expect(CollectService.scrolledWithLast([2, 1, 2, nil, 2], isSame: same) == [0, 2, 4])
        #expect(CollectService.scrolledWithLast([1, nil], isSame: same) == [0, 1])
    }

    @Test func aStopOrAnOpenMenuIsPassedOn() {
        #expect(ControlActions.isFinal(RPCError(code: RPCErrorCode.stoppedByUser, message: "Stopped.")))
        #expect(!ControlActions.isFinal(RPCError(code: RPCErrorCode.notFound, message: "No such option.")))
    }

    @Test func aProcessThatEndedIsNotRunning() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()
        #expect(!ProcessInspector.exists(process.processIdentifier))
        #expect(ProcessInspector.exists(getpid()) && ProcessInspector.exists(1))
    }

    @Test func aRequestWithoutAnOptionReadsAsBefore() throws {
        let old = #"{"target":{"app":"Notes"},"action":"select","element":{"ref":"k1","exact":false}}"#
        #expect(try JSONDecoder().decode(ActMethod.Params.self, from: Data(old.utf8)).option == nil)
        let plain = try JSONEncoder().encode(ActMethod.Params(target: Target(app: "Notes"), element: nil, action: .select))
        #expect(!String(decoding: plain, as: UTF8.self).contains("option"))
    }
}
