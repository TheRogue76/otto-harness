import Foundation
import HarnessProtocol

/// Turns what is said into text, on this computer.
@MainActor
protocol Listening: AnyObject {
    /// What has come from the microphone so far.
    var state: Microphone.State { get }
    /// Starts listening with the input called `microphone`, or the desktop's own when that is empty, passing on
    /// all the words heard so far each time they change, and why listening ended when it does so by itself.
    func start(from microphone: String, heard: @escaping @MainActor (String) -> Void, failed: @escaping @MainActor (any Error) -> Void)
    /// Ends listening and gives all that was said, which is nothing when the microphone wasn't on yet.
    func finish() async throws -> String
    /// Ends listening and drops what was said.
    func cancel()
}

/// Why nothing was understood.
enum SpeechProblem: LocalizedError, Equatable {
    /// The microphone gave no sound at all, or only silence.
    case noSound(from: String)
    /// The microphone that listened isn't connected any more.
    case gone(String)
    /// Nothing on this computer records.
    case noRecorder(String)
    case tooSlow
    /// The process that listens has ended, with what it said of that.
    case ended(String?)

    var errorDescription: String? {
        switch self {
        case .noSound(let name): "No sound came from \(name.isEmpty ? "the microphone" : name). Pick another microphone under Talk in \(HarnessProduct.displayName)."
        case .gone(let name): "\(name.isEmpty ? "The microphone" : name) isn't connected any more, so nobody is listening."
        case .noRecorder(let why): why
        case .tooSlow: "The words took too long to come. Try again."
        case .ended(let why?): "What turns speech into text couldn't start: \(why)"
        case .ended(nil): "What turns speech into text stopped working. Try again."
        }
    }
}

/// The process that turns sound into words, as the one that started it sees it.
final class SpeechWorker: @unchecked Sendable {
    private let child: ChildProcess
    private let writing = DispatchQueue(label: "otto.speech.sound", qos: .userInitiated)
    let started = ContinuousClock.now
    /// How many requests have been ended or dropped.
    @MainActor private(set) var requests = 0
    @MainActor private(set) var isReady = false
    @MainActor private(set) var hasEnded = false
    @MainActor private var problem: String?
    /// Gets each line about a request.
    @MainActor var said: (SpeechLine) -> Void = { _ in }
    /// Is told why no more will come.
    @MainActor var ended: (SpeechProblem) -> Void = { _ in }

    init(program: String, environment: [String: String]) throws {
        child = try ChildProcess(program, environment: environment, takesInput: true)
        let (child, reader) = (child, Lines())
        Thread.detachNewThread { [weak self] in
            while case let more = child.read(), !more.isEmpty {
                let lines = reader.add(more).compactMap { try? JSONDecoder().decode(SpeechLine.self, from: $0) }
                Task { @MainActor [weak self] in lines.forEach { self?.take($0) } }
            }
            child.end()
            Task { @MainActor [weak self] in self?.close() }
        }
    }

    deinit { child.terminate() }

    /// Splits what comes into lines.
    private final class Lines: @unchecked Sendable {
        private var unread = Data()
        func add(_ more: Data) -> [Data] {
            unread += more
            var parts = unread.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map { Data($0) }
            unread = parts.removeLast()
            return parts
        }
    }

    @MainActor private func take(_ line: SpeechLine) {
        if line.isReady == true { isReady = true }
        if let why = line.problem { problem = why }
        if line.request > 0 { said(line) }
    }

    @MainActor private func close() {
        hasEnded = true
        ended(.ended(problem))
    }

    /// Tells names that may come up in the request.
    func expect(_ names: [String]) { send(.names(names)) }

    /// Hands on sound, without waiting until it is taken.
    func hear(_ sound: Data) { send(.sound(sound)) }

    private func send(_ frame: SoundFrame) { writing.async { [child] in _ = child.write(frame.data) } }

    /// Ends the request, whose last words then come, or drops it.
    @MainActor func end(_ frame: SoundFrame) {
        requests += 1
        send(frame)
    }

    /// Ends the process.
    func stop() { child.terminate() }
}

/// Keeps the process that listens for some minutes after it was last used, since loading what it needs takes
/// a while and much memory.
@MainActor
final class SpeechKeeper {
    private let warm: Duration
    private let start: @MainActor (String) throws -> SpeechWorker
    private var kept: (worker: SpeechWorker, folder: String)?
    private var ending: Task<Void, Never>?

    /// `warm` is how long the process is kept while nobody speaks.
    init(warm: Duration = .seconds(180), start: @escaping @MainActor (String) throws -> SpeechWorker = SpeechKeeper.start) {
        (self.warm, self.start) = (warm, start)
    }

    /// Starts this program as the process that listens, with the engine's files in `folder`.
    static func start(_ folder: String) throws -> SpeechWorker {
        var environment = ProcessInfo.processInfo.environment
        environment[HarnessProduct.environmentVariable(SpeechProcess.variable)] = "1"
        environment[HarnessProduct.environmentVariable(SpeechEngines.folderVariable)] = folder
        let own = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")) ?? ""
        return try SpeechWorker(program: FileManager.default.isExecutableFile(atPath: own) ? own : "/proc/self/exe", environment: environment)
    }

    /// The process that listens with the files in `folder`, started if there is none.
    func worker(_ folder: String) throws -> SpeechWorker {
        ending?.cancel()
        if let kept, kept.folder == folder, !kept.worker.hasEnded { return kept.worker }
        end()
        let made = try start(folder)
        kept = (made, folder)
        return made
    }

