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

/// An `otto live` session: runs the commands of an input's lines on one connection, one at a
/// time, and writes a reply line for each and the lines that follow an action's reply.
public final class LiveSession {
    /// How long to wait for a running action's last line, for a bare `wait` and at the end.
    public static let patience: TimeInterval = 10

    /// How long to wait for an input line while an action's wait runs, so its lines keep flowing.
    static let pollInterval: TimeInterval = 0.01

    private let connection: HarnessConnection
    private let target: Target
    private let input: any LiveInput
    private let write: (String) -> Void
    private let pictureSize: Int
    private let inlinePictures: Bool
    private let pictureDirectory: URL
    /// How the last picture given lies on the window.
    private var picture: LiveLines.PictureMeasure?
    /// The request id of the live action whose wait may still be running.
    private var running: Int?
    /// Whether a change or a notice has been written for the running action.
    private var reported = false
    private var lastSucceeded = true
    private var lost = false
    /// The line being handled, trimmed.
    private var current = ""
    /// The last line that failed, trimmed, and how many times running it has failed.
    private var failing: (line: String, count: Int)?

    /// How many times running a line fails before its failure says so.
    static let repeatedFailures = 3

    /// The longest edge of a picture from `see` when none is given, in pixels.
    public static let defaultPictureSize = 768

