import Foundation
import Synchronization

/// All that was said, done and answered since Otto was started, the oldest first: by the user, by Otto alone and by
/// what does the thinking, which all go by it.
public final class TalkHistory: Sendable {
    private struct Entry {
        var number: Int
        var at: Date
        var text: String
        /// Whether the thinker left it there to hear more.
        var awaitsMore = false
    }

    private struct Kept {
        var entries: [Entry] = []
        var next = 0
    }

    private let kept = Mutex(Kept())

    /// How many of the newest a thinker is told, and how many characters of them.
    static let mostTold = 300
    static let mostCharacters = 40_000
    /// How many older ones are given for words that are looked for.
    static let mostFound = 30
    /// How many are kept.
    static let mostKept = 50_000
    /// How much is kept of what was said, and of what a step answered.
    private static let mostOfWords = 4_000
    private static let mostOfReply = 300

    public init() {}

    /// Keeps what the user said, with the app that was in front, and gives its number.
    @discardableResult func said(_ words: String, in app: String?, meanwhile: Bool = false) -> Int {
        add("The user said\(meanwhile ? " while you were at it" : "")\(app.map { ", with \($0) in front" } ?? ""): “\(words.prefix(Self.mostOfWords))”")
    }

    /// Keeps a step Otto did without a thinker.
    func ottoDid(_ line: String, in app: String?, reply: String) {
        add("Otto did by itself\(Self.place(app)): \(Self.step(line, reply))")
    }

    /// Keeps a step the thinker had done.
    func did(_ line: String, in app: String?, reply: String) {
        add("You did\(Self.place(app)): \(Self.step(line, reply))")
    }

    /// Keeps what the user was told by the thinker.
    func told(_ words: String) { add("You told the user: \(words.prefix(Self.mostOfWords))") }

    /// Keeps what the thinker, or Otto by itself, asked the user.
    func asked(_ question: String, by who: String = "You") { add("\(who) asked the user: \(question.prefix(Self.mostOfWords))", awaitsMore: who == "You") }

    /// Keeps that the thinker left it at waiting for more.
    func waited() { add("You waited for what the user says next.", awaitsMore: true) }

    /// Keeps that what was said wasn't meant for an app.
    func ignored() { add("You took that as not meant for you, so they are still at what came before it, such as a text they dictate.") }

    /// Keeps how a request ended that wasn't done.
    func ended(_ how: String) { add("That ended there: \(how.prefix(Self.mostOfWords))") }

    /// Whether the thinker was waiting for what has this number.
    func wasAwaited(_ number: Int) -> Bool { kept.withLock { $0.entries.last { $0.number < number }?.awaitsMore ?? false } }

    /// The newest entries before the one with this number, with the times, for a thinker; nil when there are none.
    func told(before number: Int) -> String? {
        let before = kept.withLock { $0.entries.filter { $0.number < number } }
        guard !before.isEmpty else { return nil }
        var (shown, size) = ([Entry](), 0)
        for entry in before.suffix(Self.mostTold).reversed() {
            size += entry.text.count
            guard size <= Self.mostCharacters else { break }
            shown.append(entry)
        }
        let left = before.count - shown.count
        let note = left > 0 ? "(\(left) older ones are left out; earlier <words> looks in them)\n" : ""
        return note + Self.timed(shown.reversed())
    }

    /// The newest entries that have all of `words` in them, as whole words where there are such, with the times; nil for
    /// none.
    func find(_ words: String) -> String? {
        let wanted = words.lowercased().split(whereSeparator: \.isWhitespace)
        let having = kept.withLock { $0.entries.filter { entry in
            let text = entry.text.lowercased()
            return wanted.allSatisfy(text.contains)
        } }
        let exact = having.filter { entry in Set(wanted.map(String.init)).isSubset(of: entry.text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)) }
        let found = exact.isEmpty ? having : exact
        return wanted.isEmpty || found.isEmpty ? nil : Self.timed(found.suffix(Self.mostFound))
    }

    @discardableResult private func add(_ text: String, awaitsMore: Bool = false) -> Int {
        kept.withLock { kept in
            kept.entries.append(Entry(number: kept.next, at: Date(), text: text, awaitsMore: awaitsMore))
            if kept.entries.count > Self.mostKept { kept.entries.removeFirst(Self.mostKept / 10) }
            kept.next += 1
            return kept.next - 1
        }
    }

    private static func place(_ app: String?) -> String { app.map { ", in \($0)" } ?? "" }

    private static func step(_ line: String, _ reply: String) -> String {
        "\(line.prefix(mostOfWords)) -> \(reply.count > mostOfReply ? "\(reply.prefix(mostOfReply))…" : reply)"
    }

    /// Entries with the time on a line of its own wherever it changes.
    private static func timed(_ entries: some Sequence<Entry>) -> String {
        var (lines, last) = ([String](), "")
        for entry in entries {
            let time = time(entry.at)
            if time != last { lines.append("[\(time)]") }
            last = time
            lines.append(entry.text)
        }
        return lines.joined(separator: "\n")
    }

    /// The hour and minute, with the day when it isn't today.
    private static func time(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        func two(_ part: Int?) -> String { (part ?? 0) < 10 ? "0\(part ?? 0)" : "\(part ?? 0)" }
        let day = Calendar.current.isDateInToday(date) ? "" : "\(parts.year ?? 0)-\(two(parts.month))-\(two(parts.day)) "
        return "\(day)\(two(parts.hour)):\(two(parts.minute))"
    }
}
