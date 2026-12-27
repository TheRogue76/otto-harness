/// The little markup an AI may write in a line, as Pango shows it: bold, italics, code and links, of which
/// only the text stays.
enum AnswerMarkup {
    /// A line for a label that takes Pango's markup.
    static func pango(_ line: String) -> String {
        var (rest, made) = (line[...], "")
        while let first = rest.first {
            if let (tag, inner, after) = marked(rest, before: made.isEmpty ? nil : line[line.index(before: rest.startIndex)]) {
                made += "<\(tag)>\(tag == "tt" ? escaped(inner) : pango(String(inner)))</\(tag)>"
                rest = after
            } else if first == "[", let (text, after) = link(rest) {
                made += pango(String(text))
                rest = after
            } else {
                made += escaped(rest.prefix(1))
                rest = rest.dropFirst()
            }
        }
        return made
    }

    /// Text without what Pango takes for markup.
    static func escaped(_ text: Substring) -> String {
        text.reduce(into: "") { made, character in
            switch character {
            case "&": made += "&amp;"
            case "<": made += "&lt;"
            case ">": made += "&gt;"
            case "\0": break
            default: made.append(character)
            }
        }
    }

    /// The marked text that `text` starts with, by Pango's tag for it, and what follows. A star or line inside
    /// a word or beside a space marks nothing.
    private static func marked(_ text: Substring, before: Character?) -> (tag: String, inner: Substring, after: Substring)? {
        for (mark, tag) in [("**", "b"), ("__", "b"), ("`", "tt"), ("*", "i"), ("_", "i")] where text.hasPrefix(mark) {
            if tag != "tt", let before, before.isLetter || before.isNumber { continue }
            let inside = text.dropFirst(mark.count)
            guard let first = inside.first, tag == "tt" || !first.isWhitespace, let end = inside.dropFirst().range(of: mark)?.lowerBound else { continue }
            let inner = inside[..<end]
            let after = inside[inside.index(end, offsetBy: mark.count)...]
            if tag != "tt", inner.last?.isWhitespace == true || after.first.map({ $0.isLetter || $0.isNumber }) == true { continue }
            return (tag, inner, after)
        }
        return nil
    }

    /// The text of the link that `text` starts with, and what follows.
    private static func link(_ text: Substring) -> (text: Substring, after: Substring)? {
        guard let middle = text.range(of: "](")?.lowerBound, let end = text[middle...].firstIndex(of: ")") else { return nil }
        let name = text[text.index(after: text.startIndex)..<middle]
        guard !name.isEmpty, !name.contains("[") else { return nil }
        return (name, text[text.index(after: end)...])
    }
}
