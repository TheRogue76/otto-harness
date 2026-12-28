import Foundation
import Testing
@testable import HarnessTower

struct SoundGateTests {
    /// Sound of a made-up room, in which a voice is a tone.
    private struct Room {
        private var random = SystemRandomNumberGenerator()
        private var at = 0

        /// Noise of up to `noise` with a tone as loud as `voice` on top.
        mutating func sound(_ seconds: Double, noise: Double, voice: Double = 0) -> Data {
            let samples = (0..<Int(seconds * Double(Samples.rate))).map { _ -> Int16 in
                at += 1
                return Int16((Double.random(in: -noise...noise, using: &random) + voice * sin(Double(at) * 0.25)).rounded())
            }
            return samples.withUnsafeBufferPointer { unsafe Data(buffer: $0) }
        }
    }

    /// The steps by their first letters, and how much sound came with them.
    private func told(_ steps: [SoundGate.Step]) -> (String, Int) {
        steps.reduce(into: ("", 0)) { told, step in
            switch step {
            case .begins(let sound): told = (told.0 + "b", told.1 + sound.count)
            case .goesOn(let sound): told = (told.0 + (told.0.last == "g" ? "" : "g"), told.1 + sound.count)
            case .pauses: told.0 += "p"
            }
        }
    }

    private func seconds(_ bytes: Int) -> Double { Double(bytes) / Double(2 * Samples.rate) }

    @Test(arguments: [(3.0, 3_000.0), (300, 3_000), (1_200, 9_000)]) func aVoiceIsToldFromTheRoom(_ noise: Double, _ voice: Double) {
        var (gate, room) = (SoundGate(), Room())
        _ = gate.take(room.sound(4, noise: noise))
        #expect(gate.take(room.sound(4, noise: noise)).isEmpty)
        for _ in 0..<3 {
            let (steps, bytes) = told(gate.take(room.sound(1, noise: noise, voice: voice) + room.sound(2, noise: noise)))
            #expect(steps == "bgp")
            #expect((2.2...2.6).contains(seconds(bytes)))
        }
    }

    @Test func aShortBreakEndsNothing() {
        var (gate, room) = (SoundGate(), Room())
        _ = gate.take(room.sound(2, noise: 20))
        let steps = gate.take(room.sound(0.5, noise: 20, voice: 3_000) + room.sound(0.6, noise: 20) + room.sound(0.5, noise: 20, voice: 3_000) + room.sound(1.2, noise: 20))
        #expect(told(steps).0 == "bgp")
    }

    @Test func theSoundJustBeforeIsKept() {
        var (gate, room) = (SoundGate(), Room())
        _ = gate.take(room.sound(2, noise: 20))
        guard case .begins(let sound)? = gate.take(room.sound(0.2, noise: 20, voice: 3_000)).first else { Issue.record("nothing began"); return }
        #expect(sound.count == 25 * 2 * SoundGate.piece)
    }

    @Test func aClickIsNoVoice() {
        var (gate, room) = (SoundGate(), Room())
        _ = gate.take(room.sound(2, noise: 20))
        #expect(gate.take(room.sound(0.01, noise: 20, voice: 5_000) + room.sound(1, noise: 20)).isEmpty)
    }

    @Test func aRoomThatGetsLouderIsQuietAgainAfterAWhile() {
        var (gate, room) = (SoundGate(), Room())
        _ = gate.take(room.sound(2, noise: 10))
        #expect(told(gate.take(room.sound(8, noise: 400))).0 == "bgp")
        #expect(gate.take(room.sound(4, noise: 400)).isEmpty)
    }

    @Test func noSoundAtAllSaysNothingOfTheRoom() {
        var (gate, room) = (SoundGate(), Room())
        #expect(gate.take(Data(count: 12 * 2 * Samples.rate)).isEmpty)
        _ = gate.take(room.sound(2, noise: 300))
        #expect(!gate.isOpen)
        #expect(told(gate.take(room.sound(1, noise: 300, voice: 4_000) + room.sound(1.5, noise: 300))).0 == "bgp")
    }

    @Test func whatIsCutOffBeginsAnewWithTheNextLoudSound() {
        var (gate, room) = (SoundGate(), Room())
        _ = gate.take(room.sound(2, noise: 20))
        _ = gate.take(room.sound(1, noise: 20, voice: 3_000))
        gate.cut()
        #expect(!gate.isOpen)
        #expect(told(gate.take(room.sound(0.5, noise: 20, voice: 3_000))).0 == "bg")
    }

    @Test func howItArrivesDoesntMatter() {
        var (whole, parts, room) = (SoundGate(), SoundGate(), Room())
        let sound = room.sound(2, noise: 20) + room.sound(0.7, noise: 20, voice: 3_000) + room.sound(1.5, noise: 20)
        var steps: [SoundGate.Step] = []
        for start in stride(from: 0, to: sound.count, by: 333) { steps += parts.take(sound.subdata(in: start..<min(start + 333, sound.count))) }
        #expect(told(steps) == told(whole.take(sound)))
    }
}
