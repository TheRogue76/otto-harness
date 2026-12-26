import Foundation
import HarnessProtocol

/// Where an `otto live` session takes the host's lines from.
public protocol LiveInput: AnyObject {
    /// The next line, waiting up to `timeout` for one (nil waits until a line comes or the input
    /// ends); nil when none came.
    func nextLine(timeout: TimeInterval?) -> String?
    /// Whether the input has ended and every line has been taken.
    var hasEnded: Bool { get }
    /// Every line already read and not yet taken.
    func takeReadLines() -> [String]
}

/// Lines handed over by another thread, such as the one reading standard input.
public final class LiveInputQueue: LiveInput, @unchecked Sendable {
    private let condition = NSCondition()
    private var lines: [String] = []
    private var ended = false

    public init(_ lines: [String] = [], ended: Bool = false) {
        self.lines = lines
        self.ended = ended
    }

    /// Adds a line read.
    public func append(_ line: String) {
        condition.lock()
        lines.append(line)
        condition.broadcast()
        condition.unlock()
    }

    /// Marks the input as ended: no line comes after those added.
    public func finish() {
        condition.lock()
        ended = true
        condition.broadcast()
        condition.unlock()
    }

    public func nextLine(timeout: TimeInterval?) -> String? {
        let deadline = timeout.map { Date().addingTimeInterval($0) }
        condition.lock()
        defer { condition.unlock() }
        while lines.isEmpty, !ended {
            if let deadline {
                guard condition.wait(until: deadline) else { break }
            } else {
                condition.wait()
            }
        }
        return lines.isEmpty ? nil : lines.removeFirst()
    }

    public var hasEnded: Bool {
        condition.lock()
        defer { condition.unlock() }
        return ended && lines.isEmpty
    }

    public func takeReadLines() -> [String] {
        condition.lock()
        defer { condition.unlock() }
        let taken = lines
        lines = []
        return taken
    }
}

/// Where an `otto live` session puts the pictures `see` takes.
public enum LivePictures {
    /// Each in a file of its own in this directory, its path in the reply line.
    case files(in: URL)
    /// In the reply line, as a data URL.
    case inline
    /// Handed to this closure with the reply line, which then leaves out where the picture is; the
    /// closure writes that line in place of the session.
    case handed((ScreenshotMethod.Result, String) -> Void)
}

/// An `otto live` session: runs the commands of lines on one connection, one at a time, and
/// writes a reply line for each and the lines that follow an action's reply.
public final class LiveSession {
    /// How long to wait for a running action's last line, for a bare `wait` and at the end.
    public static let patience: TimeInterval = 10

    /// How long to wait for an input line while an action's wait runs, so its lines keep flowing.
    static let pollInterval: TimeInterval = 0.01

    let connection: HarnessConnection
    let target: Target
    private let write: (String) -> Void
    private let pictureSize: Int
    private let pictures: LivePictures
    /// What to add to the failure line for a helper's error; nil adds nothing.
    private let adding: (RPCError) -> String?
    /// The window the last listing showed.
    public private(set) var listedWindow: WindowInfo?
    /// The letters the refs of the last reply that named one start with.
    private var refLetters: String?
    /// The command being run; nil between lines.
    private var command: LiveLines.Command?
    /// How the pictures given lie on their windows.
    let record: LivePictureRecord
    /// Whether the caller can be given pictures.
    let offersPictures: Bool
    /// The request id of the live action whose wait may still be running.
    private(set) var running: Int?
    /// Whether a change or a notice has been written for the running action.
    private var reported = false
    private var lastSucceeded = true
    /// Whether the line being handled has failed.
    private var lineFailed = false
    /// Why the connection was lost, once it has been.
    private var lostTo: (any Error)?
    var lost: Bool { lostTo != nil }
    /// The line being handled, trimmed.
    private var current = ""
    /// The last line that failed, trimmed, and how many times running it has failed.
    private var failing: (line: String, count: Int)?

    /// How many times running a line fails before its failure says so.
    static let repeatedFailures = 3

    /// The longest edge of a picture from `see` when none is given, in pixels.
    public static let defaultPictureSize = 768

