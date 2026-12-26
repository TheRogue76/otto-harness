import Foundation
import HarnessProtocol

/// Whether an element took the value `set-value` gave it, judged from the value it holds afterwards.
package enum SetValue {
    package enum Outcome: Equatable {
        /// It holds what was asked.
        case took
        /// It holds something else than before and than what was asked.
        case rewritten(String)
        /// It holds what it held before, or was emptied, instead of what was asked.
        case refused(String)
        /// Its value can't be read.
        case unread
    }

    /// What became of setting `asked` on an element that held `before` and holds `now`.
    package static func outcome(asked: String, before: String?, now: String?) -> Outcome {
        guard let now else { return .unread }
        if matches(now, asked) { return .took }
        if now == before || trimmed(now).isEmpty { return .refused(now) }
        return .rewritten(now)
    }

    /// Whether `held` is what was asked, leaving out surrounding whitespace, the kind of line
    /// break, and how a number is written (`0.8` for `0.80`); leading zeros count, as in a code.
    package static func matches(_ held: String, _ asked: String) -> Bool {
        let held = trimmed(held)
        let asked = trimmed(asked)
        if held == asked { return true }
        guard let left = number(held), let right = number(asked) else { return false }
        return abs(left - right) <= max(abs(left), abs(right)) * 1e-6
    }

    /// The error for an element called `name` that holds `held` instead of the value asked for.
    package static func failure(name: String, role: String, held: String) -> RPCError {
        let isSwitch = ["AXCheckBox", "AXRadioButton"].contains(role)
        let shown = isSwitch ? ["0": "off", "1": "on"][held] ?? held : held
        let state = trimmed(shown).isEmpty ? "nothing" : "“\(shortened(shown))”"
        return RPCError(code: RPCErrorCode.failed, message: "\(name) didn't take the value. \(advice(for: role))\(heldMarker)\(state).")
    }

    /// `message` without what a `failure` in it says the element holds.
    package static func withoutHeldValue(_ message: String) -> String {
        guard let marker = message.range(of: heldMarker) else { return message }
        return String(message[..<marker.lowerBound])
    }

    /// `text` cut to 60 characters.
    package static func shortened(_ text: String) -> String {
        text.count > 60 ? String(text.prefix(60)) + "…" : text
    }

    private static let heldMarker = " It now holds "

    private static func advice(for role: String) -> String {
        switch role {
        case "AXCheckBox", "AXRadioButton": "`press` it to change it."
        case "AXPopUpButton", "AXMenuButton": "`press` it and choose from its menu."
        case "AXComboBox": "`press` it and choose from its list, or `type` into it."
        case "AXSlider": "Use `increment` or `decrement`, or drag it."
        case "AXIncrementor": "Use `increment` or `decrement`, or `focus` it and `type`."
        default: "`focus` it and `type` instead."
        }
    }

    private static func trimmed(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func number(_ text: String) -> Double? {
        guard text.range(of: #"^[+-]?(0|[1-9][0-9]*)?(\.[0-9]*)?([eE][+-]?[0-9]+)?$"#, options: .regularExpression) != nil,
              let number = Double(text), number.isFinite else { return nil }
        return number
    }
}
