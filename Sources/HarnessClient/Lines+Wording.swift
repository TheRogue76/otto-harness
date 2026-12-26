import Foundation
import HarnessProtocol

/// The helper's messages in the words of the lines. The helper writes them for the command line,
/// naming its commands and options, which someone writing lines doesn't have.
extension Lines {
    /// The kinds of notice the lines leave out.
    static let unwrittenNotices: Set<String> = ["notFrontmost", "outsideTree", "frontRestored", "cursor", "scaled"]

    /// The messages of the notices a line shows, in the lines' wording.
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
        "launchArgumentsIgnored": "its options weren't applied: quit it first, or add new",
    ]

    /// A notice's message in the lines' wording: wording of its own for the common kinds and for a
    /// click that skipped the background (by why), and otherwise the helper's message as `worded`
    /// gives it.
    static func message(_ notice: Notice) -> String {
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

    /// What `real` typing is written as.
    private static let realTyping = #"type real "<text>""#

    /// The helper's words for which the lines have others, as patterns, and what stands in their
    /// place, in the order they are looked for.
    private static let wording: [(pattern: String, words: String)] = [
        (#"Run `otto doctor`\."#, "Ask the user to run `otto doctor` and grant what it says is missing."),
        ("; check Accessibility in `otto doctor`", "; ask the user to check Accessibility in `otto doctor`"),

        (#" ?Run `[^` ]+ apps`[^.]*\."#, ""),
        (#"`otto (sim|android) boot "?([^"`]+)"?`"#, "the line device boot on app $1:$2"),
        ("run `otto sim boot` again", "write device boot again"),
        ("`otto (?:sim|android) list` shows them", "device list shows them"),
        (#"`(?:sim|android) launch [^`]*`(?: \(MCP: [^)]*\))?"#, "device launch <app id>"),
        (#"`(?:sim|android) terminate [^`]*`(?: \(MCP: [^)]*\))?"#, "device quit <app id>"),
        ("`sim pasteboard set`", "device pasteboard set"),
        ("Check with `screenshot -a sim:…`", "Check with see"),

        (#"`launch "[^"]*" --activate`"#, "launch activate"),
        (#"`launch "[^"]*" --arg="#, "`launch arg="),
        (#"`launch "[^"]*"`"#, "launch"),
        ("--new-instance", "new"),
        ("`quit [^`]* --force`", "quit force"),
        (#"[Tt]ake a snapshot to see, or use --force \(unsaved work is lost\)"#, "look shows what it asks; quit force kills it, and unsaved work is lost"),

        (#"repeat with --real \(real=true over MCP\) to click it with the real mouse"#, "menu real extras > <name> clicks it with the real mouse"),
        ("by choosing “([^”]*)” again with --real", "by choosing it again with menu real extras > $1"),
        (#"open it with menu-select --extras --real and just “([^”]*)” as the path \([^)]*\)"#, "open it with menu real extras > $1"),
        (#"open it with menu-select --extras and just “([^”]*)” as the path \([^)]*\)"#, "open it with menu extras > $1"),
        (#"\(`menu-select --extras`, or extras=true over MCP\)"#, "(menu extras > <name>)"),
        (#"\(`menu --extras`, or extras=true over MCP\)"#, "(menus extras)"),
        (#" \(leave out --no-activate; activate=true over MCP\)"#, ""),
        (#" \(the `window` tool with action=[a-z-]+\)"#, ""),
        ("`?menu[-_]select`?", "menu"),

        ("`snapshot --since last` lists what came into view", "look lists what is in view now"),
        ("`find` or `snapshot --since last` after scrolling shows them", "find lists them, in view or not"),
        ("; `find --role tab` searches it too", ""),
        (#"`read` on a table gives its columns and every row, and `collect` with item row returns each row once"#, "read <ref> on the table gives every row"),
        ("read again without visible for them all, or `collect` with item row", "read <ref> on the table gives every row"),
        (#"; `collect` [^.]*\."#, "."),
        ("collect again", "read it again"),
        (#"call again with --continue \(continue=true\)"#, "read it again"),
        (#"run snapshot with --root <ref> on a node marked "[^"]*", or raise --max-nodes"#, "look <el> lists inside one element"),
        ("Check the point with `screenshot --grid 100`, find the target with `find --ocr`", "Check the point with see, find the target with find ocr"),
        ("work from screenshots and `find --ocr`", "work from pictures and find ocr"),
        ("`find --ocr` lists every line it reads", "find ocr <text> gives points to click"),
        ("tap it with `click --ocr` instead", "click its point instead"),
        ("`--ocr`", "find ocr"),
        ("read it with a snapshot of that window", "look with that window named"),
        (#"need a longer hold \(hold\)"#, "need to be held longer first (drag <el> to <el> hold 1)"),

        (#"type into it with the real keyboard \(`type --real`, real=true\)"#, "focus it, then write \(realTyping)"),
        ("`type --real`", realTyping),
        (#"repeat it with real=true \((?:CLI )?--real\)"#, "repeat it with click real"),
        ("or type with real=true", "or write \(realTyping)"),
        ("or with real=true", "or with key real"),

        ("name (?:the field|one|it) with a ref or --text", "focus <el> puts the focus in one"),
        ("Pass --into a ref from that window, or activate it first", "Put the focus in this window with focus <el>, or bring it forward with window activate, first"),
        ("type into a named field", "put the text in a field with set <el> <text>"),
        ("Name the field to type into", "Put the text in a field with set <el> <text>"),
        ("send text without naming a field to reach it, as here", "type reaches it, as here"),
        ("a ref, or --text, --role or --id", "a ref, a label in double quotes or an identifier"),
        ("a ref, --text, --role or --id", "a ref, a label in double quotes or an identifier"),
        ("--text, --role, --id or a ref", "a ref, a label in double quotes or an identifier"),
        ("a ref, --text/--role/--id", "a ref, a label in double quotes, an identifier"),
        (", or narrow it with --role or --id", ""),
        ("Click one with --x and --y", "Click one by its point"),
        ("use --x and --y", "click one by its point"),
        ("(?:window-relative )?--x and --y", "a point x,y"),
        ("--width and --height", "a width and a height"),
        ("name it with --to-app and --to-window", "write in <window or app> after the second element"),
        (#" \(--text\)"#, ""),
        ("pass --project or --workspace", "add project= or workspace="),
        ("Name a scheme with --scheme", "Name a scheme, like build MyApp"),

        (#"Use accessibility actions \(act\) and clicks"#, "Use press, set and the other lines that act on an element, and clicks"),
        ("snapshot, find, screenshot and menu work, actions don't", "looking, reading and pictures work, actions don't"),
        (#"set-value"#, "set"),
        (" with `pointer`", ""),
        (#"(`[^`]*` on Linux desktop apps isn't supported yet);[^.]*\."#, "$1."),
        ("run `windows [^`]*` to list them", "windows lists them"),
        ("Starting a live session again asks again", "Calling again asks again"),

        ("`screenshot`", "see"),
        ("`snapshot`", "look"),
        ("`double-click`", "click twice"),
        ("`right-click`", "click right"),
        ("take a new snapshot of", "look again at"),
        ("take a new snapshot", "look again"),
        ("take a snapshot of", "look at"),
        ("Take a snapshot to see", "look shows it"),
        ("take a snapshot", "look"),
        ("take a screenshot", "take a picture"),
        ("(the|wrote a|'s|first) screenshot", "$1 picture"),
        ("Screenshots and text recognition", "Pictures and text recognition"),
        ("(take|takes|for|from) screenshots", "$1 pictures"),
        ("`((?:" + commandWords.joined(separator: "|") + ")(?: [^`]*)?)`", "$1"),
    ]

    /// Whether the caller of the call being answered can be given pictures, so that a message may
    /// tell them to look at one.
    @TaskLocal static var offersPictures = true

    /// What stands in place of the advice to look at a picture for a caller who can't be given one,
    /// looked for before the patterns of `wording`.
    private static let wordingWithoutPictures: [(pattern: String, words: String)] = [
        ("work from screenshots(?: and `find --ocr`)?", "read what is drawn with find ocr <text>"),
        ("Check the point with `screenshot --grid 100`, find the target", "Find the target"),
        (" Check with `screenshot -a sim:…`\\.", ""),
        (" or take a screenshot\\.", "."),
        ("; take a screenshot [^.]*\\.", "."),
    ]

    /// `message` in the lines' words: without the commands, options and tool parameters of the
    /// command line it was written for. What it quotes, such as a window's title, stays as it is.
    static func worded(_ message: String) -> String {
        guard message.contains(where: { $0 == "`" || $0 == "-" || $0 == "=" })
            || ["snapshot", "creenshot", "collect", "live session", "(act)", "real mouse"].contains(where: message.contains) else { return message }
        var (text, quotes) = lifted(message)
        for (pattern, words) in (offersPictures ? [] : wordingWithoutPictures) + wording { text = text.replacingOccurrences(of: pattern, with: words, options: .regularExpression) }
        for (index, quote) in quotes.enumerated() { text = text.replacingOccurrences(of: mark(index), with: quote) }
        return text
    }

    /// `message` with what stands in each pair of quotation marks, and each path, replaced by a
    /// `mark`, and the texts that stood there.
    private static func lifted(_ message: String) -> (text: String, quotes: [String]) {
        var text = ""
        var quotes: [String] = []
        func lift(_ part: Substring) {
            text += mark(quotes.count)
            quotes.append(String(part))
        }
        var rest = Substring(message)
        while let next = rest.first {
            if next == "“" || next == "\"", let end = closingQuote(of: rest) {
                text.append(next)
                lift(rest[rest.index(after: rest.startIndex)..<end])
                text.append(rest[end])
                rest = rest[rest.index(after: end)...]
            } else if next == "/" || next == "~", !(text.last.map { $0.isLetter || $0.isNumber || $0 == "<" || $0 == "-" } ?? false), let path = path(at: rest) {
                lift(path)
                rest = rest[path.endIndex...]
            } else {
                text.append(next)
                rest = rest.dropFirst()
            }
        }
        return (text, quotes)
    }

    /// Where the quotation mark closes that `text` starts with. Curly ones may hold others in pairs,
    /// and a straight one after a backslash belongs to the text; where the pairs don't come out
    /// even, the first closing mark ends it. Nil when nothing closes it.
    private static func closingQuote(of text: Substring) -> Substring.Index? {
        let isCurly = text.first == "“"
        var depth = 0
        var index = text.index(after: text.startIndex)
        while index < text.endIndex {
            switch text[index] {
            case "\\" where !isCurly:
                index = text.index(after: index)
                if index == text.endIndex { return nil }
            case "\"" where !isCurly: return index
            case "“" where isCurly: depth += 1
            case "”" where isCurly:
                if depth == 0 { return index }
                depth -= 1
            default: break
            }
            index = text.index(after: index)
        }
        return isCurly ? text.firstIndex(of: "”") : nil
    }

    /// The path `text` starts with: to the end of a file name with an extension when one comes before
    /// anything that ends a phrase, since a path may hold spaces, and else to the next space.
    private static func path(at text: Substring) -> Substring? {
        let whole = text.range(of: #"^~?/[^“”"`\n:;,]*?\.[A-Za-z0-9]{1,8}(?![A-Za-z0-9_./-])"#, options: .regularExpression)
        let word = text.range(of: #"^~?/[^\s“”"`]+"#, options: .regularExpression)
        return (whole ?? word).map { text[$0] }
    }

    /// What stands for the quoted text of this number while the words around it are changed.
    private static func mark(_ index: Int) -> String {
        "\u{E000}\(index)\u{E001}"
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
        case .protocolError: nil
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

    /// The lines' wording of the helper's closing advice.
    private static let advice = [
        (SelectorAdvice.nothingMatches, "look lists what is there."),
        (SelectorAdvice.severalMatch, "Use one of these refs."),
    ]

    /// The ending of the message for real input stopped because the user moved the mouse, typed,
    /// or the app left the front.
    private static let stoppedPartway = "so the action stopped partway."

    /// What a failure that ends with `stoppedPartway` says after it.
    private static let waitAMoment = " Wait a moment before writing it again."

    /// A helper's message on one line, at most `failureLimit` characters, in the lines' wording;
    /// real input stopped by the user also says to wait a moment.
    static func failure(message: String) -> String {
        var message = refMessage(message) ?? message
        if let (helper, lines) = advice.first(where: { message.hasSuffix($0.0) }) {
            message = String(message.dropLast(helper.count)) + lines
        }
        message = worded(message)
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
