import Foundation
import HarnessProtocol

/// What a text editor holds that a plain text can't, and so a set of its value would flatten.
package enum FormattedText {
    /// What formatting a read of an editor shows.
    package struct Formatting: Equatable, Sendable {
        /// Paragraphs, headings and other blocks one below the other.
        package var blocks = 0
        package var lists = 0
        package var links = 0
        /// Images, tables and other things that aren't text.
        package var others = 0

        package init(blocks: Int = 0, lists: Int = 0, links: Int = 0, others: Int = 0) {
            self.blocks = blocks
            self.lists = lists
            self.links = links
            self.others = others
        }

        /// It in words, such as `3 blocks, a list and 2 links`; nil when a plain text could be all
        /// there is.
        package var inWords: String? {
            var parts: [String] = []
            if blocks > 1 { parts.append("\(blocks) blocks") }
            if lists > 0 { parts.append(lists == 1 ? "a list" : "\(lists) lists") }
            if links > 0 { parts.append(links == 1 ? "a link" : "\(links) links") }
            if others > 0 { parts.append(others == 1 ? "an image or table" : "\(others) images or tables") }
            guard let last = parts.popLast() else { return nil }
            return parts.isEmpty ? last : parts.joined(separator: ", ") + " and " + last
        }
    }

    private static let blockRoles: Set<String> = ["AXGroup", "AXHeading"]
    private static let otherRoles: Set<String> = ["AXImage", "AXTable"]

    /// The formatting of the web editor read as `editor`: its blocks, and the lists, links,
    /// pictures and tables in it.
    package static func formatting(of editor: RawNode) -> Formatting {
        var found = Formatting()
        func visit(_ node: RawNode) {
            for child in node.children {
                switch child.role {
                case "AXList": found.lists += 1
                case "AXLink": found.links += 1
                case let role where otherRoles.contains(role): found.others += 1
                default: break
                }
                visit(child)
            }
        }
        visit(editor)
        found.blocks = blocks(in: editor)
        return found
    }

    /// How many blocks with text in them stand directly in `node`, or in the only container in it.
    private static func blocks(in node: RawNode) -> Int {
        let children = node.children
        if children.count == 1, let only = children.first, blockRoles.contains(only.role), only.children.contains(where: { blockRoles.contains($0.role) }) {
            return blocks(in: only)
        }
        return children.count { blockRoles.contains($0.role) && holdsText($0) }
    }

    private static func holdsText(_ node: RawNode) -> Bool {
        if node.role == "AXStaticText" { return !(node.value ?? node.title ?? "").isEmpty }
        return node.children.contains(where: holdsText)
    }

    /// The error for a set that would flatten the editor called `name`, which holds `what`.
    package static func refusal(name: String, holding what: String) -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: "\(name) holds formatted text (\(what)), which a set would turn into plain text, so nothing was changed. Select what is to be replaced, with `key cmd+a` for all of it, and `type` or `paste` over it."
        )
    }
}
