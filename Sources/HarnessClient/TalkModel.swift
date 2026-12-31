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
    /// What was said.
    public var words: String
    /// What is said while it is being worked out.
    public var meanwhile = SaidMeanwhile()
    /// What was already done of it, a line for each.
    public var done: [String] = []
    /// All that was said and done before, and the number this request has in it.
    public var history: TalkHistory
    public var number: Int
    /// The app it starts in; nil when none is in front that Otto can work in, as when that is its own window.
    public var app: String?
    /// What the user calls that app, when it is known.
    public var appName: String?
    public var inBackground = false
    /// Whether it was said while always listening, and ends where the user paused.
    public var isPieceByPiece = false
}

/// A request that has ended.
public struct EndedRequest: Equatable, Sendable {
    /// What the user said.
    public var words: String
    /// The lines that were run for it.
    public var steps: [String]
    /// What came of it, in the words the user was told.
    public var outcome: String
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

/// What the talk bar shows and does: it takes a request, typed or spoken, does it when Otto knows all of it, has it
/// worked out by what does the thinking otherwise, and says what came of it. While it always listens, everything goes
/// to what does the thinking. Each sentence goes on as soon as it has ended, while the user goes on speaking, and nothing
/// waits for them: what they say while something is being worked out is told with the next answer.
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
    /// The last answer in the bar while it is still to be read, also when something else is being done already.
    public private(set) var told: String?
    /// The last longer answer, which stays until the user closes it or another comes.
    public private(set) var card: LongAnswer?
    /// Told each request that has ended, with what was heard, done and answered.
    @ObservationIgnored public var ended: (@MainActor (EndedRequest) -> Void)?
    /// Is told when the user has finished speaking while something is being done.
    @ObservationIgnored public var finishedSpeaking: (@MainActor () -> Void)?
    /// Whether the bar can show a card; without one, all of a longer answer goes into its text.
    @ObservationIgnored public var hasCards = false
    /// The app in front and what it is called, asked for each request that is spoken; nothing for one that is to stay
    /// with the app the bar was opened for.
    @ObservationIgnored public var front: (@MainActor () -> (app: String?, name: String?))?

    /// All that was said and done.
    @ObservationIgnored let history = TalkHistory()
    /// Whether the thinker left it at waiting for what the user says next.
    @ObservationIgnored private var awaitsMore = false
    /// What was said that is to be done after what is being done.
    @ObservationIgnored private var queue: [String] = []
    /// The words since the last pause, or since the keys went down, that were handed on.
    @ObservationIgnored private var handedOn: [String] = []
    /// What is being said, whose end hasn't come.
    @ObservationIgnored private var following = ""
    /// Whether the words up to the next pause have been used up: as an answer to a question, or by a request that
    /// ended before it, whose words still come in full.
    @ObservationIgnored private var isUsedUp = false
    @ObservationIgnored private var reading: Task<Void, Never>?

