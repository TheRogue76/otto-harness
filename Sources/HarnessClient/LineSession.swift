import Foundation
import HarnessProtocol

/// A session of lines: runs the commands of lines on one connection, one at a time, and writes a
/// reply line for each and the lines that follow an action's reply.
final class LineSession {
    /// How long to wait for a running action's last line, for a bare `wait` and at the end.
    static let patience: TimeInterval = 10

    let connection: any HarnessCalling
    /// The app and window the lines are for.
    var target: Target
    private let write: (AnswerPiece) -> Void
    let options: Options
    /// What to add to the failure line for a helper's error; nil adds nothing.
    private let adding: (RPCError) -> String?
    /// The window the last listing showed.
    private(set) var listedWindow: WindowInfo?
    /// The letters the refs of the last reply that named one start with.
    private var refLetters: String?
    /// The command being run; nil between lines.
    private var command: Lines.Command?
    /// How the pictures given lie on their windows.
    let record: PictureRecord
    /// The helper's last result for the line being handled.
    private var result: (any Encodable)?
    /// What the items of the last list read hold, in order, for the checks on them.
    var lastItems: [String]?
    /// What the last plain read gave, and whether it was of a page, for the checks on the items of a
    /// list whose text it gave whole.
    var lastRead: (result: ReadMethod.Result, isPage: Bool)?
    /// The request id of the action whose window may still be settling.
    private(set) var running: Int?
    /// Whether a change or a notice has been written for the running action.
    private var reported = false
    /// Whether the running action's effect hadn't been seen when it was last written of.
    private var unconfirmed = false
    /// Whether the line being handled has failed.
    private var lineFailed = false
    /// Why the connection was lost, once it has been.
    private var lostTo: (any Error)?
    var lost: Bool { lostTo != nil }
    /// The line being handled, trimmed.
    private var current = ""
    /// The last line that failed, trimmed, and how many times running it has failed.
    private var failing: (line: String, count: Int)?
    /// Where the last read of a list stopped, by the ref of the element that was read.
    var readSoFar: [String: ReadSoFar] = [:]
    /// Whether the caller has cancelled the call whose lines are being run.
    private let isCancelled: () -> Bool

    /// How many times running a line fails before its failure says so.
    static let repeatedFailures = 3

    /// What differs between the callers of lines: a server, a command and a flow.
    struct Options {
        /// Whether the caller can be given pictures; without them there is no `see`.
        var offersPictures = true
        /// The longest edge of a picture from `see`, in pixels.
        var pictureSize = 768
        /// Saves a picture and gives the file's path, for a caller that gets pictures as files.
        var savePicture: ((ScreenshotMethod.Result) throws -> String)?
        /// Whether a point is one of the window's own and not a pixel of its last picture.
        var pointsAreWindows = false
        /// Whether `build` answers when the build has ended, and not as soon as it has started.
        var waitsForBuilds = false
        /// The longest a list is scrolled for one line, in seconds: hosts of a server give up on a
        /// call that takes longer.
        var listPatience: Double = 45
        /// Most characters the reply for a list holds, the rest coming with `more`.
        var listLimit = Lines.readLimit
        /// The folder that paths which aren't whole start from.
        var directory = FileManager.default.currentDirectoryPath
        /// The app a name stands for, for a caller that has names of its own; nil for any other name.
        var namedApp: (String) -> String? = { _ in nil }
    }

    /// A session on `connection` for the window `target` names, passing each line it writes to
    /// `write`. `record` holds how pictures lie on their windows, for the points of later lines. A
    /// failure the helper gives has what `adding` returns for it after it. No line starts once
    /// `isCancelled` says so.
    init(
        connection: any HarnessCalling, target: Target, options: Options = Options(), record: PictureRecord = PictureRecord(),
        adding: @escaping (RPCError) -> String? = { _ in nil }, isCancelled: @escaping () -> Bool = { false }, write: @escaping (AnswerPiece) -> Void
    ) {
        self.adding = adding
        self.isCancelled = isCancelled
        self.connection = connection
        self.target = target
        self.options = options
        self.record = record
        self.write = write
        connection.keepsNotifications = true
    }

