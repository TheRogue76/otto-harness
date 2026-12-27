import Foundation
@testable import HarnessCore
import Testing

@Suite struct SecretsTests {
    private func node(_ role: String, _ subrole: String? = nil, _ frame: CGRect? = nil, _ children: [RawNode] = []) -> RawNode {
        var node = RawNode(role: role)
        (node.subrole, node.frame, node.children) = (subrole, frame, children)
        return node
    }

    @Test func onlyPasswordFieldsAreFound() {
        let field = CGRect(x: 120, y: 80, width: 200, height: 20)
        let tree = node("AXWindow", nil, nil, [
            node("AXGroup", nil, nil, [node("AXTextField", "AXSecureTextField", field), node("AXTextField", nil, CGRect(x: 0, y: 0, width: 9, height: 9))]),
            node("AXTextField", "AXSecureTextField"),
        ])
        #expect(Secrets.fields(in: tree) == [field])
    }

    @Test func areasAreInThePicturesPixels() {
        let window = CGRect(x: 100, y: 50, width: 400, height: 300)
        let inside = CGRect(x: 120, y: 80, width: 200, height: 20)
        let areas = Secrets.areas(of: [inside, CGRect(x: 900, y: 900, width: 10, height: 10)], in: window, pixels: CGSize(width: 800, height: 600))
        #expect(areas == [CGRect(x: 39, y: 59, width: 402, height: 42)])
        #expect(Secrets.areas(of: [inside], in: .zero, pixels: .zero).isEmpty)
    }

    @Test func appsThatKeepPasswordsAreKnown() {
        #expect(Secrets.isKept(by: "com.apple.Passwords"))
        #expect(!Secrets.isKept(by: "com.apple.Notes"))
        #expect(!Secrets.isKept(by: nil))
    }
}
