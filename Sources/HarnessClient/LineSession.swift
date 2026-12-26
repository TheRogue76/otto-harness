import Foundation
import HarnessProtocol

/// A session of lines: runs the commands of lines on one connection, one at a time, and writes a
/// reply line for each and the lines that follow an action's reply.
final class LineSession {
    /// How long to wait for a running action's last line, for a bare `wait` and at the end.
    static let patience: TimeInterval = 10

    let connection: HarnessConnection
    let target: Target
    private let write: (String) -> Void
    /// Takes each picture with its reply line, and writes that line in place of the session.
    private let give: (ScreenshotMethod.Result, String) -> Void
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
    /// Whether the caller can be given pictures.
    let offersPictures: Bool
    /// The request id of the live action whose wait may still be running.
    private(set) var running: Int?
    /// Whether a change or a notice has been written for the running action.
    private var reported = false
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

    /// The longest edge of a picture from `see`, in pixels.
    static let pictureSize = 768

    /// A session on `connection` for the window `target` names, passing each line it writes to
    /// `write`, but for the reply line of a picture from `see`, which goes with the picture to
    /// `give`; without `offersPictures` there is no `see`. `record` holds how pictures lie on their
    /// windows, for the points of later lines. A failure the helper gives has what `adding` returns
    /// for it after it. No line starts once `isCancelled` says so.
    init(
        connection: HarnessConnection, target: Target, offersPictures: Bool = true, record: PictureRecord = PictureRecord(),
        adding: @escaping (RPCError) -> String? = { _ in nil }, isCancelled: @escaping () -> Bool = { false }, give: @escaping (ScreenshotMethod.Result, String) -> Void,
        write: @escaping (String) -> Void
    ) {
        self.adding = adding
        self.isCancelled = isCancelled
        self.connection = connection
        self.target = target
        self.give = give
        self.offersPictures = offersPictures
        self.record = record
        self.write = write
    }

    /// How long `announce` waits for the helper, a little over the two minutes the prompt waits.
    static let announceTimeout: TimeInterval = 130

    /// Tells the helper a live session starts on `connection`, so the user is asked to allow live
    /// mode now if they haven't; `liveAllowed` is what `hello` said, and when it is false `note`
    /// is given a line saying where the user answers. A helper that doesn't know `live.start` is
    /// let be; a refusal is thrown.
    static func announce(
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
        for line in behind() where Lines.parse(line) != .blank {
            write(Lines.line(.failure, Lines.notRun))
        }
        return false
    }

    private func handle(_ line: String) {
        current = line.trimmingCharacters(in: .whitespacesAndNewlines)
        switch Lines.parse(line, pictures: offersPictures) {
        case .blank: return
        case .problem(let message): fail(message)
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
        case .drag(let from, let to, let modifiers, let hold, let place):
            drag(from, to: to, modifiers: modifiers, hold: hold ?? 0.3, place: place)
        case .menu(let path, let extras, let real):
            act(MenuSelectMethod.self, .init(app: target.app, path: path, extras: extras ? true : nil, real: real ? true : nil, live: true))
        case .menus(let path, let extras): menus(path, extras: extras)
        case .findDrawn(let text): findDrawn(text)
        case .waitForDrawn(let text, let timeout): waitForDrawn(text, timeout: timeout)
        case .real(let action, let text): act(ActMethod.self, .init(target: target, element: nil, action: action, value: text, real: true, live: true))
        case .find(let wanted): find(wanted)
        case .read(let element, let until, let max, let more):
            let params = ReadMethod.Params(target: target, element: element.selector)
            more ? readOn(params, until: until, max: max, named: element.written) : read(params, until: until, max: max, named: element.written)
        case .readPage(let until, let max, let more):
            let params = ReadMethod.Params(target: target, page: true)
            more ? readOn(params, until: until, max: max, named: "page") : read(params, until: until, max: max, named: "page")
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
        case .windows: windows()
        case .window(let action, let first, let second):
            guard let result = send(WindowActionMethod.self, .init(
                target: target, action: action, x: action == .move ? first : nil, y: action == .move ? second : nil,
                width: action == .resize ? first : nil, height: action == .resize ? second : nil
            )) else { return }
            succeed(Lines.windowReply(result))
        case .tabs: tabs()
        case .tab(let tab):
            guard let ref = tabRef(tab) else { return }
            press(ref)
        case .closeTab(let tab): closeTab(tab)
        case .reload:
            act(ActMethod.self, .init(target: target, element: nil, action: .key, value: Lines.shortcutKey + "+r", live: true))
        case .launch: fail("launch runs before the lines after it, not among them")
        case .quit(let force): quit(force: force)
        case .clipboard: clipboard()
        case .device(let line): device(line)
        case .build(let line): succeed("started \(line.start(for: target))")
        case .buildStatus(let id): buildStatus(id)
        case .recordStart(let path, let seconds): startRecording(path, seconds: seconds)
        case .recordStop(let id): stopRecording(id)
        case .help(let word): succeed(Lines.help(word, pictures: offersPictures))
        case .pressKey(let key):
            pressKey(key)
        case .waitUntilSettled: waitUntilSettled()
        case .pause(let seconds): pause(seconds)
        }
    }

