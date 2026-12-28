import Foundation
import Observation
import Synchronization

/// Whether a request has been stopped, as the thread that runs it asks.
final class Cancellation: Sendable {
    private let cancelled = Mutex(false)
    var isCancelled: Bool { cancelled.withLock { $0 } }
    func cancel() { cancelled.withLock { $0 = true } }
}

/// What a request is worked out from, for what does the thinking.
public struct ThinkingTask: Sendable {
    /// The request, which may still be going on.
    public var words: LiveWords
    /// What was already done for its first words, a line for each.
    public var done: [String]
    /// The requests before it, the oldest first, for one that goes on from them.
    public var earlier: [EarlierRequest] = []
    /// The app it starts in.
    public var app: String
    /// What the user calls that app, when it is known.
    public var appName: String?
    public var inBackground: Bool
    /// Whether it was said while always listening, and ends where the user paused.
    public var isPieceByPiece = false
}

/// A request that has ended, as the thinker is told of it with the next ones.
public struct EarlierRequest: Equatable, Sendable {
    /// What the user said.
    public var words: String
    /// The lines that were run for it.
    public var steps: [String]
    /// What came of it, in the words the user was told.
    public var outcome: String
    /// Whether the thinker did it, or a part of it.
    var wasThought = false

    /// How many are told, and for how long after they ended.
    static let most = 3
    static let lasts: Duration = .seconds(600)

    /// It in a line for the thinker, not longer than is needed to know what it was.
    var told: String {
        let did = steps.isEmpty ? "" : "; done: \(steps.suffix(8).joined(separator: ", ").prefix(400))"
        return "“\(words.prefix(2_000))”\(did)" + (outcome.isEmpty ? "" : "; told the user: \(outcome.prefix(600))")
    }
}

/// An answer of more than one sentence: what sums it up, and its points.
public struct LongAnswer: Equatable, Sendable {
    public var headline: String
    public var points: [String]

    public init(headline: String, points: [String]) {
        (self.headline, self.points) = (headline, points)
    }

    /// The whole of it as plain text, for the clipboard and for a bar without cards.
    public var text: String { ([headline] + points.map { "- \($0)" }).filter { !$0.isEmpty }.map(Self.plain).joined(separator: "\n") }