    /// What `perform` did with its lines.
    struct Performed {
        /// Whether a line failed or the connection was lost.
        var failed: Bool
        /// Why the connection was lost, with the index of the line being run then; nil when it
        /// wasn't.
        var lost: (error: any Error, line: Int)?
    }

    /// Writes the lines that have come for the running action since the last call, then runs
    /// `lines` in order, a failed one writing `not run` for each line behind it, and returns
    /// without waiting for the last action's wait to end.
    func perform(_ lines: [String]) -> Performed {
        if running != nil { pollLater() }
        if let lostTo { return Performed(failed: true, lost: (lostTo, 0)) }
        for (index, line) in lines.enumerated() {
            if isCancelled() { return Performed(failed: true, lost: nil) }
            let succeeded = step(line, behind: { Array(lines[(index + 1)...]) })
            if let lostTo { return Performed(failed: true, lost: (lostTo, index)) }
            if !succeeded { return Performed(failed: true, lost: nil) }
        }
        return Performed(failed: false, lost: nil)
    }

    /// Whether the connection to the helper has been lost.
    var isLost: Bool { lost }

    /// Writes the lines that have come for the running action, and finds out if the helper closed
    /// the connection while the session had nothing running.
    func catchUp() {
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
    func finish() {
        if running != nil { settle() }
    }

    /// Handles one line; when it fails, writes `not run` for each line `behind` gives that isn't
    /// blank. Returns whether it didn't fail.
    @discardableResult
    private func step(_ line: String, behind: () -> [String]) -> Bool {
        lineFailed = false
        handle(line)
        guard lineFailed else { return true }
        AnswerPiece.notRun(behind().filter { Lines.parse($0) != .blank }).forEach(write)
        return false
    }

    private func handle(_ line: String) {
        current = line.trimmingCharacters(in: .whitespacesAndNewlines)
        result = nil
        switch Lines.parse(line, pictures: options.offersPictures) {
        case .blank: return
        case .problem(let message): fail(message, of: LineProblem(message), isUnreadable: true)
        case .command(let command):
            self.command = command
            execute(command)
            self.command = nil
        }
    }

    private func execute(_ command: Lines.Command) {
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
            succeed(Lines.listing(result))
        case .see(let element):
            see(element)
        case .act(let action, let element, let text):
            act(ActMethod.self, .init(target: target, element: element?.selector, action: action, value: text))
        case .choose(let element, let option):
            act(ActMethod.self, .init(target: target, element: element.selector, action: .select, option: option))
        case .chooseFile(let path):
            act(ActMethod.self, .init(target: target, element: nil, action: .chooseFile, value: path))
        case .click(let action, let place, let real, let modifiers):
            point(.init(target: target, action: action, element: place.selector, modifiers: modifiers, real: real ? true : nil), at: place)
        case .hold(let action, let place, let seconds):
            point(.init(target: target, action: action, element: place.selector, hold: seconds), at: place)
        case .scroll(let place, let dx, let dy, let real):
            var selector = place.selector
            if place == .window {
                guard let window = windowElement() else { return }
                selector = window
            }
            point(.init(target: target, action: .scroll, element: selector, dx: dx, dy: dy, real: real ? true : nil), at: place)
        case .swipe(let place, let dx, let dy):
            point(.init(target: target, action: .swipe, element: place.selector, dx: dx, dy: dy, duration: 0.3), at: place)
        case .drag(let from, let to, let modifiers, let hold, let place):
            drag(from, to: to, modifiers: modifiers, hold: hold ?? 0.3, place: place)
        case .menu(let path, let extras, let real):
            act(MenuSelectMethod.self, .init(app: target.app, path: path, extras: extras ? true : nil, real: real ? true : nil))
        case .menus(let path, let extras): menus(path, extras: extras)
        case .findDrawn(let text): findDrawn(text)
        case .waitForDrawn(let text, let timeout): waitForDrawn(text, timeout: timeout)
        case .real(let action, let text): act(ActMethod.self, .init(target: target, element: nil, action: action, value: text, real: true))
        case .find(let wanted): find(wanted)
        case .read(let element, let until, let max, let more):
            let params = ReadMethod.Params(target: target, element: element.selector)
            more ? readOn(params, until: until, max: max, named: element.written) : read(params, until: until, max: max, named: element.written)
        case .readPage(let until, let max, let more):
            let params = ReadMethod.Params(target: target, page: true)
            more ? readOn(params, until: until, max: max, named: "page") : read(params, until: until, max: max, named: "page")
        case .readEvery(let element, let until, let max, let more): readEvery(element, until: until, max: max, goingOn: more)
        case .waitFor(let wanted, let gone, let timeout):
            if case .ref = wanted { return expect(wanted, Expectation(gone: gone), timeout: timeout) }
            guard let result = send(WaitMethod.self, .init(target: target, element: wanted.selector, gone: gone, timeout: timeout), timeout: timeout + Self.margin) else { return }
            remember(result.node?.ref)
            let reply = Lines.wait(result, for: wanted, gone: gone)
            if reply.failed {
                fail(reply.text)
            } else {
                succeed(reply.text)
            }
        case .expect(let element, let expectation, let timeout): expect(element, expectation, timeout: timeout)
        case .expectItems(let expected): expectItems(expected)
        case .windows: windows()
        case .window(let action, let first, let second):
            act(WindowActionMethod.self, .init(
                target: target, action: action, x: action == .move ? first : nil, y: action == .move ? second : nil,
                width: action == .resize ? first : nil, height: action == .resize ? second : nil
            ), worded: Lines.windowReply)
        case .tabs: tabs()
        case .tab(let tab):
            showTab(tab)
        case .tabBeside(let after): showTab(after: after)
        case .closeTab(let tab): closeTab(tab)
        case .reload:
            act(ActMethod.self, .init(target: target, element: nil, action: .key, value: Lines.shortcutKey + "+r"))
        case .go(let address, let tab): navigate(address, in: tab)
        case .open(let address): navigate(address, newTab: true)
        case .launch: fail("launch runs before the lines after it, not among them")
        case .quit(let force): quit(force: force)
        case .clipboard: clipboard()
        case .device(let line): device(line)
        case .build(let line): build(line)
        case .buildStatus(let id): buildStatus(id)
        case .recordStart(let path, let seconds): startRecording(path, seconds: seconds)
        case .recordStop(let id): stopRecording(id)
        case .recordFrames(let movie, let every, let folder): saveFrames(of: movie, every: every, in: folder)
        case .help(let word): succeed(Lines.help(word, pictures: options.offersPictures))
        case .pressKey(let key):
            pressKey(key)
        case .waitUntilSettled: waitUntilStill()
        case .pause(let seconds): pause(seconds)
        }
    }

