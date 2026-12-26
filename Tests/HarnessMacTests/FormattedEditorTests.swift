import Foundation
import HarnessCore
import Testing
@testable import HarnessMac

struct FormattedEditorTests {
    @Test func linksPicturesAndListsInATextViewAreFormatting() {
        let text = NSMutableAttributedString(string: "See the guide")
        #expect(FormattedEditor.formatting(of: text).inWords == nil)
        text.addAttribute(NSAttributedString.Key("AXFont"), value: ["AXFontSize": 12], range: NSRange(location: 0, length: 3))
        #expect(FormattedEditor.formatting(of: text).inWords == nil)
        text.addAttribute(NSAttributedString.Key("AXLink"), value: "https://example.com", range: NSRange(location: 8, length: 5))
        #expect(FormattedEditor.formatting(of: text).inWords == "a link")
    }
}
