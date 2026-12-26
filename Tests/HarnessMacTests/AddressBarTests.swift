import Foundation
@testable import HarnessCore
import Testing
@testable import HarnessMac

struct AddressBarTests {
    /// Whether a field whose holders have these roles, nearest first, is in the browser's own bar.
    private func isInBar(_ above: String...) -> Bool {
        AddressBar.isInBrowsersBar(-1, role: { above[$0] }, parent: { $0 + 1 < above.count ? $0 + 1 : nil })
    }

    @Test func theBarIsTheBrowsersOwnAndNotAPages() {
        #expect(isInBar("AXGroup", "AXToolbar", "AXGroup", "AXWindow"))
        #expect(!isInBar("AXToolbar", "AXGroup", "AXWebArea", "AXScrollArea", "AXGroup", "AXWindow"))
        #expect(!isInBar("AXGroup", "AXWebArea", "AXToolbar", "AXWindow"))
        #expect(!isInBar("AXGroup", "AXWindow") && !isInBar("AXToolbar", "AXGroup"))
    }

    @Test func theNoticeNamesTheAddressToOpen() {
        #expect(AddressBar.address(in: "https://example.com/a") == "https://example.com/a")
        #expect(AddressBar.address(in: " example.com/a?b=1 ") == "https://example.com/a?b=1")
        #expect(AddressBar.address(in: "localhost:8080/a") == "http://localhost:8080/a" && AddressBar.address(in: "127.0.0.1") == "http://127.0.0.1")
        #expect(AddressBar.address(in: "weather in Cupertino") == "<url>" && AddressBar.address(in: "notes") == "<url>")
        #expect(AddressBar.notLoaded("example.com", minimized: true)?.message.contains("window restore") == true)
        let notice = AddressBar.notLoaded("example.com", minimized: false)
        #expect(notice?.kind == ActionEffect.addressKind && notice?.message.contains("isn't loaded until key return") == true)
        #expect(notice?.message.contains("go https://example.com ") == true && notice?.message.contains("open https://example.com ") == true)
    }

    @Test func anEmptyBarHasNothingToLoad() {
        #expect(AddressBar.notLoaded("", minimized: false) == nil && AddressBar.notLoaded(" ", minimized: true) == nil)
    }

    @Test func whatTheBrowserAddsToAnAddressIsItsCompletion() {
        #expect(AddressBar.completion(of: "a.com/sec", in: "a.com/second.html") == NSRange(location: 9, length: 8))
        #expect(AddressBar.completion(of: "a.com", in: "a.com") == nil && AddressBar.completion(of: "", in: "a.com") == nil)
        #expect(AddressBar.completion(of: "http://a.com", in: "a.com") == nil)
    }

    @Test func typedTextTakesThePlaceOfWhatIsSelected() {
        let completed = AddressBar.inserting("m", into: "example.com", at: CFRange(location: 3, length: 8))
        #expect(completed.value == "exam" && completed.caret == 4)
        let middle = AddressBar.inserting("b/", into: "a.com/c", at: CFRange(location: 6, length: 0))
        #expect(middle.value == "a.com/b/c" && middle.caret == 8)
        #expect(AddressBar.inserting("x", into: "a.com/", at: nil).value == "a.com/x")
        #expect(AddressBar.inserting("x", into: "ab", at: CFRange(location: 9, length: 1)).value == "abx")
    }
}
