import Foundation
import Testing
@testable import HarnessCore

struct AddressTextTests {
    @Test func anAddressIsOpenedWithTheSchemeItLacks() {
        #expect(AddressText.address(in: "https://example.com/a") == "https://example.com/a")
        #expect(AddressText.address(in: " example.com/a?b=1 ") == "https://example.com/a?b=1")
        #expect(AddressText.address(in: "localhost:8080/a") == "http://localhost:8080/a" && AddressText.address(in: "127.0.0.1") == "http://127.0.0.1")
        #expect(AddressText.address(in: "weather in Cupertino") == "<url>" && AddressText.address(in: "notes") == "<url>")
    }

    @Test func theNoticeSaysWhatStandsThereAndWhatLoadsIt() {
        let notice = AddressText.notLoaded("example.com/a ", how: "the page isn't loaded until key return.")
        #expect(notice?.kind == ActionEffect.addressKind)
        #expect(notice?.message == "“example.com/a” only stands in the address bar; the page isn't loaded until key return. launch https://example.com/a opens it in a tab.")
        #expect(AddressText.notLoaded(String(repeating: "a", count: 300), how: "")?.message.contains("aa…”") == true)
    }

    @Test func aCompletionIsNamedAndWhatWasAskedIsOpened() {
        let message = AddressText.notLoaded("example.com/first", asked: "example.com/fi ", how: "return loads it.")?.message
        #expect(message == "“example.com/first” only stands in the address bar (the browser completed what was put there); return loads it. launch https://example.com/fi opens it in a tab.")
        #expect(AddressText.notLoaded("example.com", asked: "example.com", how: "")?.message.contains("completed") == false)
    }

    @Test func anEmptyBarHasNothingToLoad() {
        #expect(AddressText.notLoaded("", how: "") == nil && AddressText.notLoaded(" \n", how: "") == nil)
    }
}