    /// A session on `connection` for the window `target` names, passing each line it writes to
    /// `write`. A picture from `see` has a longest edge of at most `pictureSize` pixels and goes
    /// where `pictures` says; without `offersPictures` there is no `see`. `record` holds how
    /// pictures lie on their windows, for the points of later lines. A failure the helper gives has what `adding` returns for it after it.
    public init(
        connection: HarnessConnection, target: Target, pictureSize: Int = defaultPictureSize,
        pictures: LivePictures = .files(in: TemporaryScreenshots.directory), offersPictures: Bool = true,
        record: LivePictureRecord = LivePictureRecord(), adding: @escaping (RPCError) -> String? = { _ in nil },
        write: @escaping (String) -> Void
    ) {
        self.adding = adding
        self.connection = connection
        self.target = target
        self.pictureSize = pictureSize
        self.pictures = pictures
        self.offersPictures = offersPictures
        self.record = record
        self.write = write
    }

    /// How long `announce` waits for the helper, a little over the two minutes the prompt waits.
    public static let announceTimeout: TimeInterval = 130

    /// Tells the helper a live session starts on `connection`, so the user is asked to allow live
    /// mode now if they haven't; `liveAllowed` is what `hello` said, and when it is false `note`
    /// is given a line saying where the user answers. A helper that doesn't know `live.start` is
    /// let be; a refusal is thrown.
    public static func announce(
        on connection: HarnessConnection, name: String, liveAllowed: Bool?, note: (String) -> Void
    ) throws {
        if liveAllowed == false {
            note("Waiting for you to allow live mode for “\(name)” in the \(HarnessProduct.displayName) prompt (up to 2 minutes)…")
        }
        do {
            _ = try connection.call(LiveStartMethod.self, .init(), timeout: announceTimeout)
        } catch let error as RPCError where error.code == RPCErrorCode.methodNotFound {
            return
        }
    }

    /// Runs the lines of `input` until it ends and the last action's wait has ended, or the
    /// connection is lost; returns whether the last command run succeeded.
    public func run(_ input: any LiveInput) -> Bool {
        while !lost {
            if running != nil { pollLater() }
            if lost { break }
            if let line = input.nextLine(timeout: running == nil ? nil : Self.pollInterval) {
                step(line, behind: input.takeReadLines)
            } else if input.hasEnded {
                settle()
                break
            }
        }
        return lastSucceeded && !lost
    }

    /// What `perform` did with its lines.
    public struct Performed {
        /// Whether a line failed or the connection was lost.
        public var failed: Bool
        /// Why the connection was lost, with the index of the line being run then; nil when it
        /// wasn't.
        public var lost: (error: any Error, line: Int)?
    }

    /// Writes the lines that have come for the running action since the last call, then runs
    /// `lines` in order, a failed one writing `not run` for each line behind it, and returns
    /// without waiting for the last action's wait to end.
    public func perform(_ lines: [String]) -> Performed {
        if running != nil { pollLater() }
        if let lostTo { return Performed(failed: true, lost: (lostTo, 0)) }
        for (index, line) in lines.enumerated() {
            let succeeded = step(line, behind: { Array(lines[(index + 1)...]) })
            if let lostTo { return Performed(failed: true, lost: (lostTo, index)) }
            if !succeeded { return Performed(failed: true, lost: nil) }
        }
        return Performed(failed: false, lost: nil)
    }

    /// Whether the connection to the helper has been lost.
    public var isLost: Bool { lost }

    /// Writes the lines that have come for the running action, and finds out if the helper closed
    /// the connection while the session had nothing running.
    public func catchUp() {
        guard !lost else { return }
        do {
            repeat {
                guard let notification = try connection.nextNotification(timeout: 0.001) else { break }
                take(notification)
            } while running != nil
        } catch {
            lose(error)
        }
    }

    /// Writes the lines of the running action until its last, giving up after `patience`.
    public func finish() {
        if running != nil { settle() }
    }

    /// Handles one line; when it fails, writes `not run` for each line `behind` gives that isn't
    /// blank. Returns whether it didn't fail.
    @discardableResult
    private func step(_ line: String, behind: () -> [String]) -> Bool {
        lineFailed = false
        handle(line)
        guard lineFailed else { return true }
        for line in behind() where LiveLines.parse(line) != .blank {
            write(LiveLines.line(.failure, LiveLines.notRun))
        }
        return false
    }

    private func handle(_ line: String) {
        current = line.trimmingCharacters(in: .whitespacesAndNewlines)
        switch LiveLines.parse(line, pictures: offersPictures) {
        case .blank: return
        case .problem(let message): fail(message)
        case .command(let command):
            self.command = command
            execute(command)
            self.command = nil
        }
    }

