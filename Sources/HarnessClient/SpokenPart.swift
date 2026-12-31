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
    /// Whether it has ended: something follows it, or the user has finished.
    var isClosed: Bool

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
                return SpokenPart(meaning: .known(request), text: whole, count: words.count, isClosed: true)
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
                return SpokenPart(meaning: meaning, text: text, count: start + end + next + nextEnd, isClosed: true)
            }
            return SpokenPart(meaning: meaning, text: text, count: start + end + next, isClosed: true)
        }
        if let meaning = meaning(of: whole, after: last) {
            return SpokenPart(meaning: meaning, text: whole, count: words.count, isClosed: isFinished)
        }
        return SpokenPart(meaning: .unknown, text: whole, count: words.count, isClosed: isFinished || ends(in: rest).contains { joins(rest[$0]) || rest.count - $0 >= leastAfterStop })
    }

    /// How many of `words` make up the sentences that have ended while the user goes on speaking; 0 for none.
    static func sentences(in words: ArraySlice<String>) -> Int {
        let ended = words.indices.dropLast(leastAfterStop).last { index in
            let word = words[index].trimmingCharacters(in: CharacterSet(charactersIn: "\"”’')"))
            return word.last.map { ".!?".contains($0) } == true && !["mr.", "mrs.", "ms.", "dr.", "st.", "vs."].contains(word.lowercased())
        }
        return ended.map { $0 - words.startIndex + 1 } ?? 0
    }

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
