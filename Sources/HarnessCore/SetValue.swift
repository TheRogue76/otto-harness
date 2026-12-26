import Foundation
import HarnessProtocol

/// Whether an element took the value `set-value` gave it, judged from the value it holds afterwards.
package enum SetValue {
    package enum Outcome: Equatable {
        /// It holds what was asked.
        case took
        /// It holds what was asked, written another way: `123-45` for `12345`.
        case reformatted(String)
        /// It holds something else that can't be told to be what was asked.
        case changed(String)
        /// It holds what it held before, or was emptied, instead of what was asked.
        case refused(String)
        /// Its value can't be read.
        case unread
    }

    /// What became of setting `asked` on an element that held `before` and holds `now`.
    package static func outcome(asked: String, before: String?, now: String?) -> Outcome {
        guard let now else { return .unread }
        if matches(now, asked) { return .took }
        if trimmed(now).isEmpty { return .refused(now) }
        if now == before { return isSameContent(now, asked, ignoringCase: false) ? .reformatted(now) : .refused(now) }
        return isSameContent(now, asked) ? .reformatted(now) : .changed(now)
    }

    /// Whether `held` is provably `asked` written another way: the same number, or the same text
    /// but for whitespace, punctuation and, with `ignoringCase`, case. A number with a sign or
    /// decimals is only the same as a number.
    package static func isSameContent(_ held: String, _ asked: String, ignoringCase: Bool = true) -> Bool {
        if let right = number(asked) ?? formattedNumber(asked) {
            if let left = formattedNumber(held) { return isClose(left, right) }
            guard trimmed(asked).allSatisfy(\.isNumber) else { return false }
        }
        let left = content(held, ignoringCase: ignoringCase)
        return !left.isEmpty && left == content(asked, ignoringCase: ignoringCase)
    }

    /// What a set did, for `performed`: the element and the value, or the element alone for a
    /// password field, and what it holds when that is written another way or is something else.
    package static func performed(name: String, value: String, isSecure: Bool, outcome: Outcome? = nil) -> String {
        guard !isSecure else { return "set \(name)" }
        let done = "set \(name) to “\(value)”"
        switch outcome {
        case .reformatted(let held)?, .changed(let held)?: return done + HeldValue.addition(shortened(held))
        default: return done
        }
    }

    /// The notice for an element with this role that took a value and then went back to `held`,
    /// with what to try instead.
    package static func reverted(to held: String, role: String) -> Notice {
        let shown = shown(held, role: role)
        let back = trimmed(shown).isEmpty ? "was empty again" : "held “\(shortened(shown))” again"
        return Notice(kind: revertedKind, message: "The element took the value, then \(back). \(advice(for: role))")
    }

    /// `held` as a person would say it: `on` or `off` for a switch.
    private static func shown(_ held: String, role: String) -> String {
        ControlValue.switchRoles.contains(role) ? ["0": "off", "1": "on"][held] ?? held : held
    }

    /// The kind of the `reverted` notice.
    package static let revertedKind = "valueReverted"

    /// Whether `held` is what was asked, leaving out surrounding whitespace, the kind of line
    /// break, and how a number is written (`0.8` for `0.80`); leading zeros count, as in a code.
    package static func matches(_ held: String, _ asked: String) -> Bool {
        let held = trimmed(held)
        let asked = trimmed(asked)
        if held == asked { return true }
        guard let left = number(held), let right = number(asked) else { return false }
        return isClose(left, right)
    }

    /// The error for an element called `name` that holds `held` instead of the value asked for.
    package static func failure(name: String, role: String, held: String) -> RPCError {
        let shown = shown(held, role: role)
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

    /// What to try on an element with this role that doesn't keep the value it was given.
    package static func advice(for role: String) -> String {
        switch role {
        case "AXCheckBox", "AXRadioButton": "`press` or `click` it to change it."
        case "AXPopUpButton", "AXMenuButton": "`select` it with the option to choose, or `press` it and then the item in its menu."
        case "AXComboBox": "`select` it with the option to choose, or `focus` it and `type`."
        case "AXSlider": "It may have no such value; if it has, `drag` its knob."
        case "AXIncrementor": "It may have no such value; if it has, `focus` it and `type`, or `press` its arrows."
        default: "`focus` it and `type` instead."
        }
    }

    private static func trimmed(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether two numbers are the same but for rounding.
    package static func isClose(_ left: Double, _ right: Double) -> Bool {
        abs(left - right) <= max(abs(left), abs(right)) * 1e-6
    }

    /// `text` without whitespace, punctuation and invisible characters.
    private static func content(_ text: String, ignoringCase: Bool) -> String {
        let kept = text.precomposedStringWithCanonicalMapping.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation,
                 .otherPunctuation, .spaceSeparator, .lineSeparator, .paragraphSeparator, .control, .format: false
            default: true
            }
        }
        let content = String(String.UnicodeScalarView(kept))
        return ignoringCase ? content.lowercased() : content
    }

    /// The number `text` shows, with thousands separators, a decimal comma where no other reading
    /// is possible, or a currency sign around it.
    private static func formattedNumber(_ text: String) -> Double? {
        let bare = String(String.UnicodeScalarView(trimmed(text).unicodeScalars.filter { $0.properties.generalCategory != .currencySymbol }))
        let plain = trimmed(bare).replacingOccurrences(of: "\u{2212}", with: "-")
        if let number = number(plain) { return number }
        for (group, decimal) in [(",", "."), ("[. \u{a0}\u{202f}'’]", ",")] {
            let point = decimal == "." ? "\\." : decimal
            guard plain.range(of: "^[+-]?(0|[1-9][0-9]{0,2})(\(group)[0-9]{3})*(\(point)[0-9]+)?$", options: .regularExpression) != nil else { continue }
            let digits = plain.replacingOccurrences(of: group, with: "", options: .regularExpression)
            return Double(digits.replacingOccurrences(of: decimal, with: ".")).flatMap { $0.isFinite ? $0 : nil }
        }
        return nil
    }

    /// The number `text` is, written with digits, a sign, a decimal point and an exponent only.
    private static func number(_ text: String) -> Double? {
        guard text.range(of: #"^[+-]?(0|[1-9][0-9]*)?(\.[0-9]*)?([eE][+-]?[0-9]+)?$"#, options: .regularExpression) != nil,
              let number = Double(text), number.isFinite else { return nil }
        return number
    }
}
