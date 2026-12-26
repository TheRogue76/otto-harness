import Foundation
import HarnessProtocol

/// What `set-value`'s text means for the controls that aren't edited as text.
package enum ControlValue {
    /// Roles that are on or off.
    package static let switchRoles: Set<String> = ["AXCheckBox", "AXRadioButton"]
    /// Roles whose value is a number.
    package static let numberRoles: Set<String> = ["AXSlider", "AXIncrementor", "AXValueIndicator"]
    /// Roles whose value is one of the items of a menu.
    package static let menuRoles: Set<String> = ["AXPopUpButton", "AXMenuButton"]

    /// Whether `text` asks for on or off; nil for anything else.
    package static func isOn(_ text: String) -> Bool? {
        switch text.trimmingCharacters(in: .whitespaces).lowercased() {
        case "1", "on", "true", "yes", "checked": true
        case "0", "off", "false", "no", "unchecked": false
        default: nil
        }
    }

    /// Whether `text` asks a switch called `name` to be on, or the error that it asks for neither.
    package static func isOn(_ text: String, for name: String) throws -> Bool {
        guard let on = isOn(text) else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "\(name) takes on or off, not “\(SetValue.shortened(text))”.")
        }
        return on
    }

    /// The number `text` is, for a control called `name`; an error when it isn't a finite one.
    package static func number(_ text: String, for name: String) throws -> Double {
        guard let number = Double(text.trimmingCharacters(in: .whitespaces)), number.isFinite else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "\(name) takes a number, and “\(SetValue.shortened(text))” isn't one.")
        }
        return number
    }

    /// The number a control's value shows, with a percent sign after it or not; nil when it shows
    /// none.
    package static func shownNumber(_ value: String?) -> Double? {
        guard var text = value?.trimmingCharacters(in: .whitespaces) else { return nil }
        if text.hasSuffix("%") { text = text.dropLast().trimmingCharacters(in: .whitespaces) }
        return Double(text).flatMap { $0.isFinite ? $0 : nil }
    }

    /// The error for a radio button called `name` that is on and was asked to be off.
    package static func radioStaysOn(_ name: String) -> RPCError {
        RPCError(code: RPCErrorCode.failed, message: "\(name) is one of a group, and goes off only when another of them is chosen; press that one. It now holds “on”.")
    }
}