    private func execute(_ command: LiveLines.Command) {
        switch command {
        case .look(let root):
            var ref: String?
            if let root {
                guard let found = self.ref(of: root) else { return }
                ref = found
            }
            guard let result = send(SnapshotMethod.self, .init(target: target, root: ref, maxNodes: 250, maxDepth: 40)) else { return }
            remember(result.root.ref)
            listedWindow = result.window
            succeed(LiveLines.listing(result))
        case .see(let element):
            see(element)
        case .act(let action, let element, let text):
            act(ActMethod.self, .init(target: target, element: element?.selector, action: action, value: text, live: true))
        case .choose(let element, let option):
            act(ActMethod.self, .init(target: target, element: element.selector, action: .select, option: option, live: true))
        case .chooseFile(let path):
            act(ActMethod.self, .init(target: target, element: nil, action: .chooseFile, value: path, live: true))
        case .click(let action, let place, let real, let modifiers):
            point(.init(target: target, action: action, element: place.selector, modifiers: modifiers, real: real ? true : nil), at: place)
        case .hold(let action, let place, let seconds):
            point(.init(target: target, action: action, element: place.selector, hold: seconds), at: place)
        case .scroll(let place, let dx, let dy, let real):
            point(.init(target: target, action: .scroll, element: place.selector, dx: dx, dy: dy, real: real ? true : nil), at: place)
        case .swipe(let place, let dx, let dy):
            point(.init(target: target, action: .swipe, element: place.selector, dx: dx, dy: dy, duration: 0.3), at: place)
        case .drag(let from, let to, let modifiers, let place):
            drag(from, to: to, modifiers: modifiers, place: place)
        case .menu(let path, let extras):
            act(MenuSelectMethod.self, .init(app: target.app, path: path, extras: extras ? true : nil, live: true))
        case .menus(let path, let extras): menus(path, extras: extras)
        case .findDrawn(let text): findDrawn(text)
        case .realKey(let keys): act(ActMethod.self, .init(target: target, element: nil, action: .key, value: keys, real: true, live: true))
        case .find(let wanted): find(wanted)
        case .read(let element, let until, let max):
            read(.init(target: target, element: element.selector), until: until, max: max, named: element.written)
        case .readPage(let until, let max):
            read(.init(target: target, page: true), until: until, max: max, named: "the page")
        case .waitFor(let wanted, let gone, let timeout):
            if case .ref = wanted { return expect(wanted, Expectation(gone: gone), timeout: timeout) }
            guard let result = send(WaitMethod.self, .init(target: target, element: wanted.selector, gone: gone, timeout: timeout)) else { return }
            remember(result.node?.ref)
            let reply = LiveLines.wait(result, for: wanted, gone: gone)
            if reply.failed {
                fail(reply.text)
            } else {
                succeed(reply.text)
            }
        case .expect(let element, let expectation, let timeout): expect(element, expectation, timeout: timeout)
        case .windows: windows()
        case .window(let action, let first, let second):
            guard let result = send(WindowActionMethod.self, .init(
                target: target, action: action, x: action == .move ? first : nil, y: action == .move ? second : nil,
                width: action == .resize ? first : nil, height: action == .resize ? second : nil
            )) else { return }
            succeed(LiveLines.windowReply(result))
        case .tabs: tabs()
        case .tab(let tab):
            guard let ref = tabRef(tab) else { return }
            press(ref)
        case .closeTab(let tab): closeTab(tab)
        case .reload:
            act(ActMethod.self, .init(target: target, element: nil, action: .key, value: LiveLines.shortcutKey + "+r", live: true))
        case .launch(let line): launch(line)
        case .quit(let force): quit(force: force)
        case .clipboard: clipboard()
        case .device(let line): device(line)
        case .build(let line): succeed("started \(line.start(for: target))")
        case .buildStatus(let id): buildStatus(id)
        case .recordStart(let path, let seconds): startRecording(path, seconds: seconds)
        case .recordStop(let id): stopRecording(id)
        case .help(let word): succeed(LiveLines.help(word, pictures: offersPictures))
        case .pressKey(let key):
            pressKey(key)
        case .waitUntilSettled:
            settle()
            if !lost { succeed("settled") }
        }
    }

    /// Sends a pointer action at `place` that may answer before its wait ends.
    private func point(_ params: PointerMethod.Params, at place: LiveLines.PointerTarget) {
        guard let (point, target) = aim(place, in: params.target) else { return }
        var params = params
        (params.point, params.target, params.live) = (point, target, true)
        act(PointerMethod.self, params)
    }

