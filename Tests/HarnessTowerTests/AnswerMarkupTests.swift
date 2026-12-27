import Testing
@testable import HarnessTower

struct AnswerMarkupTests {
    @Test(arguments: [
        ("Plain words.", "Plain words."),
        ("**Tickets** cost 5", "<b>Tickets</b> cost 5"),
        ("not on the *summit* path", "not on the <i>summit</i> path"),
        ("run `a < b`", "run <tt>a &lt; b</tt>"),
        ("Fish & chips <b>", "Fish &amp; chips &lt;b&gt;"),
        ("2 * 3 * 4", "2 * 3 * 4"),
    ]) func markingsBecomePangos(_ text: String, _ markup: String) { #expect(AnswerMarkup.pango(text) == markup) }

    @Test func ofALinkOnlyTheTextStays() {
        #expect(AnswerMarkup.pango("See [Hours & fees](https://example.com/?a=1&b=2).") == "See Hours &amp; fees.")
    }
}
