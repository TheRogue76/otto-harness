import Foundation
import HarnessProtocol
import Testing

struct WebAddressTests {
    private func refusal(_ text: String) -> String? {
        do {
            _ = try WebAddress(text)
            return nil
        } catch {
            return (error as? WebAddress.Refusal)?.message
        }
    }

    @Test func anAddressIsTakenAsItIsAndANameIsCompleted() throws {
        let cases = [
            ("https://example.com/a?b=c#d", "https://example.com/a?b=c#d"), ("HTTP://Example.com", "http://Example.com"),
            ("file:///tmp/My page.html", "file:///tmp/My%20page.html"), ("file://localhost/tmp/a.html", "file://localhost/tmp/a.html"),
            ("About:Blank", "about:blank"), (" example.com ", "https://example.com"), ("example.com:8080/x", "https://example.com:8080/x"),
            ("example.com/a:b", "https://example.com/a:b"), ("localhost:3000/x", "http://localhost:3000/x"), ("127.0.0.1", "http://127.0.0.1"), ("http://10.1/a", "http://10.1/a"), ("https://invalid.example.com", "https://invalid.example.com"),
            ("[::1]:80", "http://[::1]:80"), ("https://[2001:db8::1]/", "https://[2001:db8::1]/"), ("bücher.example/ä", "https://bücher.example/ä"),
            ("https://ada:secret@example.com/", "https://ada:secret@example.com/"),
        ]
        for (given, taken) in cases { #expect(try WebAddress(given).text == taken, "\(given)") }
    }

    @Test func whatRunsCodeOrIsNoAddressIsRefused() {
        for given in ["javascript:alert(1)", "JavaScript:alert(1)", " javascript:alert(1)", "data:text/html,<p>x", "chrome://settings", "about:config", "view-source:https://example.com", "tel:123"] {
            #expect(refusal(given)?.contains("isn't opened") == true, "\(given)")
        }
        for given in ["", "cats", "two words", "https:example.com", "https://", "https:///x", "http://?q", "file://server/share", "file:/tmp/a", "/tmp/a.html", "~/a.html", "./a.html", "ada@example.com", "example..com", "java\nscript:alert(1)", "https://exa mple.com", "nosuch.invalid", "https://nosuch.invalid:80/a", "http://999.1.1.1/", "300.1.1.1"] {
            #expect(refusal(given) != nil, "\(given)")
        }
        #expect(refusal("/tmp/a.html")?.contains("file:///") == true)
    }

    @Test func aRefusalDoesNotRepeatTheAddress() {
        #expect(refusal("javascript:secret")?.contains("secret") == false)
        #expect(refusal("ada:secret@example.com")?.contains("secret") == false)
    }

    @Test func aNameAndPasswordAreNotShown() throws {
        #expect(try WebAddress("https://ada:secret@example.com/a@b").shown == "https://example.com/a@b")
        #expect(try WebAddress("https://example.com/a@b").shown == "https://example.com/a@b")
        #expect(WebAddress.withoutCredentials("https://a:b@c@example.com?x=@") == "https://example.com?x=@")
        #expect(WebAddress.withoutCredentials("about:blank") == "about:blank")
    }

    @Test func theAddressABrowserGivesBackIsKnownAsTheOneAsked() throws {
        let same = [
            ("https://example.com", "https://example.com/"), ("https://Example.com:443/a", "https://example.com/a"), ("http://example.com/a b", "http://example.com/a%20b"),
            ("https://example.com/a#b", "https://example.com/a"), ("https://example.com?q=1", "https://example.com/?q=1"), ("file://localhost/tmp/a", "file:///tmp/a"),
            ("https://ada:x@example.com/", "https://example.com/"), ("about:blank", "about:blank"),
        ]
        for (asked, given) in same { #expect(try WebAddress(asked).isSame(as: given), "\(asked)") }
        for (asked, given) in [("https://example.com", "http://example.com/"), ("https://example.com/a", "https://example.com/A"), ("https://example.com/a", "https://example.com/a?b"), ("https://example.com", "")] {
            #expect(try !WebAddress(asked).isSame(as: given), "\(asked)")
        }
    }
}
