import CSpeech
import Foundation

/// The speech model Otto fetches when the user says so, run by sherpa-onnx.
@safe final class SherpaEngine: PhraseModel {
    /// How much likelier names that are expected are. Much more, and they are heard where nobody said them.
    private static let namesScore: Float = 2.2

    private let ears: OpaquePointer
    private let spelling: NameSpelling

    struct Problem: LocalizedError {
        var errorDescription: String?
    }

    /// Loads the engine and its model from `folder`.
    init(folder: String, threads: Int = SherpaEngine.threads(cores: ProcessInfo.processInfo.activeProcessorCount)) throws {
        var made: OpaquePointer?
        let problem = unsafe otto_ears_open(folder, Int32(threads), Self.namesScore, &made)
        if let problem = unsafe problem {
            defer { unsafe free(problem) }
            throw Problem(errorDescription: unsafe String(cString: problem))
        }
        guard let made = unsafe made else { throw Problem(errorDescription: nil) }
        unsafe ears = made
        spelling = NameSpelling(vocabulary: (try? String(contentsOfFile: "\(folder)/bpe.vocab", encoding: .utf8)) ?? "")
    }

    deinit { unsafe otto_ears_close(ears) }

    /// How many threads it uses: half of the computer's, up to four, after which more don't help.
    static func threads(cores: Int) -> Int { min(max(cores / 2, 1), 4) }

    func words(in samples: [Int16], names: [String]) throws -> String {
        let floats = samples.map { Float($0) / 32_768 }
        guard let words = unsafe otto_ears_words(ears, names.compactMap(spelling.spelled).joined(separator: "/"), floats, Int32(floats.count)) else {
            throw Problem(errorDescription: "The engine takes no request.")
        }
        defer { unsafe free(words) }
        return unsafe String(cString: words).trimmingCharacters(in: .whitespaces)
    }
}

/// Writes names so that the engine takes them. It takes none of them when it can't spell one, and ends when a
/// word begins with a sign that means something to it.
struct NameSpelling {
    private let characters: Set<Character>
    private static let meaningful: Set<Character> = ["/", ":", "#", "@"]

    /// `vocabulary` has one token at the beginning of each line.
    init(vocabulary: String) {
        characters = Set(vocabulary.split(separator: "\n").compactMap { line in
            let token = line.prefix { $0 != "\t" }
            return token.count == 1 ? token.first : nil
        })
    }

    /// `name` without the signs it can't have; nil when letters can't be spelled or too little is left.
    func spelled(_ name: String) -> String? {
        var plain = ""
        for character in name.precomposedStringWithCanonicalMapping.replacing("’", with: "'") {
            if characters.contains(character), !Self.meaningful.contains(character) { plain.append(character) }
            else if character.isLetter || character.isNumber { return nil }
            else { plain.append(" ") }
        }
        let words = plain.split(separator: " ").joined(separator: " ")
        return words.count > 1 ? words : nil
    }
}
