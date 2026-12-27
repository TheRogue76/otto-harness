import Foundation
import HarnessProtocol

/// A kind of step the user can have Otto ask about first.
public enum AskKind: String, CaseIterable, Sendable, Codable {
    case send, delete, pay, signIn
}

/// Which steps the user is asked about before they are done; none until they say so.
public struct AskRules: Equatable, Sendable {
    /// How much is asked about.
    public enum Mode: String, CaseIterable, Sendable {
        case nothing, chosen, everything
    }

    public var mode: Mode
    /// The kinds asked about when the mode is `chosen`.
    public var kinds: Set<AskKind>

    public init(mode: Mode = .nothing, kinds: Set<AskKind> = Set(AskKind.allCases)) {
        (self.mode, self.kinds) = (mode, kinds)
    }

    /// Whether the user is asked before `step`.
    public func asks(about step: AskedStep) -> Bool {
        switch mode {
        case .nothing: false
        case .chosen: step.kind.map(kinds.contains) ?? false
        case .everything: step.changesSomething
        }
    }
}

/// A step about to be done, as far as it matters for asking.
public struct AskedStep: Equatable, Sendable {
    /// What is done.
    public enum Action: Equatable, Sendable {
        case press, menu, quitForced
        /// Text put into a field.
        case text(String)
        case key(String)
        /// Anything else that changes something, as the question for it.
        case other(String)
        /// What changes nothing, such as a scroll.
        case look
    }

    public var action: Action
    /// The name of the control, the field or the menu item.
    public var label: String
    public var isSecure: Bool
    public var app: AppRef

    public init(_ action: Action, label: String = "", isSecure: Bool = false, app: AppRef) {
        (self.action, self.label, self.isSecure, self.app) = (action, label, isSecure, app)
    }

    public var changesSomething: Bool { action != .look }

    /// Apps in which Return sends what is in the field.
    private static let chats: Set = [
        "com.apple.MobileSMS", "com.tinyspeck.slackmacgap", "com.hnc.Discord", "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram", "org.telegram.desktop",
        "com.microsoft.teams2", "org.whispersystems.signal-desktop", "com.facebook.archon",
    ]
    private static let mails: Set = ["com.apple.mail", "com.microsoft.Outlook", "com.readdle.SparkDesktop"]

    /// The words a control's name starts with when pressing it is of a kind.
    private static let starts: [(AskKind, [String])] = [
        (.send, ["send", "post", "publish", "submit", "tweet", "share now"]),
        (.delete, [
            "delete", "remove", "erase", "discard", "trash", "empty trash", "empty bin", "move to trash", "move to bin", "clear history", "clear all", "don't save", "dont save",
            "permanently delete",
        ]),
        (.pay, [
            "pay", "buy", "purchase", "place order", "place your order", "order now", "checkout", "check out", "subscribe", "donate", "confirm and pay", "complete purchase",
            "complete order", "book now", "send money", "transfer",
        ]),
        (.signIn, ["sign in", "signin", "log in", "login", "continue with google", "continue with apple", "continue with microsoft", "continue with facebook"]),
    ]

    /// The kind of step it is, by the control's name in English, the key and the app; nil for one of
    /// no kind.
    public var kind: AskKind? {
        let id = app.bundleIdentifier ?? ""
        switch action {
        case .look, .other: return nil
        case .quitForced: return .delete
        case .text(let text):
            if isSecure { return .signIn }
            return Self.chats.contains(id) && text.contains(where: \.isNewline) ? .send : nil
        case .key(let keys):
            let parts = Set(keys.lowercased().split(separator: "+").map(String.init))
            let isReturn = !parts.isDisjoint(with: ["return", "enter"]), isDelete = !parts.isDisjoint(with: ["delete", "backspace", "forward_delete"])
            let holdsCommand = !parts.isDisjoint(with: ["cmd", "command"])
            if isReturn, isSecure { return .signIn }
            if isReturn, Self.chats.contains(id) || (holdsCommand && Self.mails.contains(id)) { return .send }
            if holdsCommand, parts.contains("shift"), parts.contains("d"), id == "com.apple.mail" { return .send }
            if isDelete, (holdsCommand && id == "com.apple.finder") || (Self.mails.contains(id) && label.isEmpty) { return .delete }
            return nil
        case .press, .menu:
            let words = label.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.joined(separator: " ")
            let found = Self.starts.flatMap { kind, starts in starts.filter { words == $0 || words.hasPrefix($0 + " ") }.map { (kind, $0.count) } }
            return found.max { $0.1 < $1.1 }?.0
        }
    }

    /// The question for the user.
    public var question: String {
        let name = app.name
        switch action {
        case .press: return label.isEmpty ? "Click in \(name)?" : "Press “\(label)” in \(name)?"
        case .menu: return "Choose “\(label)” in \(name)'s menus?"
        case .quitForced: return "Quit \(name) without saving?"
        case .text: return isSecure ? "Fill in the password in \(name)?" : "Type into \(label.isEmpty ? name : "“\(label)” in \(name)")?"
        case .key(let keys): return "Press \(keys) in \(name)?"
        case .other(let question): return question
        case .look: return "Go on in \(name)?"
        }
    }

    /// What the text to type is, for the user to see before it goes out; nil for a password.
    public var detail: String? {
        guard case .text(let text) = action, !isSecure else { return nil }
        return String(text.prefix(300))
    }
}

/// What the user answered.
public enum AskAnswer: Sendable {
    case yes, no, unanswered
}

extension ActionContext {
    /// Asks the user before `step` when their rules say so; throws when they say no or don't answer.
    public func ask(before step: AskedStep) async throws {
        guard let asking else { return }
        switch await asking(step) {
        case .yes: try await throwIfStopped()
        case .no:
            throw RPCError(code: RPCErrorCode.declined, message: "The user was asked “\(step.question)” and said no, so it wasn't done. Don't do the same another way.")
        case .unanswered:
            throw RPCError(code: RPCErrorCode.declined, message: "The user was asked “\(step.question)” and didn't answer, so it wasn't done. Ask them before trying again.")
        }
    }
}
