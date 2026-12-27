import Foundation

/// Tells by how loud it is when somebody begins to speak and when they pause, in a room that is never quite
/// quiet: what counts as quiet follows the sound of the room.
struct SoundGate: Sendable {
    /// What a piece of sound came to.
    enum Step: Equatable, Sendable {
        /// Somebody may be speaking: the sound from just before that on.
        case begins(Data)
        /// More of what they say.
        case goesOn(Data)
        /// It has been quiet for long enough for that to have been all.
        case pauses
    }

    /// How sound is told from quiet.
    struct Measures: Sendable {
        /// How many decibels above the room something has to be to be heard, and to be heard still.
        var (begins, lasts): (Float, Float) = (8, 6)
        /// The quietest a room is taken to be, in decibels below the loudest there can be.
        var quietest: Float = -58
        /// The loudest a room is taken to be while little is known of it.
        var unknown: Float = -50
        /// How many of the last pieces have to be loud, of how many, so that a click isn't speech.
        var (loud, among) = (3, 10)
        /// How long the room is listened to for how quiet it gets, in pieces.
        var memory = 250
        /// How long it is quiet before what was said has ended, in pieces.
        var pause = 40
        /// How much of the sound before the first loud moment is kept, in pieces.
        var before = 25
    }

    /// How many samples a piece has: 20 ms.
    static let piece = Samples.rate / 50

    private let measures: Measures
    private var rest = Data()
    private var kept: [Data] = []
    private var levels: [Float] = []
    private var smooth: [Float] = []
    private var loudness: [Bool] = []
    private var (lastIn, lastOut): (Float, Float) = (0, 0)
    private var isLoud = false
    private var quiet = 0
    /// Whether somebody is taken to be speaking.
    private(set) var isOpen = false

    init(_ measures: Measures = Measures()) { self.measures = measures }

    /// Takes sound in and says what it came to, in order.
    mutating func take(_ sound: Data) -> [Step] {
        rest += sound
        var steps: [Step] = []
        let size = Self.piece * 2
        while rest.count >= size {
            let piece = Data(rest.prefix(size))
            rest = Data(rest.dropFirst(size))
            note(piece)
            if isOpen {
                if case .goesOn(let more)? = steps.last { steps[steps.count - 1] = .goesOn(more + piece) } else { steps.append(.goesOn(piece)) }
                if quiet >= measures.pause {
                    isOpen = false
                    steps.append(.pauses)
                }
            } else {
                kept.append(piece)
                if kept.count > measures.before { kept.removeFirst() }
                if quiet == 0 {
                    isOpen = true
                    steps.append(.begins(kept.reduce(Data(), +)))
                    kept = []
                }
            }
        }
        return steps
    }

    /// Takes what is being said to have ended, though it isn't quiet. What is loud from now on begins anew.
    mutating func cut() {
        (isOpen, quiet) = (false, measures.pause)
        (kept, loudness) = ([], [])
    }

    /// Notes how loud a piece is, and for how long nobody has been speaking. Silence without any sound at all is
    /// a microphone that isn't on and says nothing about the room.
    private mutating func note(_ piece: Data) {
        guard let level = level(of: piece) else { return hear(false) }
        smooth = Array((smooth + [level]).suffix(5))
        levels = Array((levels + [smooth.reduce(0, +) / Float(smooth.count)]).suffix(measures.memory))
        var room = max(levels.min() ?? level, measures.quietest)
        if levels.count < Self.known { room = min(room, measures.unknown) }
        let now = smooth.suffix(2).reduce(0, +) / Float(min(smooth.count, 2))
        isLoud = now > room + (isLoud ? measures.lasts : measures.begins)
        hear(isLoud)
    }

    /// How many pieces it takes to know a room.
    private static let known = 50

    private mutating func hear(_ isLoud: Bool) {
        loudness = Array((loudness + [isLoud]).suffix(measures.among))
        quiet = loudness.filter { $0 }.count >= measures.loud ? 0 : quiet + 1
    }

    /// How loud a piece is without its deepest tones, in decibels below the loudest there can be; nil for no
    /// sound at all.
    private mutating func level(of piece: Data) -> Float? {
        var (sum, isSilent) = (Float(0), true)
        for sample in Samples.all(in: piece) {
            if sample != 0 { isSilent = false }
            let value = Float(sample) / 32_768
            lastOut = 0.925 * (lastOut + value - lastIn)
            lastIn = value
            sum += lastOut * lastOut
        }
        return isSilent ? nil : 10 * log10(sum / Float(Self.piece) + 1e-12)
    }
}