    /// Seconds a request may take beyond the time it was itself given.
    static let margin: TimeInterval = 60

    /// Sends a pointer action at `place` that may answer before its wait ends.
    private func point(_ params: PointerMethod.Params, at place: Lines.PointerTarget) {
        guard let (point, target) = aim(place, in: params.target) else { return }
        var params = params
        (params.point, params.target) = (point, target)
        act(PointerMethod.self, params)
    }

    /// Drags from one place onto another, the second in the window or app `other` names when it
    /// isn't in the session's.
    private func drag(_ from: Lines.PointerTarget, to: Lines.PointerTarget, modifiers: [String], hold: Double, place other: String?) {
        var drop: Target?
        if let other {
            guard let found = place(named: other) else { return }
            drop = found
        }
        guard let (point, start) = aim(from, in: target), let (toPoint, end) = aim(to, in: drop ?? start) else { return }
        act(PointerMethod.self, .init(
            target: drop == nil ? end : start, action: .drag, element: from.selector, point: point, to: to.selector, toPoint: toPoint,
            toTarget: drop == nil ? nil : end, modifiers: modifiers, hold: hold
        ))
    }

    /// The point a pointer line sends for `place` and the window it is in: a point is a pixel of
    /// the last picture of the window `target` names, or of its app when it names none, and is sent
    /// in that window's points. An element has no point. Nil, after refusing the line, when no
    /// picture is on record, or when the window has another size now or is gone.
    private func aim(_ place: Lines.PointerTarget, in target: Target) -> (point: Point?, target: Target)? {
        guard let point = place.point else { return (nil, target) }
        guard !options.pointsAreWindows else { return (point, target) }
        guard let taken = record.last(of: target) else {
            let how = options.offersPictures ? "take one with see, then give the point as it is in the picture" : "find ocr <text> gives points, or name an element"
            fail("\(point.x.short),\(point.y.short) is a pixel of a picture, and none of this window has been taken: \(how)")
            return nil
        }
        if target.simulatorDevice != nil || target.androidDevice != nil { return (taken.measure.windowPoint(point), target) }
        guard let now = send(WindowsMethod.self, .init(app: target.app)) else { return nil }
        guard let window = now.windows.first(where: { $0.id == taken.window }) else {
            fail("the window of the picture \(point.x.short),\(point.y.short) is a pixel of is gone: take a new picture with see")
            return nil
        }
        guard taken.fits(window) else {
            fail("the window has another size than in the picture \(point.x.short),\(point.y.short) is a pixel of, so the point is somewhere else now: take a new picture with see")
            return nil
        }
        return (taken.measure.windowPoint(point), Target(app: target.app, window: taken.window))
    }

