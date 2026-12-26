import Foundation

/// What is wrong with a line, told to its writer.
struct LineProblem: Error, Equatable {
    var message: String

    init(_ message: String) {
        self.message = message
    }
}

/// What follows a command that takes options: its words, and its `name=value` options in order. A
/// word or a value may sit in double quotes, where `\"` and `\\` stand for a quote and a backslash.
struct LineWords: Equatable {
    /// One word, and whether it was written in quotes.
    struct Word: Equatable {
        var text: String
        var quoted: Bool

        /// The word lowercased when it was written without quotes; nil in quotes, where it is
        /// never one of a command's own words.
        var bare: String? { quoted ? nil : text.lowercased() }
    }

    var words: [Word] = []
    var options: [(name: String, value: String)] = []

    /// The words and options of `text`; an option `command` doesn't take, of `names`, is refused.
    init(_ text: String, for command: String, options names: [String]) throws {
        for (word, equals) in try Self.split(text, for: command) {
            guard let equals, !word.quoted else {
                words.append(word)
                continue
            }
            let name = String(word.text.prefix(equals))
            guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "-") }) else {
                words.append(word)
                continue
            }
            guard names.contains(name.lowercased()) else {
                let list = names.isEmpty ? "" : "; its options are " + names.map { $0 + "=" }.joined(separator: ", ")
                throw LineProblem("\(command) has no option \(name)=\(list)")
            }
            options.append((name.lowercased(), String(word.text.dropFirst(equals + 1))))
        }
    }

    static func == (left: LineWords, right: LineWords) -> Bool {
        left.words == right.words && left.options.map(\.name) == right.options.map(\.name) && left.options.map(\.value) == right.options.map(\.value)
    }

    /// The last value given for an option.
    func value(_ name: String) -> String? {
        options.last { $0.name == name }?.value
    }

    /// Every value given for an option, in order.
    func values(_ name: String) -> [String] {
        options.filter { $0.name == name }.map(\.value)
    }

    /// An option's value as a number within `range`.
    func number(_ name: String, in range: ClosedRange<Double>, for command: String) throws -> Double? {
        guard let text = value(name) else { return nil }
        guard let number = Double(text), range.contains(number) else {
            throw LineProblem("\(command)'s \(name)= takes a number from \(range.lowerBound.short) to \(range.upperBound.short)")
        }
        return number
    }

    /// An option's value, one of `choices`.
    func choice(_ name: String, of choices: [String], for command: String) throws -> String? {
        guard let text = value(name)?.lowercased() else { return nil }
        guard choices.contains(text) else { throw LineProblem("\(command)'s \(name)= takes \(choices.joined(separator: " or "))") }
        return text
    }

    /// The `env=NAME=value` options as variables.
    func environment(for command: String) throws -> [String: String] {
        var variables: [String: String] = [:]
        for pair in values("env") {
            guard let equals = pair.firstIndex(of: "="), equals != pair.startIndex else {
                throw LineProblem("\(command)'s env= takes a name and a value, like env=DEBUG=1")
            }
            variables[String(pair[..<equals])] = String(pair[pair.index(after: equals)...])
        }
        return variables
    }

    /// `text` split at spaces outside double quotes, each word with how many characters come
    /// before the first `=` outside quotes.
    private static func split(_ text: String, for command: String) throws -> [(Word, equals: Int?)] {
        var found: [(Word, equals: Int?)] = []
        var rest = Substring(text).drop { $0.isWhitespace }
        while !rest.isEmpty {
            var word = Word(text: "", quoted: rest.first == "\"")
            var equals: Int?
            while let next = rest.first, !next.isWhitespace {
                if next == "\"" {
                    guard let (inner, after) = LiveLines.quotedLabel(rest) else { throw LineProblem("\(command) needs a closing double quote") }
                    word.text += inner
                    rest = after
                    continue
                }
                if next == "=", equals == nil { equals = word.text.count }
                word.text.append(next)
                rest = rest.dropFirst()
            }
            found.append((word, equals))
            rest = rest.drop { $0.isWhitespace }
        }
        return found
    }
}

extension Double {
    /// The number without a needless `.0`.
    var short: String { self == rounded() && abs(self) < 1e15 ? String(Int(self)) : String(self) }
}
