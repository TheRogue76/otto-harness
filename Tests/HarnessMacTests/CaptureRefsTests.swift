@testable import HarnessCore
@testable import HarnessMac
import HarnessProtocol
import Testing

struct CaptureRefsTests {
    @Test func theRefsWithinAnElementAreItAndAllThatIsInIt() {
        let names = ["w", "form", "field", "inner", "deep", "button"]
        let nodes = names.map { (ref: $0, node: UINode(ref: $0, role: "AXGroup")) }
        let parents = ["form": "w", "field": "form", "inner": "field", "deep": "inner", "button": "form"]
        let capture = Settle.Capture(nodes: nodes, windowIDs: [:], parents: parents)
        #expect(capture.refs(within: "field") == ["field", "inner", "deep"])
        #expect(capture.refs(within: "button") == ["button"])
        #expect(capture.refs(within: "gone") == ["gone"])
    }
}