    /// The window the lines are for as an element; nil when it can't be read, after writing why.
    private func windowElement() -> ElementSelector? {
        guard let found = send(SnapshotMethod.self, .init(target: target, root: nil, maxNodes: 1, maxDepth: 1)) else { return nil }
        remember(found.root.ref)
        return ElementSelector(ref: found.root.ref)
    }

    /// The ref of an element, for the requests that take only a ref: found by reading the element
    /// when it is named another way; nil when that failed, after writing why.
    func ref(of element: Lines.Target) -> String? {
        if case .ref(let ref) = element { return ref }
        guard let found = send(ReadMethod.self, .init(target: target, element: element.selector, visible: true)) else { return nil }
        remember(found.element.ref)
        return found.element.ref
    }

    /// Takes a picture of the window or of one element, gives it, and remembers how it lies on the
    /// window for the points of later lines. An element named without a ref is looked up only once
    /// the running action's window has been drawn, which the look-up alone wouldn't wait for.
    private func see(_ element: Lines.Target?) {
        var ref: String?
        if case .ref(let named)? = element {
            ref = named
        } else if let element {
            finish()
            guard !lost, let found = self.ref(of: element) else { return }
            ref = found
        }
        let params = ScreenshotMethod.Params(target: target, element: ref, maxSize: options.pictureSize, points: true)
        guard let result = send(ScreenshotMethod.self, params) else { return }
        record.keep(.init(result), of: result.window, asked: target.app, isWhole: result.crop == nil)
        var path: String?
        do {
            path = try options.savePicture?(result)
        } catch {
            return fail(Lines.failure(message: "Couldn't save the picture: \((error as? LineProblem)?.message ?? error.localizedDescription)"), of: error)
        }
        succeed(Lines.picture(result) + (path.map { "; saved to \($0)" } ?? ""), picture: result, path: path)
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
            fail(Lines.keyRefusal(key), of: error)
            return
        }
        if found.matches.isEmpty {
            act(ActMethod.self, .init(target: target, element: nil, action: .key, value: key))
        } else {
            act(ActMethod.self, .init(target: target, element: ElementSelector(text: key, exact: true), action: .press, value: nil))
        }
    }

    /// Sends an action, which may answer before its window has settled and is then the running one,
    /// and writes its reply as `worded` gives it.
    func act<M: RPCMethod>(
        _ method: M.Type, _ params: M.Params, worded: (ActionResult) -> String = Lines.reply
    ) where M.Result == ActionResult {
        let result = send(method, params)
        running = result?.following == true ? connection.lastRequestID : nil
        reported = result.map(Lines.reports) ?? false
        unconfirmed = result?.following == true && result?.effect == "unverifiable"
        remember(result?.changes.first?.node.ref ?? result?.focus?.element.ref)
        if let result { succeed(worded(result)) }
    }

    /// Sends a request and writes the lines that came before its response; nil when it failed,
    /// after writing why.
    func send<M: RPCMethod>(_ method: M.Type, _ params: M.Params, timeout: TimeInterval? = nil) -> M.Result? {
        switch attempt({ try connection.call(method, params, timeout: timeout) }) {
        case .success(let result)?:
            self.result = result
            return result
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
        fail(Lines.failure(of: error, refLetters: refLetters, adding: (error as? RPCError).flatMap(adding)), of: error)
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

    /// How many seconds in a row the helper watches a window for a bare `wait`, one at a time, so
    /// that a call that is cancelled stops waiting.
    private static let stillnessSeconds = 5

    /// Has the helper watch the window until it has stopped changing, and says so when it hasn't.
    private func waitUntilStill() {
        let params = WaitMethod.Params(target: target, element: ElementSelector(), gone: false, timeout: 1)
        for _ in 0..<Self.stillnessSeconds {
            guard let answer = attempt({ try connection.call(WaitMethod.self, params) }) else { return }
            switch answer {
            case .failure(let error): return succeed("nothing to wait for: " + Lines.failure(of: error))
            case .success(let result) where result.satisfied: return succeed("settled")
            case .success: break
            }
            if isCancelled() { break }
        }
        succeed("still changing after \(Self.stillnessSeconds) s")
    }

    /// Lets `seconds` pass, writing the lines that come for the running action meanwhile.
    private func pause(_ seconds: Double) {
        let deadline = Date().addingTimeInterval(seconds)
        while deadline.timeIntervalSinceNow > 0, !lost, !isCancelled() {
            Thread.sleep(forTimeInterval: min(max(deadline.timeIntervalSinceNow, 0), 0.1))
            if running != nil { pollLater() }
        }
        if !lost { succeed("waited \(seconds.short) s") }
    }

    /// Writes a notification's `~` line when it belongs to the running action.
    private func take(_ notification: RPCNotification) {
        guard notification.method == LaterChanges.method, let running,
              let later = try? notification.params?.decode(as: LaterChanges.self), later.request == running else { return }
        if let text = Lines.later(later, reported: reported, unconfirmed: unconfirmed) {
            write(AnswerPiece(text: Lines.line(.later, text), status: .later, result: later))
        }
        if Lines.reports(later) { (reported, unconfirmed) = (true, false) }
        if later.done { self.running = nil }
    }

    /// Writes the reply line, with the helper's result it was made from, or `made` in its place, and
    /// the picture that goes with it.
    func succeed(_ text: String, made: (any Encodable)? = nil, picture: ScreenshotMethod.Result? = nil, path: String? = nil) {
        write(AnswerPiece(text: Lines.line(.reply, text), status: .ran, line: current, result: made ?? result, picture: picture, path: path))
        failing = nil
    }

    /// Writes the failure `error` is, or one of the helper's kind when there is none, saying so when
    /// the same line has failed `repeatedFailures` times running.
    func fail(_ text: String, of error: (any Error)? = nil, isUnreadable: Bool = false) {
        let count = failing?.line == current ? (failing?.count ?? 0) + 1 : 1
        failing = (current, count)
        let note = count >= Self.repeatedFailures ? " This line has failed \(count) times; look, then try another way." : ""
        let error = error ?? RPCError(code: RPCErrorCode.failed, message: text)
        write(.failure(text + note, of: current, error: error, isUnreadable: isUnreadable))
        lineFailed = true
    }

    /// Remembers the letters `ref` starts with, for the failure of a ref with others.
    func remember(_ ref: String?) {
        if let letters = ref.flatMap(Lines.refLetters) { refLetters = letters }
    }

    /// Writes that the connection was lost, or that the helper took too long and is given up on,
    /// and, when an action was being sent, that it may or may not have happened.
    private func lose(_ error: any Error) {
        var lost = Lines.failure(message: "Lost the connection to the helper: \(String(describing: error))")
        if case SocketError.timedOut = error { lost = "The helper didn't answer in time, and may still be busy with it." }
        let unsure = command.map { !$0.onlyReads } == true ? " The line may or may not have run; look before writing it again." : ""
        write(.failure(lost + unsure, of: current, error: error))
        lostTo = error
    }
}
