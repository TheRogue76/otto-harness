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
    private var meter = SoundMeter()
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
        guard let level = meter.level(of: Samples.all(in: piece)) else { return hear(false) }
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
}

/// Measures how loud pieces of sound are that follow one another.
struct SoundMeter: Sendable {
    private var (lastIn, lastOut): (Float, Float) = (0, 0)

    /// How loud a piece is without its deepest tones, in decibels below the loudest there can be; nil for no
    /// sound at all.
    mutating func level(of piece: some Collection<Int16>) -> Float? {
        var (sum, isSilent) = (Float(0), true)
        for sample in piece {
            if sample != 0 { isSilent = false }
            let value = Float(sample) / 32_768
            lastOut = 0.925 * (lastOut + value - lastIn)
            lastIn = value
            sum += lastOut * lastOut
        }
        return isSilent ? nil : 10 * log10(sum / Float(SoundGate.piece) + 1e-12)
    }
}

/// Finds where in a phrase somebody speaks. It tells that as the gate does, by how much louder something is than
/// the room, but it may look ahead: a room that isn't known yet is judged by the next quiet moment, so quiet
/// speech is found and noise that is always as loud isn't.
struct VoiceFinder {
    /// How many decibels above the room a voice is.
    private static let above: Float = 8
    /// The quietest a room is taken to be, in decibels below the loudest there can be.
    private static let quietest: Float = -72
    /// How many of the last pieces have to be loud, of how many, so that a click isn't speech.
    private static let (loud, among) = (3, 10)
    /// How long a room is looked for before a piece, and after it, in pieces.
    static let (memory, ahead) = (250, 50)

    /// What is known of a piece of 20 ms.
    private struct Piece {
        /// How loud it is, with the one before it and with the four before it.
        var (now, smooth): (Float, Float)
        /// How loud the room is.
        var room: Float
        /// Whether it is one of enough loud ones.
        var isVoice = false
        var isLoud: Bool { now > room + VoiceFinder.above }
    }

    private var meter = SoundMeter()
    private var levels: [Float] = []
    private var pieces: [Piece] = []

    /// How many pieces there are.
    var count: Int { pieces.count }
    /// Those in which somebody speaks.
    var places: [Int] { pieces.indices.filter { pieces[$0].isVoice } }
    /// The last one of them.
    var last: Int? { pieces.lastIndex(where: \.isVoice) }

    /// Adds the next piece.
    mutating func take(_ samples: ArraySlice<Int16>) {
        guard let level = meter.level(of: samples) else {
            levels = []
            return pieces.append(Piece(now: -.infinity, smooth: .infinity, room: .infinity))
        }
        levels = (levels + [level]).suffix(5)
        let smooth = levels.reduce(0, +) / Float(levels.count)
        let room = pieces.suffix(Self.memory).reduce(smooth) { min($0, $1.smooth) }
        pieces.append(Piece(now: levels.suffix(2).reduce(0, +) / Float(min(levels.count, 2)), smooth: smooth, room: max(room, Self.quietest)))
        let from = max(0, count - 1 - Self.ahead)
        for index in from..<count { pieces[index].room = max(min(pieces[index].room, smooth), Self.quietest) }
        for index in from..<count where !pieces[index].isVoice {
            pieces[index].isVoice = pieces[max(0, index + 1 - Self.among)...index].count(where: \.isLoud) >= Self.loud
        }
    }

    /// The middle of the quietest tenth of a second in `range`.
    func quietest(in range: Range<Int>) -> Int {
        let quietest = range.min { pieces[$0].smooth < pieces[$1].smooth } ?? range.upperBound
        return max(quietest - 2, 1)
    }

    /// Forgets the first `pieces`.
    mutating func removeFirst(_ pieces: Int) { self.pieces.removeFirst(pieces) }
}
