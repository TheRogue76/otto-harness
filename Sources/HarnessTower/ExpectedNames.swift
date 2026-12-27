import Foundation
import HarnessClient

/// What may come up in a request, which an engine then hears better: Otto's own commands, the apps on this
/// computer and what can be pressed in the window in front.
enum ExpectedNames {
    /// More of them make each less likely to help.
    static let most = 50

    /// The beginnings of requests worth telling an engine, written as it writes them. Only ones that do no harm
    /// where they are heard by mistake: none that closes, goes back or undoes.
    static let commands = ["Scroll up", "Scroll down", "Next tab", "New tab", "Open", "Press", "Switch to"]

    /// Those worth telling an engine: the commands, the app in front, the running ones, then the labels, then
    /// the other apps.
    static func picked(apps: [KnownApp], front: String?, labels: [String]) -> [String] {
        let running = apps.filter { $0.isRunning }.map(\.name)
        let others = apps.filter { !$0.isRunning }.map(\.name)
        var (names, seen) = (commands, Set(commands.map { $0.lowercased() }))
        for name in [front].compactMap({ $0 }) + running + labels + others {
            guard names.count < most, let name = cleaned(name), seen.insert(name.lowercased()).inserted else { continue }
            names.append(name)
        }
        return names
    }

    /// A name in the characters an engine knows; nil for one that is too long or says nothing. One the engine
    /// can't spell would make it leave out all the others too.
    static func cleaned(_ name: String) -> String? {
        let plain = name.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US")).replacingOccurrences(of: "’", with: "'")
        let trimmed = plain.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,:;!?…()\"“”")) }.filter { !$0.isEmpty }
        let letters = trimmed.joined().filter { $0.isASCII && $0.isLetter }.count
        guard (1...4).contains(trimmed.count), letters > 1, trimmed.joined().allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "'-.".contains($0)) }) else { return nil }
        return trimmed.joined(separator: " ")
    }
}
