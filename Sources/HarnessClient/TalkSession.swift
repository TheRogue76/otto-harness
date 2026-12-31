import Foundation
import HarnessProtocol

/// Runs the requests a person makes, one after another, on one connection to the helper that is
/// kept between them. Its calls block, so they are made off the main thread.
public final class TalkSession: @unchecked Sendable {
    /// What came of a request.
    public struct Outcome: Sendable, Equatable {
        public var succeeded: Bool
        /// What the last line that ran answered, or why the one that failed did, without its mark.
        public var reply: String
        /// What a longer answer says beside that, one point each.
        public var points: [String] = []
        /// Whether nothing was done because nothing in the window has the name that was given.
        public var foundNothing = false
        /// Whether it ended with waiting for what the user says next.
        public var awaitsMore = false
        /// Whether what was said wasn't meant for an app.
        public var wasIgnored = false
        /// What the user said last that it didn't come to.
        var unheard: [String] = []
        /// Whether there is nothing to tell the user.
        var isSilent: Bool { succeeded && reply.isEmpty && points.isEmpty && !awaitsMore }
        /// The app it ended in, which is then in front, and what that is called.
        public var app: String?
        public var appName: String?
        /// Whether nothing else is to be tried: the user was asked first and didn't agree, what was to scroll is at its
        /// end, or the app has no window to do it in.
        public var wasDeclined = false

        public init(succeeded: Bool, reply: String, foundNothing: Bool = false) {
            self.succeeded = succeeded
            self.reply = reply
            self.foundNothing = foundNothing
        }

        /// What a scroll that moved nothing comes to, though it was sent; nil for anything else.
        init?(unmoved result: (any Encodable)?) {
            guard let notice = (result as? ActionResult)?.notices.first(where: { [ScrollNotice.atEnd, ScrollNotice.nothingMoved].contains($0.kind) }) else { return nil }
            self.init(succeeded: false, reply: notice.message)
            wasDeclined = notice.kind == ScrollNotice.atEnd
        }

        /// What a step comes to in an app that has no window; nil when `error` is another one.
        init?(windowless error: RPCError?) {
            guard let error, error.message.contains(" no windows") else { return nil }
            self.init(succeeded: false, reply: error.message)
            wasDeclined = true
        }

        /// What a step the user didn't agree to comes to; nil when `error` is another one.
        init?(declined error: RPCError?) {
            guard let error, error.code == RPCErrorCode.declined else { return nil }
            self.init(succeeded: false, reply: error.message.contains("said no") ? "You said no, so it stopped there." : "You didn't answer, so it stopped there.")
            wasDeclined = true
        }
    }

    private let lock = NSLock()
    private let tools: MCPTools
    private let apps: @Sendable () -> [KnownApp]
    /// A connection of its own for asking which app is in front.
    private let connect: () throws -> HarnessConnection
    private var asking: HarnessConnection?
    private let thinking = NSLock()
    private var thinker: (any Thinker)?

    /// A session with the helper that listens at `socketPath`, which finds apps by name among `apps`.
    public convenience init(socketPath: String, variant: HarnessVariant, apps: @escaping @Sendable () -> [KnownApp] = { [] }) {
        self.init(connect: { try HarnessConnection.connect(socketPath: socketPath, variant: variant) }, apps: apps)
    }

    /// A session over the connections `connect` makes, which finds apps by name among `apps`.
    public init(connect: @escaping @Sendable () throws -> HarnessConnection, apps: @escaping @Sendable () -> [KnownApp]) {
        self.apps = apps
        self.connect = connect
        var options = LineSession.Options()
        options.pictureSize = Self.pictureSize
        tools = MCPTools(pictures: true, kind: "talk", options: options, open: connect, note: { _ in })
    }

    /// The longest edge of a picture a thinker is shown, in pixels: enough to read a page's text by.
    private static let pictureSize = 1_200

