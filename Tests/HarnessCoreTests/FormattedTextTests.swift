import Foundation
import Testing
@testable import HarnessCore

struct FormattedTextTests {
    private func text(_ value: String) -> RawNode { RawNode(role: "AXStaticText", value: value) }
    private func block(_ children: RawNode...) -> RawNode { RawNode(role: "AXGroup", children: children) }
    private func editor(_ children: RawNode...) -> RawNode { RawNode(role: "AXTextArea", children: children) }

    @Test func plainTextHasNoFormattingHoweverManyLines() {
        #expect(FormattedText.formatting(of: editor()).inWords == nil)
        #expect(FormattedText.formatting(of: editor(text("One"), text("Two"))).inWords == nil)
        #expect(FormattedText.formatting(of: editor(block(text("let a = 1")), block(text("let b = 2")), block())).inWords == nil)
        #expect(FormattedText.formatting(of: editor(block(block(text("One")), block(text("Two"))))).inWords == nil)
    }

    @Test func structureIsFormatting() {
        let link = RawNode(role: "AXLink", title: "Guide", children: [text("Guide")])
        #expect(FormattedText.formatting(of: editor(block(text("See "), link))).inWords == "a link")
        let list = RawNode(role: "AXList", children: [block(text("a")), block(text("b"))])
        let rich = editor(RawNode(role: "AXHeading", children: [text("Plan")]), block(text("See "), link, link), list)
        #expect(FormattedText.formatting(of: rich).inWords == "a heading, a list and 2 links")
        #expect(FormattedText.formatting(of: editor(RawNode(role: "AXTable"), RawNode(role: "AXImage"))).inWords == "a table and an image")
    }

    @Test func theRefusalSaysWhatToDoInstead() {
        let error = FormattedText.refusal(name: "textarea “Body”", holding: "a list")
        #expect(error.message.contains("(a list)") && error.message.contains("nothing was changed") && error.message.contains("key cmd+a for all of it, and type or paste over it"))
        let other = FormattedText.refusal(name: "textarea “Body”", holding: "a list", selectAll: "ctrl+a", typing: "type real")
        #expect(other.message.contains("key ctrl+a for all of it, and type real or paste over it"))
    }
}
