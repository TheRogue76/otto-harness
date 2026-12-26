@testable import HarnessCore
import Testing
@testable import HarnessMac

struct AddressBarTests {
    @Test func theNoticeNamesTheAddressToOpen() {
        #expect(AddressBar.address(in: "https://example.com/a") == "https://example.com/a")
        #expect(AddressBar.address(in: " example.com/a?b=1 ") == "https://example.com/a?b=1")
        #expect(AddressBar.address(in: "weather in Cupertino") == "<url>" && AddressBar.address(in: "notes") == "<url>")
        #expect(AddressBar.notLoaded("example.com", minimized: true).message.contains("`window restore`"))
        let notice = AddressBar.notLoaded("example.com", minimized: false)
        #expect(notice.kind == ActionEffect.addressKind && notice.message.contains("isn't loaded until `key return`"))
    }
}
