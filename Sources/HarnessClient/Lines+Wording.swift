import Foundation
import HarnessProtocol

/// The helper's messages as lines give them: shorter for the notices that come up most, on one line,
/// and with what the user has to do when Otto isn't ready.
extension Lines {
    /// The kinds of notice the lines leave out.
    static let unwrittenNotices: Set<String> = ["notFrontmost", "outsideTree", "frontRestored", "cursor", "scaled"]

    /// The messages of the notices a line shows.
    static func messages(_ notices: [Notice]) -> [String] {
        notices.filter { !unwrittenNotices.contains($0.kind) }.map(message)
    }

    /// The lines' wording of the notices that come up most, by kind.
    static let noticeWording = [
        "editing": "nothing else in the window took it: if it should show elsewhere, key tab or key return ends the editing",
        "fieldHoldsText": "nothing else changed, but the field now holds the text",
        "fieldUnreadable": "the field's value can't be read",
        "unconfirmed": "the app didn't confirm it; it may be showing a dialog",
        "changedOutOfView": "elements out of view changed",
        "pixelsOnly": "only the window's pixels changed",
        "focusUnknown": "it isn't known what has the focus, so the keys went to the window",
        "backgroundNoEffect": "the real mouse was used",
        "backgroundOff": "the real mouse was used: background clicks are turned off",
        "partialList": "it holds a list, and only part of its items; read the list itself to read it to its end",
        "launchArgumentsIgnored": "its options weren't applied: new starts another copy with them",
    ]

    /// A notice's message in the lines' wording: wording of its own for the common kinds and for a
    /// click that skipped the background (by why), and otherwise the helper's message as `worded`
    /// gives it.
    static func message(_ notice: Notice) -> String {
        if notice.kind == "partialList", notice.message.contains("may have more") {
            return "it holds a list that may have more items; read the list itself to read it to its end"
        }
        if let wording = noticeWording[notice.kind] { return wording }
        switch notice.kind {
        case "backgroundUnconfirmed":
            let gesture = notice.message.hasPrefix("The scroll") ? "scroll" : "click"
            return "nothing visible changed after the background \(gesture); it may still have worked. If it didn't, \(gesture) real uses the real mouse"
        case "backgroundSkipped":
            guard notice.message.hasPrefix("Text fields") else { return "the real mouse was used, as sheets don't take background clicks" }
            return "the real mouse was used, as text fields don't take background clicks; set <el> <text> puts text in one without a click"
        case "offscreen":
            let count = notice.message.prefix { $0 != ";" }
            return count + "; a label still finds them"
        default:
            return worded(notice.message)
        }
    }

    /// `notices` with their messages as `worded` gives them.
    static func worded(_ notices: [Notice]) -> [Notice] {
        notices.map { Notice(kind: $0.kind, message: worded($0.message)) }
    }

    /// Whether the caller of the call being answered can be given pictures, so that a message may
    /// tell them to look at one.
    @TaskLocal static var offersPictures = true

    /// What stands in place of the advice to look at a picture for a caller who can't be given one,
    /// as patterns in the order they are looked for.
    private static let wordingWithoutPictures: [(pattern: String, words: String)] = [
        ("work from pictures: see, then click <x>,<y>", "read what is drawn with find ocr <text>, then click ocr \"<text>\""),
        ("work from pictures(?: and find ocr)?", "read what is drawn with find ocr <text>"),
        ("Check the point with see, find the target", "Find the target"),
        (" Check with see\\.", ""),
        (" or take a picture\\.", "."),
        ("; take a picture [^.]*\\.", "."),
    ]

    /// `message` as it is, or without the advice to look at a picture for a caller who can't be
    /// given one.
    static func worded(_ message: String) -> String {
        guard !offersPictures, message.contains("picture") || message.contains("with see") else { return message }
        return wordingWithoutPictures.reduce(message) { $0.replacingOccurrences(of: $1.pattern, with: $1.words, options: .regularExpression) }
    }

    /// An error as a failure says it: a helper's in the lines' words with what `adding` holds after
    /// it, what was wrong with a line as it is, and anything else by its description; when Otto
    /// isn't ready to work, what the user has to do follows.
    static func failure(of error: any Error, refLetters: String? = nil, adding: String? = nil) -> String {
        switch error {
        case let error as RPCError: failure(error, refLetters: refLetters, adding: adding ?? unready(error))
        case let error as LineProblem: flat(error.message)
        case let error as HarnessClientError: joined(failure(message: error.description), unready(error))
        default: failure(message: String(describing: error))
        }
    }

