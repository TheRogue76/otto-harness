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
    /// What to call the element when it has no label, such as its role and identifier.
    public var name: String
    public var isSecure: Bool
    public var app: AppRef
    /// What an app on Linux goes by, in lower case: its desktop entry, its windows and its program.
    /// Empty for an app of a Mac or an Android device.
    public var linuxNames: Set<String>

    public init(_ action: Action, label: String = "", name: String = "", isSecure: Bool = false, app: AppRef, linuxNames: Set<String> = []) {
        (self.action, self.label, self.name, self.isSecure, self.app, self.linuxNames) = (action, label, name, isSecure, app, linuxNames)
    }

    /// The element as the user is told of it; nil when there is nothing to call it.
    private var element: String? { label.isEmpty ? (name.isEmpty ? nil : name) : "“\(label)”" }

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

    /// The keys of a shortcut by one name each, however they are written: “⇧↩”, “shift return” and
    /// “shift+enter” are all shift and return.
    static func parts(of keys: String) -> Set<String> {
        guard let chord = try? KeyChord.parse(keys) else { return Set(keys.lowercased().split(separator: "+").map(String.init)) }
        let held: [(KeyModifiers, String)] = [(.command, "cmd"), (.shift, "shift"), (.option, "opt"), (.control, "ctrl")]
        let key = switch chord.key {
        case .named(.forwardDelete): "forward_delete"
        case .named(let name): name.rawValue.lowercased()
        case .character(let character): String(character)
        }
        return Set(held.filter { chord.modifiers.contains($0.0) }.map(\.1) + [key])
    }

    /// The kind of step it is, by the control's name in English, the key and the app; nil for one of
    /// no kind.
    public var kind: AskKind? {
        let id = app.bundleIdentifier ?? ""
        let isLinux = !linuxNames.isEmpty
        let isChat = isLinux ? !linuxNames.isDisjoint(with: KnownLinuxApps.chats) : Self.chats.contains(id)
        let isMail = isLinux ? !linuxNames.isDisjoint(with: KnownLinuxApps.mails) : Self.mails.contains(id)
        switch action {
        case .look, .other: return nil
        case .quitForced: return .delete
        case .text(let text):
            if isSecure { return .signIn }
            return isChat && text.contains(where: \.isNewline) ? .send : nil
        case .key(let keys):
            let parts = Self.parts(of: keys)
            let isReturn = !parts.isDisjoint(with: ["return", "enter"]), isDelete = !parts.isDisjoint(with: ["delete", "backspace", "forward_delete"])
            let holdsCommand = !parts.isDisjoint(with: isLinux ? ["cmd", "command", "ctrl", "control", "⌘", "⌃"] : ["cmd", "command"])
            if isReturn, isSecure { return .signIn }
            if isReturn, isChat || (holdsCommand && isMail) { return .send }
            if holdsCommand, parts.contains("shift"), parts.contains("d"), id == "com.apple.mail" { return .send }
            if isLinux, isDelete, !linuxNames.isDisjoint(with: KnownLinuxApps.fileManagers) || (isMail && label.isEmpty) { return .delete }
            if isDelete, (holdsCommand && id == "com.apple.finder") || (isMail && label.isEmpty) { return .delete }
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
        case .press: return element.map { "Press \($0) in \(name)?" } ?? "Click in \(name)?"
        case .menu: return "Choose “\(label)” in \(name)'s menus?"
        case .quitForced: return "Quit \(name) without saving?"
        case .text: return isSecure ? "Fill in the password in \(name)?" : "Type into \(element.map { "\($0) in \(name)" } ?? name)?"
        case .key(let keys): return "Press \(keys) in \(name)?"
        case .other(let question): return question
        case .look: return "Go on in \(name)?"
        }
    }

    /// What it would do, for a dry run: “press “Save” in Notes”.
    public var intent: String {
        switch action {
        case .look: return element.map { "go to \($0) in \(app.name)" } ?? "move what shows in \(app.name)"
        case .text(let text) where !isSecure: return "type “\(text.prefix(60))” into \(element.map { "\($0) in \(app.name)" } ?? app.name)"
        default:
            let asked = question.hasSuffix("?") ? String(question.dropLast()) : question
            return asked.prefix(1).lowercased() + asked.dropFirst()
        }
    }

    /// What the text to type is, for the user to see before it goes out; nil for a password.
    public var detail: String? {
        guard case .text(let text) = action, !isSecure else { return nil }
        return String(text.prefix(300))
    }
}

/// What the user answered.
public enum AskAnswer: Equatable, Sendable {
    case yes, no, unanswered
    /// Yes, but what it was about had changed by then.
    case outdated
    /// The question couldn't be shown, with why.
    case unavailable(String)
}

/// What ends an action in a dry run, once what it would do is known.
public struct DryRunStop: Error, CustomStringConvertible {
    public var step: AskedStep
    /// How the result of a dry run says it was done.
    public static let route = "dry run"

    public var description: String { "Dry run: this would \(step.intent). Nothing was done." }

    /// What `action` gives, or for a dry run a result that says what it would do.
    public static func result(of action: () async throws -> ActionResult) async throws -> ActionResult {
        do {
            return try await action()
        } catch let stop as DryRunStop {
            let notice = Notice(kind: "dryRun", message: stop.description)
            return ActionResult(app: stop.step.app, window: nil, element: nil, performed: "would \(stop.step.intent)", via: route, notices: [notice])
        }
    }

    /// What `action` gives; for a dry run it fails, saying what it would do, since what follows it
    /// can't be told.
    @discardableResult public static func refusal<T>(of action: () async throws -> T) async throws -> T {
        do {
            return try await action()
        } catch let stop as DryRunStop {
            throw RPCError(code: RPCErrorCode.failed, message: stop.description + " What comes after it can't be told.")
        }
    }
}

extension ActionContext {
    /// Ends the action here in a dry run. Otherwise asks the user before `step` when their rules say
    /// so; throws when they say no or don't answer. Returns whether that took a while, so that what the
    /// step is about has to be looked at again.
    @discardableResult public func ask(before step: AskedStep) async throws -> Bool {
        if isDryRun { throw DryRunStop(step: step) }
        guard let asking else { return false }
        let begun = ContinuousClock.now
        switch await asking(step) {
        case .yes:
            try await throwIfStopped()
            return ContinuousClock.now - begun > .milliseconds(200)
        case .no:
            throw RPCError(code: RPCErrorCode.declined, message: "The user was asked “\(step.question)” and said no, so it wasn't done. Don't do the same another way.")
        case .unanswered:
            throw RPCError(code: RPCErrorCode.declined, message: "The user was asked “\(step.question)” and didn't answer, so it wasn't done. Ask them before trying again.")
        case .outdated: throw Self.outdated(step)
        case .unavailable(let reason):
            throw RPCError(code: RPCErrorCode.declined, message: "The user wants to be asked “\(step.question)” first, and that couldn't be done: \(reason) So it wasn't done. Tell them, and don't do the same another way.")
        }
    }

    /// The error for a step the user said yes to when what it was about has changed since.
    public static func outdated(_ step: AskedStep) -> RPCError {
        RPCError(code: RPCErrorCode.failed, message: "The user said yes to “\(step.question)”, but what it was about had changed by then, so it wasn't done. Look again.")
    }

    /// The same action once the user has been asked, for looking again without asking twice.
    public var answered: ActionContext {
        var context = self
        context.asking = nil
        return context
    }
}
