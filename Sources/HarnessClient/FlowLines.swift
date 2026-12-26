import Foundation

/// Readies a flow file for a YAML parser: a line among its steps is taken to its end exactly as `do`
/// takes it, though in YAML ` #` starts a comment and `: ` makes a mapping, so it is put in quotes
/// first. Where YAML would still cut something off among the steps, the file is refused.
struct FlowLines {
    /// The steps being read: their indentation, and where the keys of the step being read start.
    private struct Steps {
        var indent: Int?
        var keys: Int?
        /// Whether the step being read started with a dash alone, so that its keys are still to come.
        var awaitsKeys = false
    }

    private var top: Int?
    private var steps: Steps?
    /// The indentation of the key a block of text belongs to, while its lines are being read.
    private var block: Int?
    /// The quotation mark, and how many brackets, that are open at the end of the line before.
    private var quote: Character?
    private var depth = 0

    /// `text` with every line among its steps, and every element `only_if` names, in quotes.
    static func quoted(in text: String) throws -> String {
        var reader = FlowLines()
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        return try lines.enumerated().map { try reader.read($1, number: $0 + 1) }.joined(separator: "\n")
    }

    private static func isBlank(_ character: Character) -> Bool { character == " " || character == "\t" }

    /// `line` as the YAML parser is to have it.
    private mutating func read(_ line: Substring, number: Int) throws -> String {
        let content = line.drop(while: Self.isBlank)
        let indent = line.count - content.count
        if let owner = block {
            if content.isEmpty || indent > owner { return String(line) }
            block = nil
        }
        if quote != nil || depth > 0 { return try kept(line, content, owner: indent, number: number) }
        guard let first = content.first, first != "#", !line.hasPrefix("---"), !line.hasPrefix("%") else { return String(line) }
        guard !line.prefix(indent).contains("\t") else { throw FlowError("line \(number) is indented with a tab, which YAML doesn't take: use spaces") }
        let isItem = first == "-" && content.dropFirst().first.map(Self.isBlank) ?? true
        if top == nil { top = indent }
        if indent == top, !isItem {
            steps = Self.key(content).map { FlowParser.phases.contains($0.name) } == true ? Steps() : nil
            return steps == nil ? String(line) : try kept(line, content, owner: indent, number: number)
        }
        guard steps != nil else { return String(line) }
        if isItem, steps?.indent ?? indent == indent { return try item(line, content, indent: indent, number: number) }
        if steps?.awaitsKeys == true { steps = Steps(indent: steps?.indent, keys: indent) }
        if indent == steps?.keys, let quoted = value(line, content, indent: indent) { return quoted }
        return try kept(line, content, owner: indent, number: number)
    }

    /// The line that starts a step.
    private mutating func item(_ line: Substring, _ content: Substring, indent: Int, number: Int) throws -> String {
        let step = content.dropFirst().drop(while: Self.isBlank)
        let start = line.count - step.count
        steps = Steps(indent: indent, keys: start, awaitsKeys: step.isEmpty || step.first == "#")
        guard let first = step.first, first != "#" else { return String(line) }
        let gap = String(repeating: " ", count: start - indent - 1)
        let line = Substring(String(line.prefix(indent)) + "-" + gap + String(step))
        if let quoted = value(line, step, indent: start) { return quoted }
        guard first.isLetter, Self.key(step) == nil else { return try kept(line, step, owner: Self.key(step) == nil ? indent : start, number: number) }
        return String(line.prefix(start)) + Self.quoted(step)
    }

    /// `line` with the line or the element that `content` gives as the value of `do` or `only_if` in
    /// quotes; nil when it gives neither, or in a form that YAML reads whole. An element in double
    /// quotes is a label, so they stay a part of it.
    private func value(_ line: Substring, _ content: Substring, indent: Int) -> String? {
        guard let (name, rest) = Self.key(content), ["do", "only_if"].contains(name) else { return nil }
        let value = rest.drop(while: Self.isBlank)
        guard let first = value.first, !"'|>&*!".contains(first), first != "\"" || name == "only_if" else { return nil }
        return String(line.prefix(indent)) + String(name) + ": " + Self.quoted(value)
    }

    /// `line` as it is, once it is known that YAML takes all of `content`, the part of it that is
    /// read. Follows the quotation marks and brackets of `content` that mean something to YAML, those
    /// where a value starts, and notes a block of text that starts at its end, whose lines are further
    /// in than `owner`.
    private mutating func kept(_ line: Substring, _ content: Substring, owner: Int, number: Int) throws -> String {
        var startsValue = quote == nil
        var isEscaped = false
        var previous: Character = " "
        for (offset, character) in content.enumerated() {
            defer { previous = character }
            if let open = quote {
                if isEscaped {
                    isEscaped = false
                } else if open == "\"", character == "\\" {
                    isEscaped = true
                } else if character == open {
                    quote = nil
                }
                continue
            }
            switch character {
            case "#" where Self.isBlank(previous):
                throw FlowError("line \(number): YAML takes what follows the # for a comment and would cut the line there; put a comment on a line of its own, and what holds a # in single quotes")
            case "\"" where startsValue, "'" where startsValue: quote = character
            case "{" where startsValue, "[" where startsValue: depth += 1
            case "}" where depth > 0, "]" where depth > 0: depth -= 1
            case "|" where startsValue, ">" where startsValue:
                if content.dropFirst(offset + 1).allSatisfy({ "-+".contains($0) || $0.isNumber || Self.isBlank($0) }) { block = owner }
            default: break
            }
            if Self.isBlank(character) {
                startsValue = startsValue || previous == ":"
            } else {
                startsValue = (character == "{" || character == "[" || character == ",") && depth > 0
            }
        }
        return String(line)
    }

    /// The key `text` starts with, in quotes or not, and what follows its colon; nil when it doesn't
    /// start with one.
    private static func key(_ text: Substring) -> (name: String, rest: Substring)? {
        let mark = text.first.flatMap { $0 == "\"" || $0 == "'" ? $0 : nil }
        let start = mark == nil ? text : text.dropFirst()
        let name = start.prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        var rest = start.dropFirst(name.count)
        if let mark {
            guard rest.first == mark else { return nil }
            rest = rest.dropFirst()
        }
        rest = rest.drop(while: isBlank)
        guard !name.isEmpty, rest.first == ":", rest.dropFirst().first.map(isBlank) ?? true else { return nil }
        return (String(name), rest.dropFirst())
    }

    /// `line` without the spaces at its ends, in single quotes.
    private static func quoted(_ line: Substring) -> String {
        "'" + line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "'", with: "''") + "'"
    }
}