    /// Drags from one place onto another, the second in the window or app `other` names when it
    /// isn't in the session's.
    private func drag(_ from: LiveLines.PointerTarget, to: LiveLines.PointerTarget, modifiers: [String], place other: String?) {
        var drop: Target?
        if let other {
            guard let found = place(named: other) else { return }
            drop = found
        }
        guard let (point, start) = aim(from, in: target), let (toPoint, end) = aim(to, in: drop ?? start) else { return }
        act(PointerMethod.self, .init(
            target: drop == nil ? end : start, action: .drag, element: from.selector, point: point, to: to.selector, toPoint: toPoint,
            toTarget: drop == nil ? nil : end, modifiers: modifiers, live: true
        ))
    }

    /// The point a pointer line sends for `place` and the window it is in: a point is a pixel of
    /// the last picture of the window `target` names, or of its app when it names none, and is sent
    /// in that window's points. An element has no point. Nil when no picture is on record, after
    /// refusing the line.
    private func aim(_ place: LiveLines.PointerTarget, in target: Target) -> (point: Point?, target: Target)? {
        guard let point = place.point else { return (nil, target) }
        guard let taken = record.last(of: target) else {
            let how = offersPictures ? "take one with see, then give the point as it is in the picture" : "find ocr <text> gives points, or name an element"
            fail("\(point.x.short),\(point.y.short) is a pixel of a picture, and none of this window has been taken: \(how)")
            return nil
        }
        let isDevice = target.simulatorDevice != nil || target.androidDevice != nil
        return (taken.measure.windowPoint(point), isDevice ? target : Target(app: target.app, window: taken.window.id))
    }

    /// The ref of an element, for the requests that take only a ref: found by reading the element
    /// when it is named another way, once the running action's wait has ended; nil when that
    /// failed, after writing why.
    func ref(of element: LiveLines.Target) -> String? {
        if case .ref(let ref) = element { return ref }
        settleRunning()
        guard !lost, let found = send(ReadMethod.self, .init(target: target, element: element.selector, visible: true)) else { return nil }
        remember(found.element.ref)
        return found.element.ref
    }

    /// Takes a picture of the window or of one element, puts it where pictures go, and remembers
    /// how it lies on the window for the points of later lines.
    private func see(_ element: LiveLines.Target?) {
        var ref: String?
        if let element {
            guard let found = self.ref(of: element) else { return }
            ref = found
        }
        let params = ScreenshotMethod.Params(target: target, element: ref, maxSize: pictureSize, labels: false, grid: nil, points: true)
        guard let result = send(ScreenshotMethod.self, params) else { return }
        switch pictures {
        case .files(let directory):
            guard let data = Data(base64Encoded: result.pngBase64) else {
                fail(LiveLines.failure(message: "The picture's data from the helper isn't valid base64."))
                return
            }
            let path: String
            do {
                let file = try TemporaryScreenshots.file(for: result.window, in: directory)
                try data.write(to: file)
                path = file.path
            } catch {
                fail(LiveLines.failure(message: "Couldn't write the picture: \(error.localizedDescription)"))
                return
            }
            record.keep(.init(result), of: result.window, asked: target.app, isWhole: result.crop == nil)
            succeed(LiveLines.picture(result, path: path))
        case .inline:
            record.keep(.init(result), of: result.window, asked: target.app, isWhole: result.crop == nil)
            succeed(LiveLines.picture(result, path: nil))
        case .handed(let give):
            record.keep(.init(result), of: result.window, asked: target.app, isWhole: result.crop == nil)
            succeed(LiveLines.picture(result)) { give(result, $0) }
        }
    }

    /// Presses the element whose label is exactly `key`, or sends `key` when there is none; when
    /// the window can't be searched, refuses the line as before.
    private func pressKey(_ key: String) {
        let found: FindMethod.Result
        do {
            found = try connection.call(FindMethod.self, .init(target: target, text: key, exact: true, limit: 1))
            connection.takeQueuedNotifications().forEach(take)
        } catch let error as SocketError {
            lose(error)
            return
        } catch let error as HarnessClientError {
            lose(error)
            return
        } catch {
            connection.takeQueuedNotifications().forEach(take)
            fail(LiveLines.keyRefusal(key))
            return
        }
        if found.matches.isEmpty {
            act(ActMethod.self, .init(target: target, element: nil, action: .key, value: key, live: true))
        } else {
            act(ActMethod.self, .init(target: target, element: ElementSelector(text: key, exact: true), action: .press, value: nil, live: true))
        }
    }

