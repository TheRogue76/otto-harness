import Foundation
import Glibc
import HarnessClient
import Synchronization

/// The microphone while it is on: a program of the desktop's sound server that hands on what it records. It
/// is started again when it ends or gives no sound, and ends with this process whatever becomes of it.
final class Microphone: @unchecked Sendable {
    /// What has come from it so far.
    struct State: Equatable, Sendable {
        /// The input's name; empty while there is none.
        var device = ""
        /// How many pieces of sound have come. None is not the same as pieces that are quiet.
        var pieces = 0
        /// The loudest sample so far, from 0 to 1.
        var peak: Float = 0
        var starts = 0
        /// Whether it is a headset's that is still being turned on, and gives silence until then.
        var isGettingReady = false
        /// Whether the headset was waited for long enough and its microphone never came on.
        var neverCameOn = false
        /// Why it can't record at all.
        var failure: String?
        /// Whether the input it listened to isn't connected any more.
        var isGone = false
        /// Whether it is given up, by itself.
        var hasEnded = false

        /// Whether it can hear, as the bar is told.
        var sound: TalkSound { isGettingReady ? .awaited(from: .headset) : pieces > 0 ? .arrived : .expected }
        /// Whether no sound at all has come and none is on its way.
        var isDead: Bool { pieces == 0 && !isGettingReady }
        /// Whether it can't record, and never will.
        var hasGivenUp: Bool { failure != nil || neverCameOn }
    }

    /// How often it is started before it is given up.
    static let mostStarts = 4

    /// How long one that stays on has to have given sound for its starts to be counted anew.
    private static let steady: Duration = .seconds(5)

    /// How a headset is waited for, whose microphone the desktop turns on once something records.
    struct Waiting: Sendable {
        /// How often the sound server is asked whether it is on.
        var asks: Duration = .milliseconds(250)
        /// How long it is on and silent before the silence is taken for the headset's own: some give nothing
        /// but zeros while nobody speaks.
        var silence: Duration = .milliseconds(1_500)
        /// How long it may take to come on.
        var longest: Duration = .seconds(6)
    }

    private let state = Mutex(State())
    private let isOn = Mutex(true)
    private let wanted: String
    private let read: @Sendable () -> SoundInputs
    private let patience: Duration
    private let waiting: Waiting
    private let stays: Bool
    private let hear: @Sendable (Data) -> Void
    private let wake: (read: Int32, write: Int32)
    private let done = DispatchSemaphore(value: 0)

    /// Turns on the input with the id `wanted`, or the usual one, and hands on each piece of sound: 16-bit
    /// samples, 16,000 a second. `patience` is how long it may give no sound before it is started again. One that
    /// `stays` on is started as often as it takes as long as it gives sound in between, and never goes on with
    /// another input than the one it began with.
    init(_ wanted: String, stays: Bool = false, patience: Duration = .milliseconds(1_500), waiting: Waiting = Waiting(), read: @escaping @Sendable () -> SoundInputs = { .read() }, hear: @escaping @Sendable (Data) -> Void) {
        (self.wanted, self.stays, self.patience, self.waiting, self.read, self.hear) = (wanted, stays, patience, waiting, read, hear)
        var ends: [Int32] = [-1, -1]
        _ = ChildProcess.join(&ends)
        wake = (ends[0], ends[1])
        let thread = Thread { [self] in
            run()
            done.signal()
        }
        thread.name = "otto.microphone"
        thread.start()
    }

    deinit {
        close(wake.read)
        close(wake.write)
    }

    var now: State { state.withLock { $0 } }

    /// Turns it off, after the sound that was on its way has been handed on.
    func stop() {
        guard isOn.withLock({ $0 ? { $0 = false; return true }(&$0) : false }) else { return }
        var byte: UInt8 = 1
        _ = unsafe write(wake.write, &byte, 1)
    }

