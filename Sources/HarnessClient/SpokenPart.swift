import Foundation

/// The first part of what is being said that can be acted on, taken from words that may go on.
struct SpokenPart: Equatable {
    /// What the part comes to.
    enum Meaning: Equatable {
        case known(SpokenRequest)
        /// It only says to stay in the background.
        case background
        /// No known request starts here.
        case unknown
    }

    var meaning: Meaning
    /// The words of it as they were said.
    var text: String
    /// How many words it takes, the ones that join it to the next included.
    var count: Int

    /// The parts of all that was said, when Otto knows each of them and none is a text to type; nil otherwise.
    static func known(in words: ArraySlice<String>, after last: SpokenRequest?) -> [SpokenPart]? {
        var (rest, last, parts) = (words, last, [SpokenPart]())
        while let part = first(of: rest, isFinished: true, after: last) {
            switch part.meaning {
            case .unknown: return nil
            case .known(let request) where request.isDictated: return nil
            case .known(let request): last = request
            case .background: break
            }
            parts.append(part)
            rest = rest.dropFirst(part.count)
        }
        return parts
    }

    /// The first part of `words`; nil when there is none, or when it is a text to type that may go on.
    static func first(of words: ArraySlice<String>, isFinished: Bool, after last: SpokenRequest?) -> SpokenPart? {
        let start = words.prefix { joins($0) || bare($0).isEmpty }.count
        let rest = Array(words.dropFirst(start))
        guard !rest.isEmpty else { return nil }
        let whole = rest.joined(separator: " ")
        if ["type", "write", "enter"].contains(bare(rest[0])) {
            guard isFinished else { return nil }
            if let request = SpokenRequest.understood(SpokenRequest.asTyped(whole)) {
                return SpokenPart(meaning: .known(request), text: whole, count: words.count)
            }
        }
        for end in ends(in: rest) where isFinished || joins(rest[end]) || rest.count - end >= leastAfterStop {
            let text = rest[..<end].joined(separator: " ")
            let next = rest[end...].prefix { joins($0) }.count
            guard var meaning = meaning(of: text, after: last), joins(rest[end]) || !quitsFront(meaning) else { continue }
            let after = Array(rest[(end + next)...])
            let nextEnd = ends(in: after).first ?? after.count
            if case .known(var request) = meaning, SpokenRequest.isBackgroundAlone(after[..<nextEnd].joined(separator: " ")) {
                request.inBackground = true
                meaning = .known(request)
                return SpokenPart(meaning: meaning, text: text, count: start + end + next + nextEnd)
            }
            return SpokenPart(meaning: meaning, text: text, count: start + end + next)
        }
        if let meaning = meaning(of: whole, after: last) {
            return SpokenPart(meaning: meaning, text: whole, count: words.count)
        }
        return SpokenPart(meaning: .unknown, text: whole, count: words.count)
    }

    /// What `words` have after those that were `before` them, which may be written otherwise by now, as “YouTube” after
    /// “you tube”: the place is found by the last letters before it.
    static func rest(of words: [String], after before: [String]) -> ArraySlice<String> {
        guard !before.isEmpty else { return words[...] }
        let known = lastLetters(before[...])
        let places = (0...words.count).filter { abs($0 - before.count) <= mostMoved }
        let found = places.map { (place: $0, difference: difference(known, lastLetters(words[..<$0]))) }
            .min { ($0.difference, abs($0.place - before.count)) < ($1.difference, abs($1.place - before.count)) }
        guard let found, found.difference <= known.count / 2 else { return words.dropFirst(before.count) }
        return words[found.place...]
    }

    /// By how many words the place where a sentence ended may move as words are written otherwise.
    private static let mostMoved = 8

    private static func lastLetters(_ words: ArraySlice<String>) -> [Character] {
        words.suffix(12).joined().lowercased().filter { $0.isLetter || $0.isNumber }.suffix(40)
    }

    /// How many letters have to be changed, added or left out to make one of the other.
    private static func difference(_ one: [Character], _ other: [Character]) -> Int {
        var row = Array(0...other.count)
        for (line, letter) in one.enumerated() {
            var corner = row[0]
            row[0] = line + 1
            for column in other.indices {
                let changed = corner + (letter == other[column] ? 0 : 1)
                corner = row[column + 1]
                row[column + 1] = min(changed, row[column] + 1, corner + 1)
            }
        }
        return row[other.count]
    }

    /// How many of `words` can be handed on while the user goes on speaking: up to the end of a sentence, or up to a comma
    /// when that is enough to go by; 0 for none. The speech model writes commas between requests that are said in one go.
    static func handable(in words: ArraySlice<String>, after last: SpokenRequest?) -> Int {
        let ended = words.indices.dropLast(leastAfterStop).last { index in
            let word = words[index].trimmingCharacters(in: CharacterSet(charactersIn: "\"”’')"))
            guard let mark = word.last else { return false }
            if ".!?".contains(mark) { return !["mr.", "mrs.", "ms.", "dr.", "st.", "vs."].contains(word.lowercased()) }
            guard mark == "," else { return false }
            let part = words[...index]
            return part.count >= leastBeforeComma || known(in: part, after: last)?.isEmpty == false
        }
        return ended.map { $0 - words.startIndex + 1 } ?? 0
    }

    /// How many words a part has at least that ends at a comma, unless Otto knows it: “no wait,” says nothing yet.
    private static let leastBeforeComma = 3

    /// How many words have to follow a comma or a full stop while the user still speaks. The recognizer puts them in as
    /// it goes and takes them back, as in “press save. As”.
    private static let leastAfterStop = 2

    private static func meaning(of text: String, after last: SpokenRequest?) -> Meaning? {
        let said = SpokenRequest.asTyped(text)
        if SpokenRequest.isBackgroundAlone(said) { return .background }
        return SpokenRequest.understood(said, after: last).map(Meaning.known)
    }

    /// Whether it quits the app in front, without naming it.
    private static func quitsFront(_ meaning: Meaning) -> Bool {
        if case .known(let request) = meaning { request.quitsApp && request.app == nil } else { false }
    }

    /// Where a part may end: before a word that joins, and after a comma or the end of a sentence.
    private static func ends(in words: [String]) -> [Int] {
        words.indices.dropFirst().filter { index in joins(words[index]) || words[index - 1].last.map { ",.;!?".contains($0) } == true }
    }

    private static func joins(_ word: String) -> Bool { ["and", "then", "also", "plus"].contains(bare(word)) }

    private static func bare(_ word: String) -> String { word.lowercased().trimmingCharacters(in: .punctuationCharacters) }
}
