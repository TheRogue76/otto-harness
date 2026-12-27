import CoreGraphics
import Foundation
@testable import HarnessClient
import HarnessProtocol
import Testing
@testable import HarnessCore
@testable import HarnessMac

struct ErrorCodeTests {
    @Test func codesAreStable() {
        #expect(RPCErrorCode.pairingDenied == 1001)
        #expect(RPCErrorCode.permissionMissing == 1002)
        #expect(RPCErrorCode.failed == 1003)
        #expect(RPCErrorCode.stoppedByUser == 1004)
        #expect(RPCErrorCode.blockedByPolicy == 1005)
        #expect(RPCErrorCode.windowClaimed == 1006)
        #expect(RPCErrorCode.inputBusy == 1007)
        #expect(RPCErrorCode.notFound == 1008)
        #expect(RPCErrorCode.ambiguous == 1009)
        #expect(RPCErrorCode.disabled == 1010)
        #expect(RPCErrorCode.timedOut == 1011)
        #expect(RPCErrorCode.declined == 1012)
    }

    private func hit(_ key: String, _ label: String) -> ElementSearch.Hit {
        let frame = CGRect(x: 10, y: 10, width: 80, height: 20)
        let node = RawNode(key: AnyHashable(key), role: "AXButton", title: label, actions: ["AXPress"], frame: frame)
        return ElementSearch.Hit(raw: node, path: [], visible: frame)
    }

    private func code(_ hits: [ElementSearch.Hit]) -> Int? {
        do {
            _ = try ElementSearch.single(hits, selector: ElementSelector(text: "Save"), describe: { $0.raw.title ?? "" })
            return nil
        } catch let error as RPCError {
            return error.code
        } catch {
            return nil
        }
    }

    @Test func searchesSayWhetherNothingOrTooMuchMatched() {
        #expect(code([]) == RPCErrorCode.notFound)
        #expect(code([hit("a", "Save draft"), hit("b", "Save all")]) == RPCErrorCode.ambiguous)
        #expect(code([hit("a", "Save draft")]) == nil)
    }
}

struct WaitRecognitionTests {
    @Test func recognitionNeedsText() {
        #expect(throws: RPCError.self) { try AppControl.checkRecognizable(ElementSelector(role: "button", ocr: true)) }
        #expect(throws: RPCError.self) { try AppControl.checkRecognizable(ElementSelector(text: "", ocr: true)) }
        #expect(throws: Never.self) { try AppControl.checkRecognizable(ElementSelector(text: "Done", ocr: true)) }
        #expect(throws: Never.self) { try AppControl.checkRecognizable(ElementSelector(role: "button")) }
    }
}
