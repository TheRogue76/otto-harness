import Foundation

/// A model that hears what is said as a whole, and not while it comes.
protocol PhraseModel: AnyObject {
    /// The words in `samples`, 16,000 a second, in which `names` are likelier.
    func words(in samples: [Int16], names: [String]) throws -> String
}

/// Has a model that hears phrases as a whole follow what is being said: it runs again over all of a phrase as
/// more of it comes. It gets only sound with a voice in it, since it makes up words for silence and noise, and
/// long speech piece by piece, since it gets slower and worse with length.
final class PhraseEngine: SpeechEngine {
    /// How sound is handed on, in pieces of 20 ms.
    struct Measures {
        /// How much new sound the words are worked out again for.
        var step = 10
        /// How much is kept from before a voice, and from after it.
        var (before, after) = (25, 15)
        /// How long a phrase is before the next pause ends it, and how long it may be without one.
        var (long, longest) = (750, 1_250)
        /// How much of the end of one that is too long is searched for the quietest place to cut it.
        var search = 250
    }

    private let model: any PhraseModel
    private let measures: Measures
    private var names: [String] = []
    /// The words of the phrases that have ended.
    private var settled: [String] = []
    private var words = ""
    /// The sound of the phrase, what is known of it, and what has come of the next piece.
    private var (sound, rest): ([Int16], [Int16]) = ([], [])
    private var voice = VoiceFinder()
    /// How many pieces the model had when it ran last.
    private var heard = 0

    init(_ model: any PhraseModel, _ measures: Measures = Measures()) { (self.model, self.measures) = (model, measures) }

    func expect(_ names: [String]) { self.names = names }

    func hear(_ samples: [Int16]) throws -> String {
        try take(samples)
        let wanted = spans
        if Self.length(of: wanted) >= heard + measures.step { try listen(to: wanted) }
        return all
    }

    func finish() throws -> String {
        defer { reset() }
        try listen(to: spans)
        return all
    }

    func reset() {
        (names, settled, words, sound, rest, heard) = ([], [], "", [], [], 0)
        voice = VoiceFinder()
    }

    private var all: String { (settled + [words]).filter { !$0.isEmpty }.joined(separator: " ") }

    /// Adds sound to the phrase, and ends it where it is long enough.
    private func take(_ samples: [Int16]) throws {
        rest += samples
        var start = 0
        while rest.count - start >= SoundGate.piece {
            for _ in 0..<measures.step where rest.count - start >= SoundGate.piece {
                let piece = rest[start..<start + SoundGate.piece]
                sound += piece
                voice.take(piece)
                start += SoundGate.piece
            }
            try settle()
        }
        rest.removeFirst(start)
    }

    /// Ends the phrase at a pause once it is long, and where it is quietest once it is too long.
    private func settle() throws {
        guard let last = voice.last else { return drop(voice.count - VoiceFinder.memory) }
        let wanted = spans
        let length = Self.length(of: wanted)
        if length >= measures.long, voice.count - last > measures.after {
            try end(at: last + 1 + measures.after, wanted)
        } else if length >= measures.longest {
            let cut = voice.quietest(in: voice.count - measures.search..<voice.count)
            try end(at: cut, wanted.filter { $0.lowerBound < cut }.map { $0.clamped(to: 0..<cut) })
        }
    }

    /// Takes the words of the phrase up to `cut` for good, and begins a new one there.
    private func end(at cut: Int, _ wanted: [Range<Int>]) throws {
        try listen(to: wanted)
        settled.append(words)
        (words, heard) = ("", 0)
        drop(cut)
    }

    private func drop(_ pieces: Int) {
        guard pieces > 0 else { return }
        sound.removeFirst(pieces * SoundGate.piece)
        voice.removeFirst(pieces)
    }

    /// Runs the model over `wanted`, unless it has just heard that.
    private func listen(to wanted: [Range<Int>]) throws {
        let length = Self.length(of: wanted)
        guard length != heard else { return }
        words = try model.words(in: wanted.flatMap { sound[$0.lowerBound * SoundGate.piece..<$0.upperBound * SoundGate.piece] }, names: names)
        heard = length
    }

    /// The parts of the phrase with a voice in them, and a little around each.
    private var spans: [Range<Int>] {
        voice.places.reduce(into: []) { spans, place in
            let span = max(0, place - measures.before)..<min(voice.count, place + 1 + measures.after)
            if let last = spans.last, last.upperBound >= span.lowerBound { spans[spans.count - 1] = last.lowerBound..<span.upperBound } else { spans.append(span) }
        }
    }

    private static func length(of spans: [Range<Int>]) -> Int { spans.reduce(0) { $0 + $1.count } }
}
