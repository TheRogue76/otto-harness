import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// Text editors whose formatting a set would flatten.
enum FormattedEditor {
    /// Throws when setting the value of `target`, called `name`, would turn formatted text into
    /// plain text: a web editor with a heading, a list, a link, a table or an image, or a text view
    /// of the Mac's own with an image or a list. A link there may be one the app found by itself, so
    /// it says nothing.
    static func check(_ target: ResolvedElement, name: String) throws {
        guard target.raw.role == "AXTextArea" else { return }
        let read = AXReader(maxNodes: 400, maxDepth: 20, timeBudget: 0.5, rowsOutOfView: .skip).read(target.element)
        let formatting = FormattedText.formatting(of: read)
        guard let words = formatting.inWords ?? styled(target.element)?.inWords else { return }
        throw FormattedText.refusal(name: name, holding: words)
    }

    /// The most characters of a text view that are looked at.
    private static let limit = 20_000

    /// The formatting a text view's own attributes show; nil when it doesn't give them.
    private static func styled(_ element: AXUIElement) -> FormattedText.Formatting? {
        guard let length = (AX.attribute(element, "AXNumberOfCharacters") as? NSNumber)?.intValue, length > 0 else { return nil }
        var range = CFRange(location: 0, length: min(length, limit))
        var value: CFTypeRef?
        guard let parameter = AXValueCreate(.cfRange, &range),
              AXUIElementCopyParameterizedAttributeValue(element, "AXAttributedStringForRange" as CFString, parameter, &value) == .success,
              let text = value as? NSAttributedString else { return nil }
        return formatting(of: text)
    }

    /// The images and lists in `text`, as accessibility marks them.
    static func formatting(of text: NSAttributedString) -> FormattedText.Formatting {
        var found = FormattedText.Formatting()
        let whole = NSRange(location: 0, length: text.length)
        func count(_ name: String) -> Int {
            var runs = 0
            text.enumerateAttribute(NSAttributedString.Key(name), in: whole) { value, _, _ in
                if value != nil { runs += 1 }
            }
            return runs
        }
        found.images = count("AXAttachment")
        found.lists = count("AXListItemPrefix") > 0 ? 1 : 0
        return found
    }
}
