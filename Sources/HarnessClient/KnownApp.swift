import Foundation

/// An app on this computer, as the talk bar finds it by what people call it.
public struct KnownApp: Equatable, Sendable, Hashable {
    /// The name shown to the user, such as Google Chrome.
    public var name: String
    /// What the helper knows it by: its bundle ID, or its path where it has none.
    public var id: String
    public var isRunning: Bool

    public init(name: String, id: String, isRunning: Bool = false) {
        (self.name, self.id, self.isRunning) = (name, id, isRunning)
    }

    /// The apps of `apps` that `said` may mean, the closest first: those called that, those with its
    /// words in their name, as Chrome is in Google Chrome, and those it shortens, as VS Code does
    /// Visual Studio Code. When none has them, the one name that differs by a slip of a letter.
    /// With `allowsSlips` off that last one is left out, for a word that may not be whole yet.
    public static func matching(_ said: String, in apps: [KnownApp], allowsSlips: Bool = true) -> [KnownApp] {
        let wanted = words(said)
        guard !wanted.isEmpty else { return [] }
        let found = matching(wanted, in: apps, allowsSlips: allowsSlips)
        let bare = wanted.filter { !around.contains($0) }
        guard found.isEmpty, !bare.isEmpty, bare.count < wanted.count else { return found }
        return matching(bare, in: apps, allowsSlips: allowsSlips)
    }

    /// Words people put around an app's name, as in “the Claude desktop app”.
    private static let around: Set<String> = ["the", "my", "this", "that", "app", "application", "desktop", "program", "window"]

    private static func matching(_ wanted: [String], in apps: [KnownApp], allowsSlips: Bool) -> [KnownApp] {
        let joined = wanted.joined()
        let found = apps.compactMap { app -> (app: KnownApp, rank: Int)? in
            let has = words(app.name)
            if has.joined() == joined { return (app, 0) }
            if holds(has, wanted) { return (app, has.count) }
            return shortened(has).contains(joined) ? (app, has.count + 10) : nil
        }
        if found.isEmpty {
            guard allowsSlips else { return [] }
            let near = apps.filter { isSlip(words($0.name).joined(), joined) }
            return near.count == 1 ? near : []
        }
        return found.sorted { ($0.rank, $0.app.name) < ($1.rank, $1.app.name) }.map(\.app)
    }

    /// The one of `apps` that `answer` picks, as said in reply to which of them: its number or place,
    /// its name, or the words that only it has; “the normal one” is the one the others' names start
    /// with. Nil when it picks none or several, and with `mayGoOn`, for an answer still being said, when
    /// more words could make it another.
    public static func picked(by answer: String, from apps: [KnownApp], mayGoOn: Bool = false) -> KnownApp? {
        guard let app = picked(answer, apps) else { return nil }
        let isStart = apps.contains { $0 != app && words($0.name).starts(with: words(app.name)) } && words(answer).last == words(app.name).last
        return mayGoOn && isStart ? nil : app
    }

    private static func picked(_ answer: String, _ apps: [KnownApp]) -> KnownApp? {
        var said = words(answer).filter { !["the", "one", "please", "um", "uh", "number", "app", "open", "version", "i", "want", "mean"].contains($0) }
        if said.isEmpty, words(answer).contains("one") { said = ["1"] }
        guard !said.isEmpty else { return nil }
        let places = [
            "1": 0, "first": 0, "2": 1, "two": 1, "second": 1, "3": 2, "three": 2, "third": 2, "4": 3, "four": 3, "fourth": 3, "5": 4, "five": 4, "fifth": 4,
            "last": apps.count - 1,
        ]
        if said.count == 1, let place = places[said[0]] { return apps.indices.contains(place) ? apps[place] : nil }
        if let exact = apps.first(where: { words($0.name).joined() == said.joined() }) { return exact }
        if said.count == 1, ["normal", "regular", "plain", "original", "usual"].contains(said[0]) {
            let plain = apps.filter { app in apps.allSatisfy { words($0.name).starts(with: words(app.name)) } }
            return plain.count == 1 ? plain[0] : nil
        }
        let holding = apps.filter { app in Set(said).isSubset(of: words(app.name)) }
        return holding.count == 1 ? holding[0] : nil
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Whether `wanted` are words of `has` that follow one another.
    private static func holds(_ has: [String], _ wanted: [String]) -> Bool {
        guard wanted.count <= has.count else { return false }
        return (0...(has.count - wanted.count)).contains { Array(has[$0..<($0 + wanted.count)]) == wanted }
    }

    /// A name with its first words down to their first letters, as in VS Code and VSC.
    private static func shortened(_ has: [String]) -> [String] {
        guard has.count > 1 else { return [] }
        return (2...has.count).map { count in has.prefix(count).compactMap(\.first).map(String.init).joined() + has.dropFirst(count).joined() }.filter { $0.count > 1 }
    }

    /// Whether two names of five letters or more differ by one letter missing, added or changed.
    private static func isSlip(_ one: String, _ other: String) -> Bool {
        guard min(one.count, other.count) > 4 else { return false }
        let start = zip(one, other).prefix { $0 == $1 }.count
        let (rest, otherRest) = (one.dropFirst(start), other.dropFirst(start))
        return rest.dropFirst() == otherRest.dropFirst() || rest.dropFirst() == otherRest || rest == otherRest.dropFirst()
    }
}
