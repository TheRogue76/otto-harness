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

    @Test func aFieldScrolledOutOfViewIsLeftOut() {
        let list = CGRect(x: 0, y: 100, width: 300, height: 200)
        let fields = [CGRect(x: 10, y: 150, width: 100, height: 20), CGRect(x: 10, y: 290, width: 100, height: 20), CGRect(x: 10, y: 400, width: 100, height: 20)]
        let area = node("AXScrollArea", nil, list, [node("AXGroup", nil, nil, fields.map { node("AXTextField", "AXSecureTextField", $0) })])
        #expect(Secrets.fields(in: node("AXWindow", nil, nil, [area])) == [fields[0], CGRect(x: 10, y: 290, width: 100, height: 10)])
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

    @Test func appsThatKeepPasswordsAreKnownOnLinux() {
        #expect(Secrets.isKept(by: ["org.gnome.world.secrets"]))
        #expect(Secrets.isKept(by: ["keepassxc", "org.example.other"]))
        #expect(!Secrets.isKept(by: ["org.gnome.texteditor"]))
        #expect(!Secrets.isKept(by: []))
        #expect(!Secrets.isKept(by: "keepassxc"))
    }
}