    /// Turns it off and waits until it is.
    func stopAndWait() async {
        stop()
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { [done] in
                done.wait()
                done.signal()
                continuation.resume()
            }
        }
    }

    private var goesOn: Bool { isOn.withLock { $0 } }

    /// Starts it, again and again if need be. All of it is on one thread, since the program is told to end
    /// when the thread that started it does.
    private func run() {
        var (start, first): (Int, String?) = (0, nil)
        while start < Self.mostStarts, goesOn {
            start += 1
            let inputs = read()
            let device = stays && first != nil ? inputs.devices.first { $0.id == first } : inputs.wanted(wanted)
            if stays, first != nil, device == nil, inputs.recorder != nil {
                state.withLock { $0.isGone = true }
                break
            }
            state.withLock { ($0.device, $0.starts, $0.failure) = (device?.name ?? "", start, inputs.recorder == nil ? SoundInputs.missing : nil) }
            if inputs.recorder == nil { break }
            if let device, device.isHeadset, !device.isOn { awaitHeadset() }
            if let device, let command = inputs.command(for: device), let child = Self.start(command) {
                let (before, since) = (now.pieces, ContinuousClock.now)
                record(child)
                child.end()
                if now.pieces > before { first = device.id }
                if stays, now.pieces > before, .now - since > Self.steady { start = 0 }
                pause(.milliseconds(150))
            } else {
                pause(patience)
            }
        }
        if goesOn { state.withLock { $0.hasEnded = true } }
    }

    /// Notes that the headset isn't on, and asks the sound server on a thread of its own until it is, unless its
    /// sound comes before. Being on is not enough by itself, since the connection still has to be made then.
    private func awaitHeadset() {
        let isNew = state.withLock { state in
            guard !state.isGettingReady, state.peak == 0 else { return false }
            state.isGettingReady = true
            return true
        }
        guard isNew else { return }
        let started = ContinuousClock.now
        let thread = Thread { [self] in
            var since: ContinuousClock.Instant?
            while goesOn, now.isGettingReady {
                Thread.sleep(forTimeInterval: waiting.asks / .seconds(1))
                since = read().wanted(wanted)?.isOn == true ? since ?? .now : nil
                if let since, .now - since >= waiting.silence { state.withLock { $0.isGettingReady = false } }
                if since == nil, .now - started >= waiting.longest { return state.withLock { $0.neverCameOn = $0.isGettingReady } }
            }
        }
        thread.name = "otto.headset"
        thread.start()
    }

    /// Starts the program so that it writes at once and ends with this thread, where the tools for that are
    /// there.
    private static func start(_ command: [String]) -> ChildProcess? {
        var command = command
        if let tool = Programs.find("stdbuf", in: "") { command = [tool, "-o0"] + command }
        if let tool = Programs.find("setpriv", in: "") { command = [tool, "--pdeathsig", "TERM", "--"] + command }
        return try? ChildProcess(command[0], Array(command.dropFirst()))
    }

    /// Hands on what the program records until it is turned off, ends or gives no sound for too long.
    private func record(_ child: ChildProcess) {
        var odd = Data()
        while goesOn {
            guard wait(for: child.output, patience) else { break }
            let sound = child.read(most: 8_192)
            if sound.isEmpty { return }
            take(sound, &odd)
        }
        guard !goesOn else { return }
        child.terminate()
        let deadline = ContinuousClock.now + .milliseconds(200)
        while ContinuousClock.now < deadline, wait(for: child.output, .milliseconds(200), untilStopped: false), case let sound = child.read(most: 8_192), !sound.isEmpty { take(sound, &odd) }
    }

    /// Hands on whole samples and keeps half of one for the next time.
    private func take(_ sound: Data, _ odd: inout Data) {
        var whole = odd + sound
        odd = whole.count.isMultiple(of: 2) ? Data() : Data([whole.removeLast()])
        guard !whole.isEmpty else { return }
        let peak = Samples.peak(of: whole)
        state.withLock {
            $0.pieces += 1
            $0.peak = max($0.peak, peak)
            if peak > 0 { ($0.isGettingReady, $0.neverCameOn) = (false, false) }
        }
        hear(whole)
    }

    /// Whether there is something to read before `limit` has passed, or with `untilStopped` before it is
    /// turned off.
    private func wait(for output: Int32, _ limit: Duration, untilStopped: Bool = true) -> Bool {
        var watched = [pollfd(fd: output, events: Int16(POLLIN), revents: 0), pollfd(fd: untilStopped ? wake.read : -1, events: Int16(POLLIN), revents: 0)]
        let count = unsafe poll(&watched, 2, Int32(limit / .milliseconds(1)))
        return count > 0 && watched[0].revents != 0
    }

    private func pause(_ time: Duration) { _ = wait(for: -1, time) }
}

/// Sound as 16-bit samples.
enum Samples {
    /// How many there are in a second.
    static let rate = 16_000

    static func all(in sound: Data) -> [Int16] {
        let bytes = [UInt8](sound)
        return stride(from: 0, to: bytes.count - 1, by: 2).map { Int16(bitPattern: UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8) }
    }

    /// The loudest, from 0 to 1.
    static func peak(of sound: Data) -> Float { Float(all(in: sound).reduce(0) { max($0, abs(Int32($1))) }) / 32_768 }
}