    @ObservationIgnored private var app: String?
    @ObservationIgnored private let run: Runner
    @ObservationIgnored private var last: SpokenRequest?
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
        /// What was said while it was being worked out.
        var added: [String] = []
        /// The number it has in the history, once all of it has been said.
        var number: Int?
        /// The app the next part is for, which one that was opened becomes, and what it is called.
        var app: String?
        var appName: String?
        /// The app the user was in.
        let user: String?
        var inBackground = false
        var cameForward = false
        /// A request waiting to hear which of the apps it means.
        var open: (request: SpokenRequest, part: SpokenPart, apps: [KnownApp])?
        /// Set once it is being worked out, for what is said meanwhile.
        var meanwhile: SaidMeanwhile?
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
        default: isBusy
        }
    }

    private var isBusy: Bool { talk.map { $0.meanwhile != nil || $0.isBusy } ?? false }

    /// Gets ready for a request for the app with this process, the one in front.
    public func open(app: String?, named name: String?) {
        guard !isWorking else { return }
        (self.app, appName) = (app, name)
        talk = nil
        forget()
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
        if talk?.open == nil {
            follow()
            begin()
        }
        take(asked, isFinished: true)
    }

    /// Starts listening to a request, to the answer to a question, or to what comes on top of a request that is still
    /// being done.
    public func listen() {
        isHearing = true
        (sound, tooEarly) = (.expected, nil)
        forget()
        guard talk?.open == nil else { return }
        if !isBusy {
            follow()
            begin()
        }
        phase = .listening("")
    }

    /// Listens to one request after another until `stopAlwaysListening`. Each ends where the user pauses, which
    /// `submit(heard:)` tells.
    public func listenAlways() {
        guard !isAlwaysListening, !isWorking else { return }
        listen()
        guard isHearing else { return }
        isAlwaysListening = true
        queue = []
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
        queue = []
        forget()
        let isDoing = isBusy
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

    /// Takes the words heard so far, and hands on each sentence that has ended. Once what they asked for has ended, more
    /// of them are nothing new.
    public func hear(_ heard: String) {
        guard isHearing, !heard.isEmpty else { return }
        soundCame()
        guard !isUsedUp else { return }
        let words = heard.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count > handedOn.count else { return }
        var rest = words.dropFirst(handedOn.count)
        let count = talk?.open == nil ? SpokenPart.sentences(in: rest) : 0
        if count > 0 {
            handedOn += rest.prefix(count)
            following = ""
            handOn(rest.prefix(count).joined(separator: " "))
            rest = rest.dropFirst(count)
        }
        following = rest.joined(separator: " ")
        if isTaken { return show(following) }
        beginNext()
        take(following, isFinished: false)
    }

    /// Takes all that was heard, now that the user has paused or finished; says so when it was nothing, and when it
    /// was nothing because the microphone wasn't on yet. A question that was to be answered then stays open.
    public func submit(heard: String) {
        guard isHearing else { return }
        let all = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let (sound, wasUsedUp, before) = (sound, isUsedUp, handedOn)
        forget()
        if !isAlwaysListening { stopHearing() }
        defer { if isBusy { finishedSpeaking?() } }
        guard !wasUsedUp else { return settle() }
        let rest = rest(of: all, after: before)
        guard rest.isEmpty else { return handOn(rest) }
        guard let talk, !isTaken else { return settle() }
        if talk.open != nil {
            if case .awaited(let source) = sound { tooEarly = source }
            return settle()
        }
        if !talk.words.isEmpty, talk.handled > 0 || all.isEmpty && !isAlwaysListening { return take(talk.whole, isFinished: true) }
        guard !isAlwaysListening, before.isEmpty else {
            self.talk = nil
            return settle()
        }
        if case .awaited(let source) = sound {
            tooEarly = source
            return end(.failed(source.tooEarly))
        }
        end(.failed("Nothing was heard."))
    }

    /// What is left of all that was said after the words that were handed on, which may be written otherwise by now; all of
    /// it, for the thinker to compare, when they aren't in it any more.
    private func rest(of all: String, after before: [String]) -> String {
        let words = all.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !before.isEmpty else { return all }
        func letters(_ words: some Sequence<String>) -> String { words.joined().lowercased().filter { $0.isLetter || $0.isNumber } }
        let known = letters(before)
        if let end = words.indices.first(where: { letters(words[...$0]) == known }) { return words[(end + 1)...].joined(separator: " ") }
        guard thinking != nil, !words.isEmpty else { return words.dropFirst(before.count).joined(separator: " ") }
        return "(all of it, heard better now) \(all)"
    }

    /// Ends listening without a request, and says why when there is a reason.
    public func stopListening(because reason: String? = nil) {
        guard !isAlwaysListening else { return stopAlwaysListening(because: reason) }
        guard isHearing else { return }
        stopHearing()
        forget()
        if isTaken {
            finishedSpeaking?()
            return settle()
        }
        guard let talk else { return }
        if isBusy { stop() }
        if let reason { return end(.failed(reason)) }
        if let open = talk.open { phase = .choosing(open.apps) } else { end(.waiting) }
    }

    private func stopHearing() {
        sound = .expected
        isHearing = isAlwaysListening
    }

    /// Drops what was heard since the last pause.
    private func forget() { (handedOn, following, isUsedUp) = ([], "", false) }

    /// Shows what is being done, or that it listens, once nothing is being said.
    private func settle() {
        if let talk, isBusy {
            phase = talk.meanwhile == nil ? .working(steps) : .thinking(thinking?.name ?? "")
        } else if let open = talk?.open {
            phase = .choosing(open.apps)
        } else if case .listening = phase {
            phase = isAlwaysListening ? .listening("") : .waiting
        }
    }

    /// Shows what is being said while something is being done.
    private func show(_ words: String) { words.isEmpty ? settle() : (phase = .listening(words)) }

    /// Whether an earlier request, all of which has been said, is still being done.
    private var isTaken: Bool { talk.map { $0.isFinished && $0.open == nil } ?? false }

    /// Hands on what was said: to what works out a request, which is told with its next answer, or as a request of its
    /// own, after what is being done.
    private func handOn(_ said: String) {
        if let meanwhile = talk?.meanwhile, meanwhile.add(said) {
            talk?.added.append(said)
            return settle()
        }
        guard !isTaken else {
            queue.append(said)
            return settle()
        }
        beginNext()
        take(said, isFinished: true)
    }

    /// Turns to the app that is in front by now.
    private func follow() {
        if let now = front?(), now.app != nil { (app, appName) = now }
    }

    /// Gets ready for what is said next, for the app that is in front by then.
    private func beginNext() {
        guard talk == nil else { return }
        follow()
        begin()
    }

    /// Goes on with what was said meanwhile, once a request has ended.
    private func goOn() {
        guard talk == nil else { return }
        if !queue.isEmpty {
            let next = queue.removeFirst()
            beginNext()
            take(next, isFinished: true)
        } else if isHearing, !following.isEmpty, !isUsedUp {
            beginNext()
            take(following, isFinished: false)
        }
    }

    /// Goes on with the request that was waiting, with the app the user picked.
    public func choose(_ app: KnownApp) {
        guard let open = talk?.open else { return }
        tooEarly = nil
        talk?.open = nil
        start(open.request, in: app, part: open.part)
    }

    /// Stops what is being done, after the line it is at, and drops what was said on top of it.
    public func stop() {
        guard let talk, isBusy else { return }
        isUsedUp = isHearing && !(following.isEmpty && handedOn.isEmpty)
        (queue, following) = ([], "")
        talk.cancellation.cancel()
        _ = talk.meanwhile?.close()
        if talk.meanwhile != nil { thinking?.cancel() }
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
        talk = Talk(app: app, appName: appName, user: app)
        steps = []
    }

    /// Tells of a request that ended, and keeps how one did that Otto was at by itself or that was stopped.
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
        if case .failed = phase, talk.number != nil, talk.meanwhile == nil || talk.cancellation.isCancelled {
            history.ended(talk.cancellation.isCancelled ? "the user stopped it" : outcome)
        }
        ended?(EndedRequest(words: ([talk.whole] + talk.added).joined(separator: " … "), steps: steps, outcome: outcome))
    }

    private func end(_ phase: Phase) {
        if isHearing, let talk, !talk.isFinished, !talk.words.isEmpty { isUsedUp = true }
        if let talk { remember(talk, endedIn: phase) }
        talk = nil
        self.phase = phase
        read(phase)
        goOn()
    }

    /// Keeps a short answer in sight for as long as it takes to read, whatever comes next.
    private func read(_ phase: Phase) {
        guard case .answered(let said) = phase, !said.isEmpty, card?.headline != said else { return }
        reading?.cancel()
        told = said
        reading = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6) + .milliseconds(60 * said.count))
            if !Task.isCancelled { self?.told = nil }
        }
    }

    /// Takes the words said so far and goes on. An answer to a question comes on its own.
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
        if isFinished, talk.number == nil { self.talk?.number = history.said(talk.whole, in: talk.appName) }
        if talk.isBusy {
            phase = isFinished ? .working(steps) : .listening(talk.whole)
            return
        }
        advance()
    }

    /// Whether what was acted on while the user spoke is heard otherwise by now.
    private var wasMisheard: Bool {
        guard let talk else { return false }
        return Self.plain(Array(talk.words.prefix(talk.handled))) != Self.plain(talk.handledWords)
    }

    private static func plain(_ words: [String]) -> [String] { words.map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) } }

    /// Takes what is said in reply to which app is meant. An app that is picked while the user still speaks
    /// ends the listening, or the words that picked it would be taken for more of the request.
    private func answer(_ said: String, isFinished: Bool) {
        guard let open = talk?.open else { return }
        if let app = KnownApp.picked(by: said, from: open.apps, mayGoOn: !isFinished) {
            isUsedUp = isHearing && !isFinished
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

    /// Does what comes next. Only a scroll is begun before the user has finished, since anything else may turn out to be
    /// meant otherwise.
    private func advance() {
        guard let talk, !talk.isBusy, talk.meanwhile == nil else { return }
        if let open = talk.open {
            let rest = talk.rest.joined(separator: " ")
            if let app = KnownApp.picked(by: rest, from: open.apps, mayGoOn: !talk.isFinished) {
                handle(talk.rest.count)
                return choose(app)
            }
            phase = .choosing(open.apps)
            return
        }
        let part = SpokenPart.first(of: talk.rest, isFinished: talk.isFinished, after: last)
        guard talk.isFinished else {
            guard thinking == nil || !isAlwaysListening, case .known(let request)? = part?.meaning, request.scrolls, let part else { return phase = .listening(talk.whole) }
            return begin(request, part: part)
        }
        if thinking != nil, isAlwaysListening || awaitsMore || wasMisheard || SpokenPart.known(in: talk.rest, after: last) == nil { return think() }
        guard let part else { return conclude() }
        switch part.meaning {
        case .background:
            handle(part.count)
            goBehind()
        case .known(let request):
            guard !request.lines.isEmpty else {
                handle(part.count)
                return advance()
            }
            begin(request, part: part)
        case .unknown:
            text = talk.whole
            end(.unknown(part.text))
        }
    }

    /// Marks words as acted on.
    private func handle(_ count: Int) {
        guard let talk else { return }
        self.talk?.handledWords += talk.rest.prefix(count)
        self.talk?.handled += count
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
            let found = KnownApp.matching(words.prefix(count).joined(separator: " "), in: among, allowsSlips: count == words.count)
            guard !found.isEmpty else { continue }
            var part = part
            if count < words.count { (part.count, part.isClosed) = (part.count - (words.count - count), true) }
            if found.count == 1 { return start(request, in: found[0], part: part) }
            handle(part.count)
            talk?.open = (request, SpokenPart(meaning: part.meaning, text: part.text, count: 0, isClosed: true), Array(found.prefix(5)))
            text = ""
            return advance()
        }
        missed(because: request.quitsApp ? "\(named) isn't running." : "There is no app called \(named) on this computer.")
    }

    /// Runs a request, in the app it is about when it names one.
    private func start(_ request: SpokenRequest, in known: KnownApp? = nil, part: SpokenPart) {
        guard let talk else { return }
        var request = request
        if let known { request.app = known.id }
        if talk.inBackground { request.inBackground = true }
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
            self.ran(request, shown: shown, in: known, part: part, outcome: outcome)
        }
    }

    private func ran(_ request: SpokenRequest, shown: [String], in known: KnownApp?, part: SpokenPart, outcome: TalkSession.Outcome) {
        let line = shown.joined(separator: ", ")
        if talk?.number == nil, let talk { self.talk?.number = history.said(talk.whole, in: talk.appName) }
        history.ottoDid(line, in: known?.name ?? talk?.appName, reply: (outcome.succeeded ? "" : "it failed: ") + outcome.reply)
        guard outcome.succeeded else {
            steps.removeLast(min(shown.count, steps.count))
            if outcome.wasDeclined { return end(.failed(outcome.reply)) }
            if outcome.foundNothing { return missed(because: outcome.reply) }
            handle(part.count)
            talk?.done.append("\(part.text): \(line) failed: \(outcome.reply)")
            return thinking == nil ? end(.failed(outcome.reply)) : think()
        }
        last = request
        handle(part.count)
        talk?.done.append("\(part.text): \(line) -> \(outcome.reply.prefix(300))")
        if request.inBackground { talk?.inBackground = true }
        if request.opensApp, let app = request.app {
            talk?.app = app
            talk?.appName = known?.name ?? app
            if !request.inBackground {
                talk?.cameForward = true
                (self.app, appName) = (app, known?.name)
            }
        }
        advance()
    }

    /// Goes on after a part that named nothing there is.
    private func missed(because reason: String) {
        guard thinking == nil else { return think() }
        text = talk?.whole ?? ""
        end(.failed(reason))
    }

    /// Ends a request whose parts have all been done.
    private func conclude() {
        guard let talk else { return }
        let took = (ContinuousClock.now - talk.started) / .seconds(1)
        text = ""
        end(steps.isEmpty ? .waiting : .done(steps, seconds: took))
    }

    /// Has it worked out, with what is said in the meantime.
    private func think() {
        guard let thinking, let talk else { return }
        awaitsMore = false
        let meanwhile = SaidMeanwhile()
        self.talk?.meanwhile = meanwhile
        phase = .thinking(thinking.name)
        let cancellation = talk.cancellation
        let step: @Sendable (String) -> Void = { [weak self] line in
            Task { @MainActor in
                guard let self, !cancellation.isCancelled, self.talk?.meanwhile === meanwhile else { return }
                self.steps.append(line)
            }
        }
        let asked = talk.whole
        let request = ThinkingTask(
            words: asked, meanwhile: meanwhile, done: talk.done, history: history, number: talk.number ?? .max, app: talk.app, appName: talk.appName, inBackground: talk.inBackground || SpokenRequest.background(asked).inBackground,
            isPieceByPiece: isAlwaysListening
        )
        task = Task { [weak self] in
            let outcome = await thinking.run(request, step) { cancellation.isCancelled }
            let unheard = meanwhile.close()
            guard let self, !cancellation.isCancelled else { return }
            self.queue = unheard + self.queue
            let added = self.talk?.added.dropLast(unheard.count) ?? []
            self.talk?.added = Array(added)
            self.conclude(outcome, of: asked)
        }
    }

    /// Ends a request that was worked out.
    private func conclude(_ outcome: TalkSession.Outcome, of asked: String) {
        last = nil
        text = outcome.succeeded ? "" : asked
        if let app = outcome.app { (self.app, appName) = (app, outcome.appName) }
        if outcome.wasIgnored { return end(isAlwaysListening ? .listening("") : .waiting) }
        if outcome.awaitsMore {
            awaitsMore = !isAlwaysListening
            return end(.answered(outcome.reply.isEmpty ? "Go on." : outcome.reply))
        }
        if outcome.succeeded, !outcome.points.isEmpty {
            let answer = LongAnswer(headline: outcome.reply, points: outcome.points)
            guard hasCards else { return end(.answered(answer.text)) }
            card = answer
        }
        end(outcome.succeeded ? .answered(outcome.reply) : .failed(outcome.reply))
    }
}
