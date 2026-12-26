import Foundation
import HarnessProtocol

/// What a browser's address bar holds, and what is said of one whose page isn't loaded.
package enum AddressText {
    /// The notice that `held` only stands in the bar, with `how` to load it in words that follow a
    /// semicolon, and `asked`, the text put there, when the browser made more of it. Nil for an empty
    /// bar, where there is nothing to load.
    package static func notLoaded(_ held: String, asked: String? = nil, how: String) -> Notice? {
        let text = held.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let shown = text.count > longest ? text.prefix(longest) + "…" : text
        let asked = asked?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isCompleted = !asked.isEmpty && text != asked && text.hasPrefix(asked)
        let completed = isCompleted ? " (the browser completed what was put there)" : ""
        return Notice(
            kind: ActionEffect.addressKind,
            message: "“\(shown)” only stands in the address bar\(completed); \(how) launch \(address(in: isCompleted ? asked : text)) opens it in a tab."
        )
    }

    /// The most characters of a text that a notice repeats.
    private static let longest = 100

    /// `text` as an address to open: as it is, with `https://` when that is all it lacks, `http://`
    /// for one on this computer or by number, or a placeholder when it is no address.
    package static func address(in text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if LaunchMethod.isURL(text) { return text }
        let isLocal = text.range(of: #"^(localhost|\d{1,3}(\.\d{1,3}){3})(:\d+)?(/\S*)?$"#, options: .regularExpression) != nil
        if isLocal { return "http://\(text)" }
        let isHost = text.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+(:\d+)?(/\S*)?$"#, options: .regularExpression) != nil
        return isHost ? "https://\(text)" : "<url>"
    }
}
