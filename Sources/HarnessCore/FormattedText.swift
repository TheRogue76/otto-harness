import Foundation
import HarnessProtocol

/// What a text editor holds that a plain text can't, and so a set of its value would flatten.
/// Several paragraphs aren't, since a code editor's lines and a chat's are blocks as well.
package enum FormattedText {
    /// What formatting a read of an editor shows.
    package struct Formatting: Equatable, Sendable {
        package var headings = 0
        package var lists = 0
        package var links = 0
        package var tables = 0
        package var images = 0

        package init(headings: Int = 0, lists: Int = 0, links: Int = 0, tables: Int = 0, images: Int = 0) {
            self.headings = headings
            self.lists = lists
            self.links = links
            self.tables = tables
            self.images = images
        }

        /// It in words, such as `a list and 2 links`; nil when there is none.
        package var inWords: String? {
            let counted: [(Int, String, String)] = [
                (headings, "a heading", "headings"), (lists, "a list", "lists"), (links, "a link", "links"),
                (tables, "a table", "tables"), (images, "an image", "images"),
            ]
            var parts = counted.filter { $0.0 > 0 }.map { $0.0 == 1 ? $0.1 : "\($0.0) \($0.2)" }
            guard let last = parts.popLast() else { return nil }
            return parts.isEmpty ? last : parts.joined(separator: ", ") + " and " + last
        }
    }

    /// The formatting of the web editor read as `editor`.
    package static func formatting(of editor: RawNode) -> Formatting {
        var found = Formatting()
        func visit(_ node: RawNode) {
            for child in node.children {
                switch child.role {
                case "AXHeading": found.headings += 1
                case "AXList": found.lists += 1
                case "AXLink": found.links += 1
                case "AXTable": found.tables += 1
                case "AXImage": found.images += 1
                default: break
                }
                visit(child)
            }
        }
        visit(editor)
        return found
    }

    /// The error for a set that would flatten the editor called `name`, which holds `what`;
    /// `selectAll` is the key that selects all of it, and `typing` the line that types over that.
    package static func refusal(name: String, holding what: String, selectAll: String = "cmd+a", typing: String = "type") -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: "\(name) holds formatted text (\(what)), which a set would turn into plain text, so nothing was changed. Select what is to be replaced, with key \(selectAll) for all of it, and \(typing) or paste over it."
        )
    }
}
