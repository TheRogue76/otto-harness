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