    /// What the user has to do about an error that says Otto may not work for this caller yet; nil
    /// for any other, and for one whose message says it.
    private static func unready(_ error: RPCError) -> String? {
        switch error.code {
        case RPCErrorCode.permissionMissing where !error.message.contains("doctor"):
            " Only the user can allow it; `\(HarnessProduct.commandName) doctor` says what else is missing."
        case RPCErrorCode.pairingDenied:
            " `\(HarnessProduct.commandName) doctor` says what they have allowed."
        case RPCErrorCode.stoppedByUser:
            " Only they can, from \(HarnessProduct.displayName)'s menu or with `\(HarnessProduct.commandName) resume`; `\(HarnessProduct.commandName) doctor` says whether they have."
        default: nil
        }
    }

    /// What the user has to do when the helper can't be reached; nil when the error is another.
    private static func unready(_ error: HarnessClientError) -> String? {
        switch error {
        case .helperNotFound, .launchFailed, .helperUnreachable:
            " Ask the user to run `\(HarnessProduct.commandName) doctor`, which checks how \(HarnessProduct.displayName) is set up."
        case .protocolError, .noDryRun: nil
        }
    }

    /// A failure's message as `failure` gives it, `adding` after it within `failureLimit`
    /// characters; a ref from before the helper restarted whose letters aren't `refLetters`, the
    /// letters the refs of the last listing start with, is said to be no ref here.
    static func failure(_ error: RPCError, refLetters: String?, adding: String? = nil) -> String {
        if let refLetters, let middle = error.message.range(of: RefAdvice.staleMiddle) {
            let ref = String(error.message[..<middle.lowerBound])
            if isRef(ref), Self.refLetters(ref) != refLetters {
                return "\(ref) isn't a ref here: refs start with \(refLetters) now. look lists them." + (adding ?? "")
            }
        }
        return joined(failure(message: error.message), adding)
    }

    /// A failure's message with `adding` after it, the message cut to keep both within
    /// `failureLimit` characters.
    private static func joined(_ message: String, _ adding: String?) -> String {
        guard let adding else { return message }
        guard message.count + adding.count > failureLimit else { return message + adding }
        return String(message.prefix(max(failureLimit - adding.count - 1, 0))) + "…" + adding
    }

    /// The ending of the message for real input stopped because the user moved the mouse, typed,
    /// or the app left the front.
    private static let stoppedPartway = "so the action stopped partway."

    /// What a failure that ends with `stoppedPartway` says after it.
    private static let waitAMoment = " Wait a moment before writing it again."

    /// A helper's message on one line, at most `failureLimit` characters, in the lines' wording;
    /// real input stopped by the user also says to wait a moment.
    static func failure(message: String) -> String {
        var message = worded(refMessage(message) ?? message)
        if message.hasSuffix(stoppedPartway) { message += waitAMoment }
        return flat(message)
    }

    /// A message on one line, at most `failureLimit` characters.
    static func flat(_ message: String) -> String {
        let flat = message.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }.joined(separator: " ")
        guard flat.count > failureLimit else { return flat }
        return String(flat.prefix(failureLimit - 1)) + "…"
    }

    /// The lines' wording of the helper's message for a ref that is unknown, from before the helper
    /// restarted, or gone; nil for any other message.
    static func refMessage(_ message: String) -> String? {
        func ref<S: StringProtocol>(_ text: S) -> String? {
            text.isEmpty || text.contains(where: \.isWhitespace) ? nil : String(text)
        }
        if message.hasPrefix(RefAdvice.unknownStart),
           [RefAdvice.appSource, RefAdvice.deviceSource].contains(where: { message.hasSuffix(". \($0)\(RefAdvice.ending)") }),
           let name = ref(message.dropFirst(RefAdvice.unknownStart.count).prefix { $0 != " " }),
           message.dropFirst(RefAdvice.unknownStart.count + name.count).hasPrefix(" for ") {
            return "\(RefAdvice.unknownStart)\(name): look again for the refs there are now."
        }
        if let middle = message.range(of: RefAdvice.staleMiddle), message.hasSuffix("."), let name = ref(message[..<middle.lowerBound]) {
            return "\(name) is from before the helper restarted: look again."
        }
        if let middle = message.range(of: RefAdvice.goneMiddle), message.hasSuffix(RefAdvice.ending), let name = ref(message[..<middle.lowerBound]) {
            return "\(name) no longer exists: look again."
        }
        return nil
    }
}
