import Foundation
import Testing
@testable import HarnessTower

/// Sound of a made-up room, in which a voice is a tone that comes and goes as syllables do.
private struct Scene {
    private var random = SystemRandomNumberGenerator()
    private var at = 0

    /// Noise of up to `noise` with a voice as loud as `voice` on top.
    mutating func sound(_ seconds: Double, noise: Double, voice: Double = 0) -> [Int16] {
        (0..<Int(seconds * Double(Samples.rate))).map { _ in
            at += 1
            let syllable = at / 1_600 % 3 == 2 ? 0 : voice
            return Int16((Double.random(in: -noise...noise, using: &random) + syllable * sin(Double(at) * 0.25)).rounded())
        }
    }
}

/// Counts what it is given in place of a model.
private final class CountingModel: PhraseModel {
    private(set) var lengths: [Double] = []
    private(set) var names: [[String]] = []
    func words(in samples: [Int16], names: [String]) throws -> String {
        lengths.append(Double(samples.count) / Double(Samples.rate))
        self.names.append(names)
        return "\(lengths.count)"
    }
}

struct PhraseEngineTests {
    private let model = CountingModel()
    private let engine: PhraseEngine

    init() { engine = PhraseEngine(model) }

    /// Hands sound on as a microphone does, 0.1 s at a time.
    private func hear(_ sound: [Int16], every step: Int = 1_600) throws {
        for start in stride(from: 0, to: sound.count, by: step) { _ = try engine.hear(Array(sound[start..<min(start + step, sound.count)])) }
    }

    @Test(arguments: [0.0, 1, 12, 300, 4_000]) func soundWithoutAVoiceIsNeverHandedOn(_ noise: Double) throws {
        var scene = Scene()
        try hear(scene.sound(8, noise: noise))
        #expect(try engine.finish() == "")
        #expect(model.lengths.isEmpty)
    }

    @Test(arguments: [(12.0, 3_000.0), (1, 90), (600, 6_000)]) func aVoiceIsHeardWithoutTheQuietAroundIt(_ noise: Double, _ voice: Double) throws {
        var scene = Scene()
        try hear(scene.sound(3, noise: noise))
        #expect(model.lengths.isEmpty)
        try hear(scene.sound(2, noise: noise, voice: voice) + scene.sound(0.5, noise: noise))
        let runs = model.lengths.count
        #expect((8...13).contains(runs))
        try hear(scene.sound(4, noise: noise))
        #expect(model.lengths.count == runs)
        #expect(try engine.finish() == "\(model.lengths.count)")
        #expect(model.lengths.count <= runs + 1)
        #expect((2.5...3.1).contains(model.lengths.last!))
    }

    @Test func aVoiceFromTheFirstMomentIsHeard() throws {
        var scene = Scene()
        try hear(scene.sound(1, noise: 300, voice: 6_000))
        _ = try engine.finish()
        #expect(model.lengths.last! > 0.9)
    }

    @Test func itRunsAgainForEachFifthOfASecond() throws {
        var scene = Scene()
        try hear(scene.sound(1, noise: 5) + scene.sound(3, noise: 5, voice: 3_000), every: 320)
        #expect(zip(model.lengths, model.lengths.dropFirst()).allSatisfy { $1 - $0 >= 0.199 })
        #expect(model.lengths.count > 10)
    }

    @Test func aLongBreakIsLeftOut() throws {
        var scene = Scene()
        try hear(scene.sound(1, noise: 5, voice: 3_000) + scene.sound(5, noise: 5) + scene.sound(1, noise: 5, voice: 3_000))
        _ = try engine.finish()
        #expect((2.5...3.2).contains(model.lengths.last!))
    }

    @Test func longSpeechIsSettledAtAPause() throws {
        var scene = Scene()
        engine.expect(["Trail"])
        try hear(scene.sound(16, noise: 5, voice: 3_000) + scene.sound(1, noise: 5))
        let first = model.lengths.count
        #expect((15.5...16.8).contains(model.lengths.last!))
        try hear(scene.sound(2, noise: 5, voice: 3_000))
        #expect(try engine.finish() == "\(first) \(model.lengths.count)")
        #expect(model.lengths.last! < 3)
        #expect(model.names.allSatisfy { $0 == ["Trail"] })
    }

    @Test func speechWithoutAPauseIsCutWhereItIsQuietest() throws {
        var scene = Scene()
        let sound = scene.sound(21, noise: 5, voice: 3_000) + scene.sound(0.12, noise: 5) + scene.sound(9, noise: 5, voice: 3_000)
        for every in [1_600, sound.count] {
            let before = model.lengths.count
            try hear(sound, every: every)
            _ = try engine.finish()
            let lengths = model.lengths.dropFirst(before)
            #expect(lengths.max()! <= 25.2)
            #expect((4...10).contains(lengths.last!))
        }
    }

    @Test func eachRequestBeginsAnew() throws {
        var scene = Scene()
        engine.expect(["Trail"])
        try hear(scene.sound(1, noise: 5, voice: 3_000))
        #expect(try engine.finish() != "")
        #expect(try engine.finish() == "")
        try hear(scene.sound(1, noise: 5, voice: 3_000))
        engine.reset()
        #expect(try engine.finish() == "")
        #expect(model.names.last == [])
    }
}

struct NameSpellingTests {
    private let spelling = NameSpelling(vocabulary: "<unk>\t0\n▁the\t-1\n" + "▁abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZé'-:/%1".map { "\($0)\t-2\n" }.joined())

    @Test(arguments: [("Text Editor", "Text Editor"), ("Send/Later", "Send Later"), ("Trail: Maps", "Trail Maps"), ("#camp @home", "camp home"), ("Cafe\u{301}", "Café"), ("Shirin’s", "Shirin's"), ("R&D", "R D")])
    func signsThatMeanSomethingAreLeftOut(_ name: String, _ spelled: String) { #expect(spelling.spelled(name) == spelled) }

    @Test(arguments: ["漢字", "Kamp 7", "C++", "…", ""]) func whatCantBeSpelledIsNotTold(_ name: String) { #expect(spelling.spelled(name) == nil) }
}