    /// Whether there is a process now.
    var isWarm: Bool { kept.map { !$0.worker.hasEnded } ?? false }

    /// Counts the time until it is ended.
    func rest() {
        ending?.cancel()
        ending = Task { [weak self, warm] in
            try? await Task.sleep(for: warm)
            if !Task.isCancelled { self?.end() }
        }
    }

    /// Ends the process now.
    func end() {
        ending?.cancel()
        kept?.worker.stop()
        kept = nil
    }
}

/// Listens with the microphone and the process that turns sound into words.
@MainActor
final class SpeechListener: Listening {
    /// Passes sound on until the request has ended.
    private final class Feed: @unchecked Sendable {
        private let lock = NSLock()
        private var worker: SpeechWorker?
        init(_ worker: SpeechWorker) { self.worker = worker }
        func take(_ sound: Data) { lock.withLock { worker?.hear(sound) } }
        func close() { lock.withLock { worker = nil } }
    }

    /// Turns on a microphone and hands on its sound.
    typealias MakeMicrophone = (String, @escaping @Sendable (Data) -> Void) -> Microphone

    private let keeper: SpeechKeeper
    private let folder: String
    private let makeMicrophone: MakeMicrophone
    private let (lastWords, loading): (Duration, Duration)
    private var microphone: Microphone?
    private var worker: SpeechWorker?
    private var feed: Feed?
    private var request = 0
    private var failed: (any Error) -> Void = { _ in }
    private var waiting: CheckedContinuation<String, any Error>?
    private var (hasEnded, isCancelled) = (false, false)

    /// How long the microphone stays on after the keys are let go, for the sound that is on its way.
    private static let lastPiece: Duration = .milliseconds(60)

    /// `lastWords` is how long the last words may take once the engine is loaded, and `loading` how long that
    /// may take.
    init(
        _ keeper: SpeechKeeper, folder: String, lastWords: Duration = .seconds(5), loading: Duration = .seconds(15),
        microphone: @escaping MakeMicrophone = { Microphone($0, hear: $1) }
    ) {
        (self.keeper, self.folder, self.lastWords, self.loading, makeMicrophone) = (keeper, folder, lastWords, loading, microphone)
    }

    var state: Microphone.State { microphone?.now ?? Microphone.State() }

    func start(from microphone: String, heard: @escaping @MainActor (String) -> Void, failed: @escaping @MainActor (any Error) -> Void) {
        do {
            let worker = try keeper.worker(folder)
            let feed = Feed(worker)
            (self.worker, self.feed, self.failed, request) = (worker, feed, failed, worker.requests + 1)
            worker.said = { [weak self] in self?.take($0, heard) }
            worker.ended = { [weak self] in self?.broke($0) }
            self.microphone = makeMicrophone(microphone) { feed.take($0) }
        } catch {
            failed(SpeechProblem.ended(error.localizedDescription))
        }
    }

    /// Tells it names that may come up in what is said. They can come later than the start, and then help only
    /// while the first word is still being said.
    func expect(_ names: [String]) {
        if !hasEnded { worker?.expect(names) }
    }

    private func take(_ line: SpeechLine, _ heard: (String) -> Void) {
        guard line.request == request, let words = line.words else { return }
        if line.isFinal == true { answer(.success(words)) } else if waiting == nil, !hasEnded { heard(words) }
    }

    private func answer(_ result: Result<String, any Error>) {
        waiting?.resume(with: result)
        waiting = nil
    }

    /// Takes in that the process has ended.
    private func broke(_ problem: SpeechProblem) {
        guard !hasEnded else { return answer(.failure(problem)) }
        close()
        failed(problem)
    }

    private func close() {
        hasEnded = true
        microphone?.stop()
        feed?.close()
    }

    func finish() async throws -> String {
        guard !hasEnded, let worker else { throw SpeechProblem.ended(nil) }
        hasEnded = true
        try? await Task.sleep(for: Self.lastPiece)
        await microphone?.stopAndWait()
        feed?.close()
        defer { keeper.rest() }
        guard state.pieces > 0, !state.isGettingReady, !isCancelled else {
            worker.end(.drop)
            if isCancelled { throw CancellationError() }
            if state.isGettingReady, !state.neverCameOn { return "" }
            throw state.failure.map { SpeechProblem.noRecorder($0) } ?? .noSound(from: state.device)
        }
        if worker.hasEnded { throw SpeechProblem.ended(nil) }
        let limit = Task { [weak self, lastWords, loading] in
            while !worker.isReady, ContinuousClock.now < worker.started + loading, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
            try? await Task.sleep(for: lastWords)
            if !Task.isCancelled { self?.answer(.failure(SpeechProblem.tooSlow)) }
        }
        defer { limit.cancel() }
        do {
            let words = try await withCheckedThrowingContinuation { continuation in
                waiting = continuation
                worker.end(.end)
            }
            if words.isEmpty, state.peak == 0 { throw SpeechProblem.noSound(from: state.device) }
            return words
        } catch SpeechProblem.tooSlow {
            keeper.end()
            throw SpeechProblem.tooSlow
        }
    }

    func cancel() {
        isCancelled = true
        guard !hasEnded else { return answer(.failure(CancellationError())) }
        close()
        worker?.end(.drop)
        keeper.rest()
    }
}
