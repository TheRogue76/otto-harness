import Foundation
import HarnessProtocol

/// Which of a control's options a caller means by its name, and what to say when none is.
package enum OptionChoice {
    package enum Found: Equatable {
        /// The option at this position.
        case one(Int)
        /// No option is called that.
        case none
        /// These differ only in case from what was asked, and none is written the same.
        case several([Int])
    }

    /// The option of `options` called `wanted`: the first with exactly that label, else the only
    /// one that differs from it in case alone. Spaces at the ends don't count.
    package static func find(_ wanted: String, in options: [String]) -> Found {
        let wanted = trimmed(wanted)
        if let exact = options.firstIndex(where: { trimmed($0) == wanted }) { return .one(exact) }
        let alike = options.indices.filter { trimmed(options[$0]).caseInsensitiveCompare(wanted) == .orderedSame }
        switch alike.count {
        case 0: return .none
        case 1: return .one(alike[0])
        default: return .several(alike)
        }
    }

    /// The error for an element called `name` with no option called `wanted`, with those it has.
    package static func missing(_ wanted: String, in options: [String], of name: String) -> RPCError {
        let has = options.isEmpty ? "it shows no options" : "it has \(listed(options))"
        return RPCError(code: RPCErrorCode.notFound, message: "\(name) has no option “\(SetValue.shortened(wanted))”; \(has).")
    }

    /// The error for an element called `name` several of whose options differ from `wanted` in
    /// case alone.
    package static func ambiguous(_ wanted: String, _ alike: [String], of name: String) -> RPCError {
        RPCError(code: RPCErrorCode.ambiguous, message: "\(name) has several options like “\(SetValue.shortened(wanted))”: \(listed(alike)). Write one exactly as it is.")
    }

    /// Most characters of options an error lists.
    private static let listLimit = 220

    /// The options in order, each cut to 60 characters, as many as fit and how many more.
    package static func listed(_ options: [String]) -> String {
        var shown: [String] = []
        var length = 0
        for option in options {
            let quoted = "“\(SetValue.shortened(trimmed(option)))”"
            length += quoted.count + 2
            if !shown.isEmpty, length > listLimit { break }
            shown.append(quoted)
        }
        let more = options.count - shown.count
        return shown.joined(separator: ", ") + (more > 0 ? " and \(more) more" : "")
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
