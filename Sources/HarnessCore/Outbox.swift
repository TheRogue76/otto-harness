import Foundation
import HarnessProtocol

/// What a connection still has to send, written by a thread of its own, so that nothing the helper
/// does waits for a client that isn't reading. Responses and `changes` lines go out in the order
/// they were handed over; when too many `changes` lines wait, the oldest are left out and the next
/// line for the same request counts what they held.
final class Outbox: @unchecked Sendable {
    /// The most `changes` lines that wait to be written.
    static let limit = 32

    private enum Item {
        case response(Data)
        case later(LaterChanges)
    }

    private let condition = NSCondition()
    private let write: @Sendable (Data) -> Bool
    private var items: [Item] = []
    /// What the lines left out held, by request.
    private var leftOut: [Int: LaterChanges] = [:]
    private var isWriting = false
    private var isAnswering = false
    private var isClosed = false

    /// An outbox that sends each line with `write`, which may block and says whether the line went
    /// out; after one that didn't, nothing more is sent.
    init(write: @escaping @Sendable (Data) -> Bool) {
        self.write = write
    }

    /// Hands over a `changes` line and returns at once.
    func send(_ line: LaterChanges) {
        condition.withLock {
            guard !isClosed else { return }
            items.append(.later(line))
            makeRoom()
            startWriting()
        }
    }

    /// Sends a response, returning once it is written; false when it wasn't. One at a time.
    func respond(_ response: Data) -> Bool {
        condition.withLock {
            guard !isClosed else { return false }
            items.append(.response(response))
            isAnswering = true
            startWriting()
            while !isClosed, isAnswering { condition.wait() }
            return !isClosed
        }
    }

    /// Drops what waits and takes nothing more.
    func close() {
        condition.withLock {
            isClosed = true
            items = []
            condition.broadcast()
        }
    }

    /// How many lines wait to be written.
    var count: Int { condition.withLock { items.count } }

    /// Leaves out the oldest `changes` line beyond `limit`: one that isn't its request's last, if
    /// there is one, since a client waits for the last.
    private func makeRoom() {
        var waiting: [(index: Int, line: LaterChanges)] = []
        for (index, item) in items.enumerated() {
            if case .later(let line) = item { waiting.append((index, line)) }
        }
        guard waiting.count > Self.limit else { return }
        let oldest = waiting.first { !$0.line.done } ?? waiting[0]
        items.remove(at: oldest.index)
        if !oldest.line.done { leftOut[oldest.line.request] = Self.adding(oldest.line, to: leftOut[oldest.line.request]) }
    }

    /// A line for what `line` and those left out before it held.
    private static func adding(_ line: LaterChanges, to earlier: LaterChanges?) -> LaterChanges {
        var sum = earlier ?? LaterChanges(request: line.request, milliseconds: line.milliseconds)
        sum.moreChanges += line.changes.count + line.moreChanges
        sum.notices += line.notices
        sum.focus = line.focus ?? sum.focus
        return sum
    }

    private func startWriting() {
        guard !isWriting else { return }
        isWriting = true
        let thread = Thread { [self] in writeAll() }
        thread.name = "otto.outbox"
        thread.start()
    }

    /// Writes until nothing waits.
    private func writeAll() {
        while let (line, isResponse) = next() {
            guard write(line) else { return close() }
            if isResponse { answered() }
        }
    }

    /// The next line to write and whether it is a response, or nil when none waits, which ends the
    /// writing.
    private func next() -> (line: Data, isResponse: Bool)? {
        condition.withLock {
            while !items.isEmpty {
                let item = items.removeFirst()
                if case .response(let data) = item { return (data, true) }
                if case .later(let line) = item, let data = data(of: line) { return (data, false) }
            }
            isWriting = false
            return nil
        }
    }

    private func answered() {
        condition.withLock {
            isAnswering = false
            condition.broadcast()
        }
    }

    /// A line as it goes out, with what the lines left out before it held.
    private func data(of line: LaterChanges) -> Data? {
        var line = line
        if let missed = leftOut.removeValue(forKey: line.request) {
            line.moreChanges += missed.moreChanges
            line.notices = missed.notices + line.notices
            line.focus = line.focus ?? missed.focus
        }
        guard let params = try? JSONValue(encoding: line) else { return nil }
        return try? HarnessJSON.encoder.encode(RPCNotification(method: LaterChanges.method, params: params))
    }
}
