#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessProtocol

/// The text inside an element in reading order.
package enum ReadText {
    /// Roles whose text runs on in the same line as their neighbours'.
    package static let inlineRoles: Set<String> = ["AXStaticText", "AXLink", "AXImage"]
    /// Roles whose text is what the user typed into them, their value.
    package static let inputRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]

    private enum Piece {
        case text(String)
        case lineBreak
    }

    /// All the text inside `node`, in reading order: inline text joined into lines, a line per
    /// block. A container's own label counts only when nothing inside it has text, so labels
    /// that repeat their contents aren't read twice.
    package static func text(of node: RawNode) -> String {
        var lines: [String] = []
        var line = ""
        func flush() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { lines.append(trimmed) }
            line = ""
        }
        for piece in pieces(node) {
            switch piece {
            case .lineBreak: flush()
            case .text(let text): line = join(line, text)
            }
        }
        flush()
        return lines.joined(separator: "\n")
    }

    private static func pieces(_ node: RawNode) -> [Piece] {
        guard node.windowButtonName == nil else { return [] }
        let inner = node.children.flatMap(pieces)
        let content: [Piece]
        if inner.contains(where: { if case .text = $0 { true } else { false } }) {
            content = inner
        } else if let own = ownText(node) {
            content = [.text(own)]
        } else {
            return []
        }
        return isInline(node) ? content : [.lineBreak] + content + [.lineBreak]
    }

    /// Whether `node`'s text runs on in its neighbours' line: inline roles, and a group with no label
    /// of its own around inline text whose frames show one line, as web pages make for highlighted words.
    package static func isInline(_ node: RawNode) -> Bool {
        if inlineRoles.contains(node.role) { return true }
        guard node.role == "AXGroup", node.label == nil, !node.children.isEmpty,
              node.children.allSatisfy({ inlineRoles.contains($0.role) && $0.children.isEmpty }) else { return false }
        guard let height = node.frame?.height, let tallest = node.children.compactMap({ $0.frame?.height }).max(), tallest > 0 else {
            return false
        }
        return height <= tallest * 1.6
    }

    /// The element's own text: what's typed into an input, a static text's text, otherwise its label.
    package static func ownText(_ node: RawNode) -> String? {
        let text: String?
        if inputRoles.contains(node.role) {
            text = node.value == node.placeholder ? nil : node.value
        } else if node.role == "AXStaticText" {
            text = node.value ?? node.label
        } else {
            text = node.label
        }
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// `line` and `text` with a space between, unless punctuation or brackets make it unnatural.
    package static func join(_ line: String, _ text: String) -> String {
        guard let last = line.last, let first = text.first else { return line + text }
        if last.isWhitespace || first.isWhitespace || ".,;:!?)]}’”%".contains(first) || "([{‘“".contains(last) {
            return line + text
        }
        return line + " " + text
    }

    /// Whether `node` is a link that goes somewhere, or has one inside.
    package static func hasLink(_ node: RawNode) -> Bool {
        (node.role == "AXLink" && node.url != nil) || node.children.contains(where: hasLink)
    }

    /// Elements inside `node` that weren't read because a limit was reached.
    package static func unread(in node: RawNode) -> Int {
        node.unread + node.children.reduce(0) { $0 + unread(in: $1) }
    }
}