    /// Seconds a request may take beyond the time it was itself given.
    static let margin: TimeInterval = 60

    /// Sends a pointer action at `place` that may answer before its wait ends.
    private func point(_ params: PointerMethod.Params, at place: Lines.PointerTarget) {
        guard let (point, target) = aim(place, in: params.target) else { return }
        var params = params
        (params.point, params.target, params.live) = (point, target, true)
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
            toTarget: drop == nil ? nil : end, modifiers: modifiers, hold: hold, live: true
        ))
    }

    /// The point a pointer line sends for `place` and the window it is in: a point is a pixel of
    /// the last picture of the window `target` names, or of its app when it names none, and is sent
    /// in that window's points. An element has no point. Nil when no picture is on record, after
    /// refusing the line.
    private func aim(_ place: Lines.PointerTarget, in target: Target) -> (point: Point?, target: Target)? {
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
    func ref(of element: Lines.Target) -> String? {
        if case .ref(let ref) = element { return ref }
        settleRunning()
        guard !lost, let found = send(ReadMethod.self, .init(target: target, element: element.selector, visible: true)) else { return nil }
        remember(found.element.ref)
        return found.element.ref
    }

    /// Takes a picture of the window or of one element, gives it, and remembers how it lies on the
    /// window for the points of later lines.
    private func see(_ element: Lines.Target?) {
        var ref: String?
        if let element {
            guard let found = self.ref(of: element) else { return }
            ref = found
        }
        let params = ScreenshotMethod.Params(target: target, element: ref, maxSize: Self.pictureSize, labels: false, grid: nil, points: true)
        guard let result = send(ScreenshotMethod.self, params) else { return }
        record.keep(.init(result), of: result.window, asked: target.app, isWhole: result.crop == nil)
        succeed(Lines.picture(result)) { self.give(result, $0) }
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
            fail(Lines.keyRefusal(key))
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
        reported = result.map(Lines.reports) ?? false
        remember(result?.changes.first?.node.ref ?? result?.focus?.element.ref)
        if let result { succeed(Lines.reply(result)) }
    }

    /// Sends a request and writes the lines that came before its response; nil when it failed,
    /// after writing why.
    func send<M: RPCMethod>(_ method: M.Type, _ params: M.Params, timeout: TimeInterval? = nil) -> M.Result? {
        switch attempt({ try connection.call(method, params, timeout: timeout) }) {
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
        fail(Lines.failure(of: error, refLetters: refLetters, adding: (error as? RPCError).flatMap(adding)))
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

    /// How long a bare `wait` watches a window that keeps changing, in seconds.
    private static let settlePatience: TimeInterval = 5

    /// Waits for the running action's last line, or with none running until two reads of the
    /// window a moment apart are the same.
    private func waitUntilSettled() {
        if running != nil {
            settle()
            if !lost { succeed("settled") }
            return
        }
        let deadline = Date().addingTimeInterval(Self.settlePatience)
        let listing = SnapshotMethod.Params(target: target, maxNodes: 250, maxDepth: 40)
        var last: UINode?
        while true {
            guard let read = attempt({ try connection.call(SnapshotMethod.self, listing).root }) else { return }
            switch read {
            case .failure(let error): return succeed("nothing to wait for: " + Lines.failure(of: error))
            case .success(let root):
                if root == last { return succeed("settled") }
                last = root
            }
            guard deadline.timeIntervalSinceNow > 0, !isCancelled() else { return succeed("still changing after \(Self.settlePatience.short) s") }
            Thread.sleep(forTimeInterval: 0.25)
        }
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
        if let text = Lines.later(later, reported: reported) { write(Lines.line(.later, text)) }
        if Lines.reports(later) { reported = true }
        if later.done { self.running = nil }
    }

    /// Writes the reply line, or passes it to `writing` to write.
    func succeed(_ text: String, writing: ((String) -> Void)? = nil) {
        (writing ?? write)(Lines.line(.reply, text))
        failing = nil
    }

    /// Writes the failure, saying so when the same line has failed `repeatedFailures` times
    /// running.
    func fail(_ text: String) {
        let count = failing?.line == current ? (failing?.count ?? 0) + 1 : 1
        failing = (current, count)
        let note = count >= Self.repeatedFailures ? " This line has failed \(count) times; look, then try another way." : ""
        write(Lines.line(.failure, text + note))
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
        write(Lines.line(.failure, lost + unsure))
        lostTo = error
    }
}