    /// A line without the marks for bold text and code.
    private static func plain(_ line: String) -> String {
        line.replacing(/\*\*(?<bold>[^*]+)\*\*/) { String($0.output.bold) }.replacing(/`(?<code>[^`]+)`/) { String($0.output.code) }
    }
}

/// What the talk bar shows and does: it takes a request, typed or as it is being said, does each part
/// as soon as it is there, and says what came of it. A part Otto doesn't know goes, with all that
/// follows it, to what does the thinking.
@MainActor
@Observable
public final class TalkModel {
    /// What the bar is doing.
    public enum Phase: Equatable, Sendable {
        /// Waiting for a request.
        case waiting
        /// Listening, with the words heard so far.
        case listening(String)
        /// Asking which of several apps a request means.
        case choosing([KnownApp])
        /// Running what is shown.
        case working([String])
        /// A request being worked out by what is named.
        case thinking(String)
        /// A request that was worked out, and what the user is told.
        case answered(String)
        /// A request that was done, and how long it took, in seconds.
        case done([String], seconds: Double)
        /// A request that didn't work, and why.
        case failed(String)
        /// A request Otto doesn't know.
        case unknown(String)
    }

    /// Runs a request in an app, given by its process or its ID, until the closure says it is cancelled.
    public typealias Runner = @Sendable (SpokenRequest, String, @escaping @Sendable () -> Bool) async -> TalkSession.Outcome
    /// Works out a request, telling each line as it starts, until the second closure says it is
    /// cancelled.
    public typealias Thinking = @Sendable (ThinkingTask, @escaping @Sendable (String) -> Void, @escaping @Sendable () -> Bool) async -> TalkSession.Outcome

    /// What works out the requests Otto doesn't know, by its name; nil for nothing.
    @ObservationIgnored public var thinking: (name: String, run: Thinking, cancel: () -> Void)?
    /// The apps on this computer, for a request that names one; with none, names go on as they were said.
    @ObservationIgnored public var apps: @MainActor () async -> [KnownApp] = { [] }

    /// What the user is typing.
    public var text = ""
    public private(set) var phase = Phase.waiting
    /// The app requests are for, as the bar names it.
    public private(set) var appName: String?
    /// What has been done or is being done for the request, for the bar to show.
    public private(set) var steps: [String] = []
    /// Whether the microphone can hear yet, while the user is to speak: also while a question is open, whose
    /// phase stays as it is.
    public private(set) var sound = TalkSound.expected
    /// Set when the user had finished before the microphone gave any sound, which is no empty request: with
    /// what it was that wasn't ready. It goes with the next request.
    public private(set) var tooEarly: TalkSound.Source?

    /// Whether it goes on listening after a request, until the user stops it.
    public private(set) var isAlwaysListening = false
    /// The last longer answer, which stays until the user closes it or another comes.
    public private(set) var card: LongAnswer?
    /// Told each request that has ended, with what was heard, done and answered.
    @ObservationIgnored public var ended: (@MainActor (EarlierRequest) -> Void)?
    /// Whether the bar can show a card; without one, all of a longer answer goes into its text.
    @ObservationIgnored public var hasCards = false
    /// The app in front and what it is called, asked for each request while it is always listening.
    @ObservationIgnored public var front: (@MainActor () -> (app: String?, name: String?))?

    /// What was said while an earlier request was still being done, each up to its pause.
    @ObservationIgnored private var queue: [String] = []
    /// What is being said meanwhile, whose pause hasn't come.
    @ObservationIgnored private var following = ""
    /// Whether the words up to the next pause have been used up: as an answer to a question, or by a request that
    /// ended before it, whose words still come in full.
    @ObservationIgnored private var isUsedUp = false

    @ObservationIgnored private var app: String?
    @ObservationIgnored private let run: Runner
    @ObservationIgnored private var last: SpokenRequest?
    @ObservationIgnored private var earlier: [(request: EarlierRequest, at: ContinuousClock.Instant)] = []
    @ObservationIgnored private var talk: Talk?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Whether the words that come belong to what is being said now.
    @ObservationIgnored private var isHearing = false

    /// A request from its first word to its end.
    private struct Talk {
        var words: [String] = []
        var isFinished = false
        /// How many of the words have been acted on, and what they were then.
        var handled = 0
        var handledWords: [String] = []
        /// What was done for them, a line for each, as the thinker is told.
        var done: [String] = []
        /// The app the next part is for, which one that was opened becomes.
        var app: String?
        /// The app the user was in.
        let user: String?
        var inBackground = false
        var cameForward = false
        /// A request waiting to hear which of the apps it means.
        var open: (request: SpokenRequest, part: SpokenPart, apps: [KnownApp])?
        /// The words of a part that found nothing, not to be tried again until there are more.
        var tried: String?
        /// Set once the rest is being worked out, which then gets every word that follows.
        var live: LiveWords?
        var isBusy = false
        var started = ContinuousClock.now
        let cancellation = Cancellation()

        var whole: String { words.joined(separator: " ") }
        var rest: ArraySlice<String> { words.dropFirst(handled) }
    }

    public init(run: @escaping Runner) {
        self.run = run
    }

    /// Whether something is being done.
    public var isWorking: Bool {
        switch phase {
        case .working, .thinking: true
        default: false
        }
    }

    /// Gets ready for a request for the app with this process, the one in front.
    public func open(app: String?, named name: String?) {
        guard !isWorking else { return }
        (self.app, appName) = (app, name)
        talk = nil
        steps = []
        text = ""
        (sound, tooEarly) = (.expected, nil)
        phase = .waiting
    }

    /// Does what `text` asks.
    public func submit() {
        let asked = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !asked.isEmpty, !isWorking else { return }
        (sound, tooEarly) = (.expected, nil)
        if talk?.open == nil { begin() }
        take(asked, isFinished: true)
    }

    /// Starts listening to a request, or to the answer to a question; not while an earlier request is
    /// still being done.
    public func listen() {
        guard !isWorking else { return }
        isHearing = true
        (sound, tooEarly) = (.expected, nil)
        if talk?.open == nil {
            begin()
            phase = .listening("")
        }
    }

    /// Listens to one request after another until `stopAlwaysListening`. Each ends where the user pauses, which
    /// `submit(heard:)` tells; what is said while one is still being done is done after it.
    public func listenAlways() {
        guard !isAlwaysListening else { return }
        listen()
        guard isHearing else { return }
        isAlwaysListening = true
        (queue, following, isUsedUp) = ([], "", false)
    }

    /// Shows that it listens again, once what came of a request has been shown for a while.
    public func rest() {
        if isAlwaysListening, talk == nil { phase = .listening("") }
    }

    /// Takes the longer answer away.
    public func closeCard() { card = nil }

    /// Ends listening to one request after another, and what is being done with it; says why when there is a
    /// reason, such as a microphone that has gone.
    public func stopAlwaysListening(because reason: String? = nil) {
        guard isAlwaysListening else { return }
        isAlwaysListening = false
        (queue, following, isUsedUp) = ([], "", false)
        let isDoing = talk.map { $0.isBusy || $0.live != nil } ?? false
        stopHearing()
        if isDoing { stop() } else { end(.waiting) }
        if let reason { phase = .failed(reason) }
    }

    /// Takes in that the microphone that listens gives no real sound yet, only silence or nothing, since
    /// `source` has to be turned on first. What has already been heard proves otherwise.
    public func awaitSound(from source: TalkSound.Source) {
        guard isHearing, sound == .expected, talk?.open != nil || talk?.words.isEmpty == true else { return }
        sound = .awaited(from: source)
    }

    /// Takes in that the microphone gives real sound now.
    public func soundCame() {
        if case .awaited = sound { sound = .arrived }
    }

    /// Takes the words heard so far. Once what they asked for has ended, more of them are nothing new.
    public func hear(_ heard: String) {
        guard isHearing, !heard.isEmpty else { return }
        soundCame()
        guard isAlwaysListening else { return take(heard, isFinished: false) }
        guard !isUsedUp else { return }
        guard !isTaken else { return following = heard }
        beginNext()
        take(heard, isFinished: false)
    }

    /// Takes all that was heard, now that the user has finished; says so when it was nothing, and when it was
    /// nothing because the microphone wasn't on yet. A question that was to be answered then stays open.
    public func submit(heard: String) {
        let all = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        if isAlwaysListening { return takeUpToPause(all) }
        guard isHearing, let talk else { return }
        if all.isEmpty, case .awaited(let source) = sound {
            tooEarly = source
            stopHearing()
            if let open = talk.open { phase = .choosing(open.apps) } else { end(.failed(source.tooEarly)) }
            return
        }
        if all.isEmpty, talk.open == nil, talk.words.isEmpty { return end(.failed("Nothing was heard.")) }
        take(all.isEmpty ? talk.whole : all, isFinished: true)
        stopHearing()
    }

    /// Ends listening without a request, and says why when there is a reason.
    public func stopListening(because reason: String? = nil) {
        guard !isAlwaysListening else { return stopAlwaysListening(because: reason) }
        guard isHearing else { return }
        stopHearing()
        guard let talk else { return }
        if talk.isBusy || talk.live != nil { stop() }
        if let reason { return end(.failed(reason)) }
        if let open = talk.open { phase = .choosing(open.apps) } else { end(.waiting) }
    }

    private func stopHearing() {
        sound = .expected
        isHearing = isAlwaysListening
    }

    /// Whether an earlier request, all of which has been said, is still being done.
    private var isTaken: Bool { talk.map { $0.isFinished && $0.open == nil } ?? false }

    /// Gets ready for what is said next while it is always listening, for the app that is in front by then.
    private func beginNext() {
        guard talk == nil else { return }
        if let now = front?() { (app, appName) = now }
        begin()
    }

    /// Takes what was said up to a pause while it is always listening.
    private func takeUpToPause(_ all: String) {
        let isNew = !all.isEmpty && !isUsedUp
        (following, isUsedUp) = ("", false)
        guard isNew else { return }
        guard isTaken else {
            beginNext()
            return take(all, isFinished: true)
        }
        let bare = SpokenRequest.asTyped(all).lowercased().trimmingCharacters(in: .punctuationCharacters)
        guard ["stop", "stop it", "cancel", "never mind", "nevermind"].contains(bare) else { return queue.append(all) }
        stop()
    }

    /// Goes on with what was said meanwhile, once a request has ended.
    private func goOn() {
        guard isAlwaysListening, talk == nil else { return }
        if !queue.isEmpty {
            let next = queue.removeFirst()
            beginNext()
            take(next, isFinished: true)
        } else if !following.isEmpty {
            let next = following
            following = ""
            beginNext()
            take(next, isFinished: false)
        }
    }

    /// Goes on with the request that was waiting, with the app the user picked.
    public func choose(_ app: KnownApp) {
        guard let open = talk?.open else { return }
        tooEarly = nil
        talk?.open = nil
        start(open.request, in: app, part: open.part)
    }

    /// Stops what is being done, after the line it is at, and drops what was said to be done after it.
    public func stop() {
        guard let talk, talk.isBusy || talk.live != nil else { return }
        queue = []
        talk.cancellation.cancel()
        talk.live?.cancel()
        if talk.live != nil { thinking?.cancel() }
        end(.failed("Stopped."))
    }

    /// Waits until nothing is being done.
    func finish() async {
        while let running = task {
            await running.value
            if running == task { task = nil }
        }
    }

    private func begin() {
        talk = Talk(app: app, user: app)
        steps = []
    }

    /// Keeps a request that ended, for those that go on from it.
    private func remember(_ talk: Talk, endedIn phase: Phase) {
        guard !talk.words.isEmpty else { return }
        let outcome: String
        switch phase {
        case .answered(let said): outcome = card.map { $0.headline == said ? $0.text : said } ?? said
        case .failed(let why): outcome = why
        case .unknown: outcome = "not understood"
        case .done: outcome = ""
        default: return
        }
        let request = EarlierRequest(words: talk.whole, steps: steps, outcome: outcome, wasThought: talk.live != nil)
        ended?(request)
        earlier.append((request, .now))
        earlier = earlier.suffix(EarlierRequest.most)
    }

    private func end(_ phase: Phase) {
        if isAlwaysListening, let talk, !talk.isFinished { isUsedUp = true }
        if let talk { remember(talk, endedIn: phase) }
        talk = nil
        stopHearing()
        self.phase = phase
        goOn()
    }

    /// Takes the words said so far and goes on. An answer to a question comes on its own; words that
    /// were acted on and are heard otherwise now go to the thinker with the rest.
    private func take(_ said: String, isFinished: Bool) {
        guard var talk else { return }
        let words = said.split(whereSeparator: \.isWhitespace).map(String.init)
        if talk.open != nil, talk.isFinished {
            answer(said, isFinished: isFinished)
            return
        }
        if isAlwaysListening, talk.words.isEmpty { talk.started = .now }
        talk.words = words
        talk.isFinished = isFinished
        self.talk = talk
        if let live = talk.live {
            live.update(talk.whole, isFinished: isFinished)
            phase = isFinished ? .thinking(thinking?.name ?? "") : .listening(talk.whole)
            return
        }
        if talk.isBusy {
            phase = isFinished ? .working(steps) : .listening(talk.whole)
            return
        }
        if talk.handled > 0, thinking != nil, Self.plain(Array(words.prefix(talk.handled))) != Self.plain(talk.handledWords) {
            return think()
        }
        advance()
    }

    private static func plain(_ words: [String]) -> [String] { words.map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) } }

    /// Takes what is said in reply to which app is meant. An app that is picked while the user still speaks
    /// ends the listening, or the words that picked it would be taken for more of the request.
    private func answer(_ said: String, isFinished: Bool) {
        guard let open = talk?.open else { return }
        if let app = KnownApp.picked(by: said, from: open.apps, mayGoOn: !isFinished) {
            stopHearing()
            isUsedUp = isAlwaysListening && !isFinished
            return choose(app)
        }
        guard isFinished else { return }
        let bare = SpokenRequest.asTyped(said).lowercased()
        if ["cancel", "never mind", "nevermind", "neither", "none", "none of them", "no"].contains(bare) {
            text = ""
            return end(.waiting)
        }
        guard SpokenRequest.understood(SpokenRequest.asTyped(said)) != nil else {
            text = ""
            phase = .choosing(open.apps)
            return
        }
        begin()
        take(said, isFinished: true)
    }

    /// Does the next part, when there is one that can be done.
    private func advance() {
        guard let talk, !talk.isBusy, talk.live == nil else { return }
        if let open = talk.open {
            let rest = talk.rest.joined(separator: " ")
            if let app = KnownApp.picked(by: rest, from: open.apps, mayGoOn: !talk.isFinished) {
                handle(talk.rest.count)
                return choose(app)
            }
            phase = .choosing(open.apps)
            return
        }
        guard let part = SpokenPart.first(of: talk.rest, isFinished: talk.isFinished, after: last) else {
            if talk.isFinished { conclude() } else { phase = .listening(talk.whole) }
            return
        }
        switch part.meaning {
        case .background:
            handle(part.count)
            goBehind()
        case .known(let request):
            guard part.isClosed || part.text != talk.tried else { return phase = .listening(talk.whole) }
            guard !request.lines.isEmpty else {
                guard part.isClosed else { return phase = .listening(talk.whole) }
                handle(part.count)
                return advance()
            }
            begin(request, part: part)
        case .unknown:
            guard part.isClosed else { return phase = .listening(talk.whole) }
            guard thinking != nil else {
                guard talk.isFinished else { return phase = .listening(talk.whole) }
                text = talk.whole
                return end(.unknown(part.text))
            }
            think()
        }
    }

    /// Marks words as acted on.
    private func handle(_ count: Int) {
        guard let talk else { return }
        self.talk?.handledWords += talk.rest.prefix(count)
        self.talk?.handled += count
        self.talk?.tried = nil
    }

    /// Keeps the rest in the background, and puts the user's app back when one has come in front of it.
    private func goBehind() {
        self.talk?.inBackground = true
        guard let talk, talk.cameForward, let user = talk.user else { return advance() }
        self.talk?.cameForward = false
        self.talk?.isBusy = true
        let (run, cancellation) = (run, talk.cancellation)
        task = Task { [weak self] in
            _ = await run(SpokenRequest("window activate"), user) { cancellation.isCancelled }
            guard let self, !cancellation.isCancelled else { return }
            self.talk?.isBusy = false
            self.advance()
        }
    }

    /// Starts a request Otto knows, once the app it names is found.
    private func begin(_ request: SpokenRequest, part: SpokenPart) {
        guard let named = request.app, request.lines.first?.contains("~") != true, named != "Finder" else { return start(request, part: part) }
        guard let cancellation = talk?.cancellation else { return }
        talk?.isBusy = true
        let apps = apps
        task = Task { [weak self] in
            let known = await apps()
            guard let self, !cancellation.isCancelled else { return }
            self.talk?.isBusy = false
            self.find(named, for: request, in: known, part: part)
        }
    }

    private func find(_ named: String, for request: SpokenRequest, in known: [KnownApp], part: SpokenPart) {
        guard !known.isEmpty else { return start(request, part: part) }
        let among = request.quitsApp ? known.filter(\.isRunning) : known
        let words = named.split(separator: " ")
        for count in stride(from: words.count, through: 1, by: -1) {
            let found = KnownApp.matching(words.prefix(count).joined(separator: " "), in: among, allowsSlips: part.isClosed && count == words.count)
            guard !found.isEmpty else { continue }
            var part = part
            if count < words.count { (part.count, part.isClosed) = (part.count - (words.count - count), true) }
            if found.count == 1 { return start(request, in: found[0], part: part) }
            handle(part.count)
            talk?.open = (request, SpokenPart(meaning: part.meaning, text: part.text, count: 0, isClosed: true), Array(found.prefix(5)))
            text = ""
            return advance()
        }
        missed(part, because: request.quitsApp ? "\(named) isn't running." : "There is no app called \(named) on this computer.")
    }

    /// Runs a request, in the app it is about when it names one.
    private func start(_ request: SpokenRequest, in known: KnownApp? = nil, part: SpokenPart) {
        guard let talk else { return }
        var request = request
        if let known { request.app = known.id }
        if talk.inBackground { request.inBackground = true }
        request.mayGoOn = !part.isClosed
        guard let target = request.app ?? talk.app else { return end(.failed("No app is in front to do it in.")) }
        let shown = request.shown(app: known?.name)
        steps += shown
        self.talk?.isBusy = true
        phase = talk.isFinished ? .working(shown) : .listening(talk.whole)
        if talk.isFinished { text = "" }
        let (run, cancellation) = (run, talk.cancellation)
        task = Task { [weak self] in
            let outcome = await run(request, target) { cancellation.isCancelled }
            guard let self, !cancellation.isCancelled else { return }
            self.talk?.isBusy = false
            self.ran(request, shown: shown, part: part, outcome: outcome)
        }
    }

    private func ran(_ request: SpokenRequest, shown: [String], part: SpokenPart, outcome: TalkSession.Outcome) {
        guard outcome.succeeded else {
            steps.removeLast(min(shown.count, steps.count))
            if outcome.mayMeanMore {
                talk?.tried = part.text
                return advance()
            }
            if outcome.wasDeclined { return end(.failed(outcome.reply)) }
            if outcome.foundNothing { return missed(part, because: outcome.reply) }
            handle(part.count)
            talk?.done.append("\(part.text): \(shown.joined(separator: ", ")) failed: \(outcome.reply)")
            return thinking == nil ? end(.failed(outcome.reply)) : think()
        }
        last = request
        handle(part.count)
        talk?.done.append("\(part.text): \(shown.joined(separator: ", ")) -> \(outcome.reply.prefix(300))")
        if request.inBackground { talk?.inBackground = true }
        if request.opensApp, let app = request.app {
            talk?.app = app
            if !request.inBackground { talk?.cameForward = true }
        }
        if let latest = talk?.words, let handled = talk?.handled, thinking != nil,
           Self.plain(Array(latest.prefix(handled))) != Self.plain(talk?.handledWords ?? []) { return think() }
        advance()
    }

    /// Goes on after a part that named nothing there is: waits for more of it while the user speaks,
    /// and otherwise has it worked out.
    private func missed(_ part: SpokenPart, because reason: String) {
        guard let talk else { return }
        if !part.isClosed, !talk.isFinished {
            self.talk?.tried = part.text
            return talk.rest.joined(separator: " ") == part.text ? (phase = .listening(talk.whole)) : advance()
        }
        guard thinking == nil else { return think() }
        text = talk.whole
        end(.failed(reason))
    }

    /// Ends a request whose parts have all been done.
    private func conclude() {
        guard let talk else { return }
        let took = (ContinuousClock.now - talk.started) / .seconds(1)
        text = ""
        end(steps.isEmpty ? .waiting : .done(steps, seconds: took))
    }

    /// Has the rest worked out, with every word that is still to come.
    private func think() {
        guard let thinking, let talk else { return }
        guard let app = talk.app else { return end(.failed("No app is in front to do it in.")) }
        let live = LiveWords(talk.whole, isFinished: talk.isFinished)
        self.talk?.live = live
        phase = talk.isFinished ? .thinking(thinking.name) : .listening(talk.whole)
        let cancellation = talk.cancellation
        let step: @Sendable (String) -> Void = { [weak self] line in
            Task { @MainActor in
                guard let self, !cancellation.isCancelled, self.talk?.live === live else { return }
                self.steps.append(line)
            }
        }
        let before = earlier.filter { ContinuousClock.now - $0.at < EarlierRequest.lasts }.map(\.request)
        let request = ThinkingTask(words: live, done: talk.done, earlier: before, app: app, appName: app == self.app ? appName : nil, inBackground: talk.inBackground, isPieceByPiece: isAlwaysListening)
        let asked = talk.whole
        task = Task { [weak self] in
            let outcome = await thinking.run(request, step) { cancellation.isCancelled }
            guard let self, !cancellation.isCancelled else { return }
            self.last = nil
            self.text = outcome.succeeded ? "" : asked
            if outcome.succeeded, !outcome.points.isEmpty {
                let answer = LongAnswer(headline: outcome.reply, points: outcome.points)
                guard self.hasCards else { return self.end(.answered(answer.text)) }
                self.card = answer
            }
            self.end(outcome.succeeded ? .answered(outcome.reply) : .failed(outcome.reply))
        }
    }
}