    /// A session on `connection` for the window `target` names, reading `input` and passing each
    /// line it writes to `write`. A picture from `see` has a longest edge of at most `pictureSize`
    /// pixels and is written to a file in `pictureDirectory`, or given in its reply as a data URL
    /// when `inlinePictures`.
    public init(
        connection: HarnessConnection, target: Target, input: any LiveInput, pictureSize: Int = defaultPictureSize,
        inlinePictures: Bool = false, pictureDirectory: URL = TemporaryScreenshots.directory, write: @escaping (String) -> Void
    ) {
        self.connection = connection
        self.target = target
        self.input = input
        self.pictureSize = pictureSize
        self.inlinePictures = inlinePictures
        self.pictureDirectory = pictureDirectory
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

    /// Runs until the input ends and the last action's wait has ended, or the connection is
    /// lost; returns whether the last command run succeeded.
    public func run() -> Bool {
        while !lost {
            if running != nil { pollLater() }
            if lost { break }
            if let line = input.nextLine(timeout: running == nil ? nil : Self.pollInterval) {
                handle(line)
            } else if input.hasEnded {
                settle()
                break
            }
        }
        return lastSucceeded && !lost
    }

    private func handle(_ line: String) {
        current = line.trimmingCharacters(in: .whitespacesAndNewlines)
        switch LiveLines.parse(line) {
        case .blank: return
        case .problem(let message): fail(message)
        case .command(let command): execute(command)
        }
    }

    private func execute(_ command: LiveLines.Command) {
        switch command {
        case .look(let root):
            guard let result = send(SnapshotMethod.self, .init(target: target, root: root, maxNodes: 250, maxDepth: 40)) else { return }
            succeed(LiveLines.listing(result))
        case .see(let element):
            see(element)
        case .act(let action, let element, let text):
            act(ActMethod.self, .init(target: target, element: element?.selector, action: action, value: text, live: true))
        case .click(let action, let place, let real):
            act(PointerMethod.self, .init(
                target: target, action: action, element: place.selector, point: windowPoint(place), diff: true, real: real ? true : nil, live: true
            ))
        case .scroll(let place, let dx, let dy):
            act(PointerMethod.self, .init(
                target: target, action: .scroll, element: place.selector, point: windowPoint(place), dx: dx, dy: dy, diff: true, live: true
            ))
        case .drag(let from, let to):
            act(PointerMethod.self, .init(
                target: target, action: .drag, element: from.selector, point: windowPoint(from), to: to.selector, toPoint: windowPoint(to),
                diff: true, live: true
            ))
        case .menu(let path):
            act(MenuSelectMethod.self, .init(app: target.app, path: path, live: true))
        case .read(let element):
            guard let result = send(ReadMethod.self, .init(target: target, element: element.selector)) else { return }
            succeed(LiveLines.read(result))
        case .waitFor(let text):
            guard let result = send(WaitMethod.self, .init(target: target, element: ElementSelector(text: text))) else { return }
            let reply = LiveLines.wait(result, text: text)
            if reply.failed {
                fail(reply.text)
            } else {
                succeed(reply.text)
            }
        case .waitUntilSettled:
            settle()
            if !lost { succeed("settled") }
        }
    }

    /// Takes a picture of the window or of one element, writes it to a file unless pictures go
    /// inline, and remembers how it lies on the window for the points of later lines. An element
    /// named by its label is first read for its ref, once the running action's wait has ended.
    private func see(_ element: LiveLines.Target?) {
        var ref: String?
        switch element {
        case .ref(let given)?:
            ref = given
        case .label?:
            if running != nil { settle() }
            guard !lost, let found = send(ReadMethod.self, .init(target: target, element: element?.selector)) else { return }
            ref = found.element.ref
        case nil:
            break
        }
        let params = ScreenshotMethod.Params(target: target, element: ref, maxSize: pictureSize, labels: false, grid: nil, points: true)
        guard let result = send(ScreenshotMethod.self, params) else { return }
        var path: String?
        if !inlinePictures {
            guard let data = Data(base64Encoded: result.pngBase64) else {
                fail(LiveLines.failure(message: "The picture's data from the helper isn't valid base64."))
                return
            }
            do {
                let file = try TemporaryScreenshots.file(for: result.window, in: pictureDirectory)
                try data.write(to: file)
                path = file.path
            } catch {
                fail(LiveLines.failure(message: "Couldn't write the picture: \(error.localizedDescription)"))
                return
            }
        }
        picture = LiveLines.PictureMeasure(result)
        succeed(LiveLines.picture(result, path: path))
    }

    /// The point a pointer target sends, in the window's points: as written before any picture,
    /// else taken as the middle of a pixel of the last picture; nil for an element.
    private func windowPoint(_ place: LiveLines.PointerTarget) -> Point? {
        guard let point = place.point else { return nil }
        guard let picture else { return point }
        return picture.windowPoint(point)
    }

    /// Sends an action that may answer before its wait ends; it is then the running one.
    private func act<M: RPCMethod>(_ method: M.Type, _ params: M.Params) where M.Result == ActionResult {
        let result = send(method, params)
        running = result?.following == true ? connection.lastRequestID : nil
        reported = result.map(LiveLines.reports) ?? false
        if let result { succeed(LiveLines.reply(result)) }
    }

    /// Sends a request and writes the lines that came before its response; nil when it failed,
    /// after writing why.
    private func send<M: RPCMethod>(_ method: M.Type, _ params: M.Params) -> M.Result? {
        do {
            let result = try connection.call(method, params)
            connection.takeQueuedNotifications().forEach(take)
            return result
        } catch let error as RPCError {
            connection.takeQueuedNotifications().forEach(take)
            fail(LiveLines.failure(error))
        } catch let error as SocketError {
            lose(error.description)
        } catch let error as HarnessClientError {
            lose(error.description)
        } catch {
            connection.takeQueuedNotifications().forEach(take)
            fail(LiveLines.failure(message: String(describing: error)))
        }
        return nil
    }

    /// Writes the lines that have already arrived for the running action.
    private func pollLater() {
        do {
            while running != nil, let notification = try connection.nextNotification(timeout: 0.001) {
                take(notification)
            }
        } catch {
            lose(String(describing: error))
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
            lose(String(describing: error))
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

    private func succeed(_ text: String) {
        write(LiveLines.line(.reply, text))
        lastSucceeded = true
        failing = nil
    }

    /// Writes the failure, saying so when the same line has failed `repeatedFailures` times
    /// running, then a `not run` line for each line already read behind it.
    private func fail(_ text: String) {
        let count = failing?.line == current ? (failing?.count ?? 0) + 1 : 1
        failing = (current, count)
        let note = count >= Self.repeatedFailures ? " This line has failed \(count) times; look, then try another way." : ""
        write(LiveLines.line(.failure, text + note))
        lastSucceeded = false
        for line in input.takeReadLines() where LiveLines.parse(line) != .blank {
            write(LiveLines.line(.failure, LiveLines.notRun))
        }
    }

    private func lose(_ detail: String) {
        write(LiveLines.line(.failure, LiveLines.failure(message: "Lost the connection to the helper: \(detail)")))
        lastSucceeded = false
        lost = true
    }
}