    /// The one app a thinker means by `name`: the only match, or of several the one called just that;
    /// says which there are when that isn't clear.
    static func find(_ name: String, in apps: [KnownApp]) throws -> String {
        let found = KnownApp.matching(name, in: apps)
        if found.count > 1, let exact = found.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return exact.id }
        guard found.count > 1 else { return found.first?.id ?? name }
        throw LineProblem("several apps match \(name): \(found.prefix(5).map(\.name).joined(separator: ", ")). Write the whole name of the one that is meant, or say which there are.")
    }

    /// Runs lines in an app and gives what they answered.
    private func answers(_ lines: [String], in app: String, isCancelled: @escaping () -> Bool = { false }) -> [AnswerPiece] {
        let given: [String: JSONValue] = ["app": .string(app), "lines": .array(lines.map(JSONValue.string))]
        return tools.answered("do", MCPArguments(.object(given)), isCancelled: isCancelled).pieces
    }

    /// The process of the app in front; nil when that can't be told.
    private func front() -> Int32? {
        if asking == nil { asking = try? connect() }
        do {
            return try asking?.call(AppsMethod.self, .init()).apps.first(where: \.active)?.pid
        } catch {
            asking = nil
            return nil
        }
    }

    /// Whether a line may bring its app to the front, having no other way: a menu command, and the
    /// lines of the user's own mouse and keyboard.
    static func mayComeForward(_ line: String) -> Bool {
        let words = line.split(separator: " ").map { $0.lowercased() }
        return ["menu", "paste", "hover", "long-press", "swipe", "drag", "click"].contains(words.first) || words.dropFirst().first == "real"
    }

    /// Runs lines for a request done in the background: one that can only be done in front is, and the
    /// app `user` was in is put back in front after it, unless the user has gone elsewhere.
    private func answersBehind(_ lines: [String], in app: String, user: Int32?, isCancelled: @escaping () -> Bool) -> [AnswerPiece] {
        let pieces = answers(lines, in: app, isCancelled: isCancelled)
        guard let user, lines.contains(where: Self.mayComeForward), let now = front(), now != user, isProcess(now, of: app) else { return pieces }
        bringForward(String(user))
        return pieces
    }

    /// Whether the process `pid` is of the app a request names.
    private func isProcess(_ pid: Int32, of app: String) -> Bool {
        if let named = Int32(app) { return named == pid }
        guard let running = try? asking?.call(AppsMethod.self, .init()).apps.first(where: { $0.pid == pid }) else { return false }
        return running.name.caseInsensitiveCompare(app) == .orderedSame || running.bundleIdentifier?.caseInsensitiveCompare(app) == .orderedSame
    }

    /// Brings an app to the front, so that the user sees what they asked for; one that can't be
    /// brought there stays where it is.
    private func bringForward(_ app: String) {
        _ = answers(["window activate"], in: app)
    }

    /// What works out the requests Otto doesn't know from now on; nil for nothing.
    public func use(_ thinker: (any Thinker)?) {
        let last = thinking.withLock {
            defer { self.thinker = thinker }
            return self.thinker
        }
        last?.cancel()
    }

    /// Has the thinker started before the next request.
    public func prepare() { thinking.withLock { thinker }?.prepare() }

    /// Ends the answer the thinker is giving.
    public func cancelThinking() { thinking.withLock { thinker }?.cancel() }

    /// Has the thinker work out a request, in front of the user unless it is to be done in the
    /// background, telling `step` each line as it starts; what came
    /// of it says what the user is told.
    public func think(_ task: ThinkingTask, step: @escaping @Sendable (String) -> Void, isCancelled: @escaping @Sendable () -> Bool) -> Outcome {
        let (app, inBackground) = (task.app, task.inBackground)
        lock.lock()
        defer { lock.unlock() }
        guard let thinker = thinking.withLock({ self.thinker }) else { return Outcome(succeeded: false, reply: "Nothing is set up to work that out.") }
        let user = inBackground ? front() : nil
        let loop = ThinkingLoop(
            openApps: apps().filter(\.isRunning).map(\.name), history: task.history, isPieceByPiece: task.isPieceByPiece, called: { id in self.apps().first { $0.id == id }?.name }, startingName: task.appName, find: { try Self.find($0, in: self.apps()) }, run: { inBackground ? self.answersBehind($0, in: $1, user: user, isCancelled: isCancelled) : self.answers($0, in: $1, isCancelled: isCancelled) },
            bringForward: inBackground ? nil : { self.bringForward($0) }, isCancelled: isCancelled, step: step
        )
        defer { DispatchQueue.global(qos: .utility).async { thinker.prepare() } }
        do {
            return try loop.work(task.words, meanwhile: task.meanwhile, done: task.done, number: task.number, app: app, with: thinker)
        } catch {
            guard !isCancelled() else { return Outcome(succeeded: false, reply: "Stopped.") }
            task.history.ended(error.localizedDescription)
            return Outcome(succeeded: false, reply: error.localizedDescription)
        }
    }

    /// Whether the first line's reply is that nothing has the name it gives.
    static func foundNothing(_ pieces: [AnswerPiece]) -> Bool {
        let first = pieces.first { $0.status != .later }
        return first?.status == .failed && first?.error?.code == RPCErrorCode.notFound
    }

    /// Runs a request's lines in `app`, bringing one it opens to the front unless it is to be done in
    /// the background, no more of them once `isCancelled` says so.
    public func run(_ request: SpokenRequest, app: String, isCancelled: @escaping @Sendable () -> Bool) -> Outcome {
        lock.lock()
        defer { lock.unlock() }
        let target = request.app ?? app
        var pieces = request.inBackground
            ? answersBehind(request.lines, in: target, user: front(), isCancelled: isCancelled) : answers(request.lines, in: target, isCancelled: isCancelled)
        if let line = request.lines.first, Self.foundNothing(pieces),
           let meant = NearLabel.corrected(line, by: answers(["look"], in: target).first?.text ?? "") {
            pieces = answers([meant] + request.lines.dropFirst(), in: target, isCancelled: isCancelled)
        }
        if request.opensApp, !request.inBackground, !pieces.contains(where: { $0.status == .failed }) { bringForward(target) }
        let told = pieces.first { $0.status == .failed } ?? pieces.last { $0.status == .ran }
        if let declined = Outcome(declined: told?.error) ?? Outcome(windowless: told?.error) { return declined }
        if let unmoved = Outcome(unmoved: told?.result) { return unmoved }
        return Outcome(
            succeeded: told.map { $0.status == .ran } ?? false, reply: told.map { String($0.text.dropFirst(2)) } ?? "",
            foundNothing: Self.foundNothing(pieces)
        )
    }
}