    /// Sends an action that may answer before its wait ends; it is then the running one.
    func act<M: RPCMethod>(_ method: M.Type, _ params: M.Params) where M.Result == ActionResult {
        let result = send(method, params)
        running = result?.following == true ? connection.lastRequestID : nil
        reported = result.map(LiveLines.reports) ?? false
        remember(result?.changes.first?.node.ref ?? result?.focus?.element.ref)
        if let result { succeed(LiveLines.reply(result)) }
    }

    /// Sends a request and writes the lines that came before its response; nil when it failed,
    /// after writing why.
    func send<M: RPCMethod>(_ method: M.Type, _ params: M.Params) -> M.Result? {
        switch attempt({ try connection.call(method, params) }) {
        case .success(let result)?: return result
        case .failure(let error)?: refuse(error)
        case nil: break
        }
        return nil
    }

    /// Runs `body`, which makes requests on the connection, and writes the lines that came
    /// meanwhile; an error of the helper's or of a line is given back, and nil means the
    /// connection was lost, after writing so.
    func attempt<Value>(_ body: () throws -> Value) -> Result<Value, any Error>? {
        do {
            let value = try body()
            connection.takeQueuedNotifications().forEach(take)
            return .success(value)
        } catch let error as SocketError {
            lose(error)
        } catch let error as HarnessClientError {
            lose(error)
        } catch {
            connection.takeQueuedNotifications().forEach(take)
            return .failure(error)
        }
        return nil
    }

    /// Writes the failure for an error of the helper's or of a line.
    func refuse(_ error: any Error) {
        switch error {
        case let error as RPCError: fail(LiveLines.failure(error, refLetters: refLetters, adding: adding(error)))
        case let error as LineProblem: fail(LiveLines.failure(message: error.message))
        default: fail(LiveLines.failure(message: String(describing: error)))
        }
    }

    /// Writes the running action's lines until its last, before a request that would cut its wait
    /// though it only reads.
    func settleRunning() {
        if running != nil { settle() }
    }

    /// Writes the lines that have already arrived for the running action.
    private func pollLater() {
        do {
            while running != nil, let notification = try connection.nextNotification(timeout: 0.001) {
                take(notification)
            }
        } catch {
            lose(error)
        }
    }

    /// Writes the running action's lines until its last, giving up after `patience`.
    private func settle() {
        let deadline = Date().addingTimeInterval(Self.patience)
        do {
            while running != nil, deadline.timeIntervalSinceNow > 0,
                  let notification = try connection.nextNotification(timeout: max(deadline.timeIntervalSinceNow, 0.001)) {
                take(notification)
            }
        } catch {
            lose(error)
        }
    }

    /// Writes a notification's `~` line when it belongs to the running action.
    private func take(_ notification: RPCNotification) {
        guard notification.method == LaterChanges.method, let running,
              let later = try? notification.params?.decode(as: LaterChanges.self), later.request == running else { return }
        if let text = LiveLines.later(later, reported: reported) { write(LiveLines.line(.later, text)) }
        if LiveLines.reports(later) { reported = true }
        if later.done { self.running = nil }
    }

    /// Writes the reply line, or passes it to `writing` to write.
    func succeed(_ text: String, writing: ((String) -> Void)? = nil) {
        (writing ?? write)(LiveLines.line(.reply, text))
        lastSucceeded = true
        failing = nil
    }

    /// Writes the failure, saying so when the same line has failed `repeatedFailures` times
    /// running.
    func fail(_ text: String) {
        let count = failing?.line == current ? (failing?.count ?? 0) + 1 : 1
        failing = (current, count)
        let note = count >= Self.repeatedFailures ? " This line has failed \(count) times; look, then try another way." : ""
        write(LiveLines.line(.failure, text + note))
        lastSucceeded = false
        lineFailed = true
    }

    /// Remembers the letters `ref` starts with, for the failure of a ref with others.
    func remember(_ ref: String?) {
        if let letters = ref.flatMap(LiveLines.refLetters) { refLetters = letters }
    }

    /// Writes that the connection was lost and, when an action was being sent, that it may or may
    /// not have happened.
    private func lose(_ error: any Error) {
        let lost = LiveLines.failure(message: "Lost the connection to the helper: \(String(describing: error))")
        let unsure = command.map { !$0.onlyReads } == true ? " The line may or may not have run; look before writing it again." : ""
        write(LiveLines.line(.failure, lost + unsure))
        lastSucceeded = false
        lostTo = error
    }
}
