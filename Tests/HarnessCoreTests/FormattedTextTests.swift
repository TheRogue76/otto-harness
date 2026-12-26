import Foundation
import Testing
@testable import HarnessCore

struct FormattedTextTests {
    private func text(_ value: String) -> RawNode { RawNode(role: "AXStaticText", value: value) }
    private func block(_ children: RawNode...) -> RawNode { RawNode(role: "AXGroup", children: children) }
    private func editor(_ children: RawNode...) -> RawNode { RawNode(role: "AXTextArea", children: children) }

    @Test func plainTextHasNoFormatting() {
        #expect(FormattedText.formatting(of: editor()).inWords == nil)
        #expect(FormattedText.formatting(of: editor(text("One"), text("Two"))).inWords == nil)
        #expect(FormattedText.formatting(of: editor(block(text("One paragraph")))).inWords == nil)
        #expect(FormattedText.formatting(of: editor(block(text("One")), block())).inWords == nil)
    }

    @Test func blocksListsAndLinksAreFormatting() {
        #expect(FormattedText.formatting(of: editor(block(text("One")), block(text("Two")))).inWords == "2 blocks")
        #expect(FormattedText.formatting(of: editor(block(block(text("One")), block(text("Two"))))).inWords == "2 blocks")
        let link = RawNode(role: "AXLink", title: "Guide", children: [text("Guide")])
        #expect(FormattedText.formatting(of: editor(block(text("See "), link))).inWords == "a link")
        let list = RawNode(role: "AXList", children: [block(text("a")), block(text("b"))])
        let rich = editor(RawNode(role: "AXHeading", children: [text("Plan")]), block(text("See "), link, link), list)
        #expect(FormattedText.formatting(of: rich).inWords == "2 blocks, a list and 2 links")
    }

    @Test func theRefusalSaysWhatToDoInstead() {
        let error = FormattedText.refusal(name: "textarea “Body”", holding: "a list")
        #expect(error.message.contains("(a list)") && error.message.contains("nothing was changed") && error.message.contains("`paste`"))
    }
}
