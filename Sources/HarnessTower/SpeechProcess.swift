import Foundation
import Glibc
import HarnessProtocol

/// The process that turns sound into words for the bar that started it. It takes sound on its input, writes a
/// line each time the words change, and ends when nobody writes to it any more.
enum SpeechProcess {
    /// Tells this program that it is this process.
    static let variable = "TOWER_SPEECH"

    /// The sound that has come and hasn't been listened to yet, so that none is lost while the engine loads.
    final class Inbox: @unchecked Sendable {
        private let changed = NSCondition()
        private var frames: [SoundFrame] = []
        private var hasEnded = false

        func add(_ frame: SoundFrame) {
            changed.withLock { frames.append(frame) }
            changed.signal()
        }

        /// No more will come.
        func end() {
            changed.withLock { hasEnded = true }
            changed.signal()
        }

        /// The next one, with all the sound that is there in one piece, waiting for it; nil at the end. Names
        /// come before the sound of their request, however late they were told.
        func next() -> SoundFrame? {
            changed.lock()
            defer { changed.unlock() }
            while frames.isEmpty, !hasEnded { changed.wait() }
            guard !frames.isEmpty else { return nil }
            if let names = frames.prefix(while: { $0 != .end && $0 != .drop }).lastIndex(where: \.isNames) {
                defer { frames = frames.enumerated().filter { $0.offset > names || !$0.element.isNames }.map(\.element) }
                return frames[names]
            }
            var sound = Data()
            while case .sound(let more)? = frames.first {
                sound += more
                frames.removeFirst()
            }
            return sound.isEmpty ? frames.removeFirst() : .sound(sound)
        }
    }

    static func main() -> Never {
        let own = dup(1)
        let nowhere = unsafe open("/dev/null", O_WRONLY | O_CLOEXEC)
        for output in [Int32(1), 2] { dup2(nowhere, output) }
        let inbox = Inbox()
        Thread.detachNewThread {
            read(into: inbox)
            exit(0)
        }
        let say: (SpeechLine) -> Void = { line in
            let data = line.data
            _ = unsafe data.withUnsafeBytes { unsafe write(own, $0.baseAddress, $0.count) }
        }
        do {
            let environment = ProcessInfo.processInfo.environment
            try serve(SpeechEngines.load(from: HarnessProduct.environmentValue(SpeechEngines.folderVariable, in: environment)), inbox, say)
        } catch {
            say(SpeechLine(problem: error.localizedDescription))
            exit(1)
        }
        exit(0)
    }

    private static func read(into inbox: Inbox) {
        var (bytes, buffer) = (Data(), [UInt8](repeating: 0, count: 1 << 16))
        while case let count = unsafe Glibc.read(0, &buffer, buffer.count), count > 0 {
            bytes += buffer.prefix(count)
            do {
                while let frame = try SoundFrame.next(in: &bytes) { inbox.add(frame) }
            } catch { return }
        }
    }

    /// Listens to one request after another until no more sound can come.
    static func serve(_ engine: any SpeechEngine, _ inbox: Inbox, _ say: (SpeechLine) -> Void) throws {
        say(SpeechLine(isReady: true))
        var (request, words, hasBegun) = (1, "", false)
        while let frame = inbox.next() {
            switch frame {
            case .names(let names): engine.expect(names)
            case .sound(let sound):
                let before = hasBegun ? [] : SpeechSilence.samples(engine.silence.before)
                hasBegun = true
                let heard = try engine.hear(before + Samples.all(in: sound))
                guard heard != words else { continue }
                words = heard
                say(SpeechLine(request: request, words: heard))
            case .end:
                let after = hasBegun ? SpeechSilence.samples(engine.silence.after) : []
                if !after.isEmpty { _ = try engine.hear(after) }
                say(SpeechLine(request: request, words: try engine.finish(), isFinal: true))
                (request, words, hasBegun) = (request + 1, "", false)
            case .drop:
                engine.reset()
                (request, words, hasBegun) = (request + 1, "", false)
            }
        }
    }
}
