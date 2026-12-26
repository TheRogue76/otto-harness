import Foundation
import HarnessProtocol

extension Lines {
    /// The command `body` makes, or the problem it threw.
    static func parsed(_ body: () throws -> Command) -> Parsed {
        do {
            return .command(try body())
        } catch let problem as LineProblem {
            return .problem(problem.message)
        } catch {
            return .problem(String(describing: error))
        }
    }

    /// A command that takes nothing after its word.
    static func alone(_ word: String, _ argument: String, _ command: Command) -> Parsed {
        argument.isEmpty ? .command(command) : .problem("\(word) takes nothing after it")
    }

    /// The word a menu path starts with to mean the app's menu bar extras.
    static let extrasWord = "extras"

    /// The titles of a menu path written `File > Save`, in angle brackets or not, and whether it
    /// starts at the app's menu bar extras, which `extras` in small letters and no quotes means. A
    /// title may sit in double quotes, where it can hold a `>`; empty for no text, nil when a title
    /// is missing or something follows its closing quote.
    static func menuPath(_ text: String) -> (path: [String], extras: Bool)? {
        guard !text.isEmpty else { return ([], false) }
        var rest = Substring(text.count >= 2 && text.hasPrefix("<") && text.hasSuffix(">") ? String(text.dropFirst().dropLast()) : text)
        if let whole = wholeQuoted(String(rest)), whole.contains(">") { rest = Substring(whole) }
        var path: [String] = []
        var extras = false
        while true {
            rest = rest.drop { $0.isWhitespace }
            var title: String
            if rest.first == "\"" {
                guard let (quoted, after) = quotedLabel(rest) else { return nil }
                title = quoted
                rest = after.drop { $0.isWhitespace }
                guard rest.isEmpty || rest.first == ">" else { return nil }
            } else {
                let written = rest.prefix { $0 != ">" }
                title = written.trimmingCharacters(in: .whitespaces)
                rest = rest.dropFirst(written.count)
                if path.isEmpty, !extras, title == extrasWord {
                    extras = true
                    title = ""
                    if rest.isEmpty { return ([], true) }
                    rest = rest.dropFirst()
                    continue
                }
            }
            guard !title.isEmpty else { return nil }
            path.append(title)
            if rest.isEmpty { return (path, extras) }
            rest = rest.dropFirst()
        }
    }

    /// `menu <path>` or `menu real extras > <path>`, from what follows the command word. Only the
    /// extras can be clicked with the real mouse, so before any other path `real` is part of a title.
    static func menu(_ argument: String) -> Parsed {
        let word = argument.prefix { !$0.isWhitespace }
        if word.lowercased() == "real", let (path, extras) = menuPath(argument.dropFirst(word.count).trimmingCharacters(in: .whitespaces)), extras {
            guard !path.isEmpty else { return .problem("menu real extras needs the extra's name after it, like menu real extras > Timer; menus extras lists them") }
            return .command(.menu(path, extras: true, real: true))
        }
        guard let (path, extras) = menuPath(argument), !path.isEmpty else {
            return .problem("menu needs menu titles separated by >, like menu File > Save; a title that holds > goes in double quotes")
        }
        return .command(.menu(path, extras: extras))
    }

    /// `find <text>`, or a role and a label, or an identifier, or `find ocr <text>`, from what follows the command word.
    static func find(_ argument: String) -> Parsed {
        let trimmed = argument.trimmingCharacters(in: .whitespaces)
        let word = trimmed.prefix { !$0.isWhitespace }
        let drawn = trimmed.dropFirst(word.count).trimmingCharacters(in: .whitespaces)
        if let problem = unclosed(word.lowercased() == "ocr" ? drawn : trimmed, for: "find") { return .problem(problem) }
        if word.lowercased() == "ocr", !drawn.isEmpty { return .command(.findDrawn(unquoted(drawn))) }
        if let target = unquotable(trimmed) { return .command(.find(target)) }
        let text = unquoted(trimmed)
        guard !text.isEmpty else { return .problem("find needs the text to find, like find Total") }
        return .command(.find(.label(text)))
    }

    /// `text` when it is a role and a label, or an identifier, and nothing more: the forms that
    /// aren't a text to look for.
    private static func unquotable(_ text: String) -> Target? {
        guard let (target, after) = elementPrefix(Substring(text)), after.allSatisfy(\.isWhitespace) else { return nil }
        switch target {
        case .named, .identifier, .exactly: return target
        case .ref, .label, .kind, .drawn: return nil
        }
    }

    /// `read <el>`, `read every <el>` or `read page`, each with `more`, `until <text>` and `max <n>`,
    /// from what follows the command word.
    static func read(_ argument: String) -> Parsed {
        let start = Substring(argument)
        let word = start.prefix { !$0.isWhitespace }
        return parsed {
            if word.lowercased() == "page", let (until, max, more) = try readOptions(start.dropFirst(word.count)) {
                return .readPage(until: until, max: max, more: more)
            }
            let every = start.dropFirst(word.count).drop { $0.isWhitespace }
            if word.lowercased() == "every", let (target, after) = elementPrefix(every) ?? kind(every), let (until, max, more) = try readOptions(after) {
                return .readEvery(target, until: until, max: max, more: more)
            }
            if let (target, after) = elementPrefix(start), !after.allSatisfy(\.isWhitespace), let (until, max, more) = try readOptions(after) {
                return .read(target, until: until, max: max, more: more)
            }
            switch element(argument, for: "read") {
            case .target(let target): return .read(target)
            case .problem(let message): throw LineProblem(message)
            }
        }
    }

    /// The `more`, `until <text>` and `max <n>` in `text`, in any order; nil when it holds anything
    /// else first. The text runs to the end of the line, or to `max` and a number there, unless it
    /// is in double quotes.
    private static func readOptions(_ text: Substring) throws -> (until: String?, max: Int?, more: Bool)? {
        var rest = text.drop { $0.isWhitespace }
        var more = false
        var until: String?
        var max: Int?
        while !rest.isEmpty {
            let word = rest.prefix { !$0.isWhitespace }
            let after = rest.dropFirst(word.count).drop { $0.isWhitespace }
            switch word.lowercased() {
            case "more" where !more:
                more = true
                rest = after
            case "max":
                let number = after.prefix { !$0.isWhitespace }
                guard max == nil, let most = Int(number), most > 0 else { throw LineProblem("read's max takes a whole number, like read \"Orders\" max 50") }
                max = most
                rest = after.dropFirst(number.count).drop { $0.isWhitespace }
            case "until":
                guard until == nil, !after.isEmpty else { throw LineProblem("read's until takes the text to stop at, like read \"Orders\" until Total") }
                if after.first == "\"" {
                    guard let (quoted, end) = quotedLabel(after) else { throw LineProblem("read needs a closing double quote after until") }
                    until = quoted
                    rest = end.drop { $0.isWhitespace }
                } else {
                    let words = after.split(whereSeparator: \.isWhitespace)
                    if words.count > 2, max == nil, words[words.count - 2].lowercased() == "max", let most = Int(words[words.count - 1]), most > 0 {
                        max = most
                        until = after[..<words[words.count - 2].startIndex].trimmingCharacters(in: .whitespaces)
                    } else {
                        until = after.trimmingCharacters(in: .whitespaces)
                    }
                    rest = ""
                }
            default:
                return nil
            }
        }
        return (until, max, more)
    }

    /// The longest `wait <seconds>` pauses.
    static let longestPause = 30.0

    /// `wait`, `wait <seconds>`, or `wait <text>` or `wait gone <text>`, each with `within <seconds>` after it, from what
    /// follows the command word. In place of the text it takes a ref, a role and a label, or an
    /// identifier. What could be meant as one of these and isn't is refused, since a text no one
    /// meant is gone at once.
    static func wait(_ argument: String) -> Parsed {
        let trimmed = argument.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return .command(.waitUntilSettled) }
        if let seconds = duration(trimmed) {
            guard seconds <= longestPause else { return .problem("wait pauses for at most \(longestPause.short) seconds; for something that takes longer, write what to wait for, like wait \"Done\" within 120") }
            return .command(.pause(seconds))
        }
        var wanted = Substring(trimmed)
        let word = wanted.prefix { !$0.isWhitespace }
        let gone = word.lowercased() == "gone"
        if gone { wanted = wanted.dropFirst(word.count).drop { $0.isWhitespace } }
        let marker = wanted.prefix { !$0.isWhitespace }
        if marker.lowercased() == "ocr", marker.count < wanted.count {
            guard !gone else { return .problem(#"wait ocr waits for a text to show in the window's pixels, not for one to go; expect ocr "<text>" gone checks that"#) }
            return waitForDrawn(String(wanted.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces))
        }
        let example = gone ? "like wait gone \"Loading\" within 60" : "like wait \"Saved\" within 60"
        guard !wanted.isEmpty else { return .problem("wait gone needs the text that should go, \(example)") }
        if let (target, after) = elementPrefix(wanted) {
            let seconds = within(after)
            guard after.isEmpty || (after.first?.isWhitespace == true && seconds != nil) else {
                return .problem("wait takes within <seconds> and nothing else after \(target.written), \(example); a text of several words goes in double quotes")
            }
            var element = target
            if case .label = target, wanted.first == "\"" { element = .label(unquoted(String(wanted[..<after.startIndex]))) }
            guard element != .label("") else { return .problem("wait needs the text to wait for, like wait Saved") }
            return .command(.waitFor(element, gone: gone, timeout: seconds ?? 10))
        }
        guard !wanted.contains("\"") else {
            return .problem("wait takes a text in double quotes from the first word to the last, \(example)")
        }
        let words = wanted.split(whereSeparator: \.isWhitespace)
        if words.count > 2, let seconds = within(wanted[words[words.count - 2].startIndex...]) {
            let text = wanted[..<words[words.count - 2].startIndex].trimmingCharacters(in: .whitespaces)
            return .command(.waitFor(.label(text), gone: gone, timeout: seconds))
        }
        return .command(.waitFor(.label(String(wanted)), gone: gone))
    }

    /// `wait ocr <text>`, with `within <seconds>` after it, from what follows `ocr`.
    private static func waitForDrawn(_ wanted: String) -> Parsed {
        var text = wanted
        var timeout = 10.0
        if let range = wanted.range(of: " within ", options: [.caseInsensitive, .backwards]), let seconds = within(wanted[range.lowerBound...]) {
            text = wanted[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            timeout = seconds
        }
        guard text.first != "\"" || wholeQuoted(text) != nil else {
            return .problem("wait ocr takes a text in double quotes from the first word to the last, like wait ocr \"Total\" within 60")
        }
        text = unquoted(text)
        guard !text.isEmpty else { return .problem("wait ocr needs the text to wait for, like wait ocr Total") }
        return .command(.waitForDrawn(text, timeout: timeout))
    }

    /// The seconds `text` gives as `within <seconds>` and nothing else; nil for anything else.
    private static func within(_ text: Substring) -> Double? {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard words.count == 2, words[0].lowercased() == "within" else { return nil }
        let number = words[1].last == "s" ? words[1].dropLast() : words[1]
        guard let seconds = Double(number), seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }

    /// The states `expect` takes, in the order they're listed, and what each checks.
    static let states: [(name: String, expectation: Expectation)] = [
        ("on", Expectation(checked: true)), ("off", Expectation(checked: false)),
        ("enabled", Expectation(enabled: true)), ("disabled", Expectation(enabled: false)),
        ("focused", Expectation(focused: true)), ("not focused", Expectation(focused: false)),
        ("selected", Expectation(selected: true)), ("not selected", Expectation(selected: false)),
        ("visible", Expectation(visible: true)), ("not visible", Expectation(visible: false)),
        ("gone", Expectation(gone: true)),
    ]

    private static let expectedForms = #"a state (\#(states.map(\.name).joined(separator: ", "))), count <n>, its text in double quotes, or holds "part of its text""#

    /// `expect <el> [<state>|"text"|holds "text"|count <n>] [within <seconds>]`, or `expect items <n>`,
    /// `expect first item "text"` or `expect last item "text"`, from what follows the command word.
    static func expect(_ argument: String) -> Parsed {
        let example = #"like expect "Wi-Fi" on or expect "Name" "Ada""#
        return parsed {
            if let expected = try items(argument) { return .expectItems(expected) }
            let start = Substring(argument)
            guard let (target, after) = drawnText(start) ?? elementPrefix(start) ?? kind(start) else {
                if isUnclosed(argument) { throw LineProblem("expect needs a closing double quote after the label") }
                throw LineProblem("expect needs an element first, \(elementNeeded), then how it should be, \(example)")
            }
            var rest = after.trimmingCharacters(in: .whitespaces)
            guard after.first?.isWhitespace ?? true else { throw LineProblem("expect takes \(expectedForms), \(example)") }
            var timeout = 5.0
            if let range = " \(rest)".range(of: " within ", options: [.caseInsensitive, .backwards]), let seconds = within(" \(rest)"[range.lowerBound...]) {
                timeout = seconds
                rest = " \(rest)"[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            }
            if rest.isEmpty { return .expect(target, Expectation(), timeout: timeout) }
            if rest.first == "\"" {
                guard let text = wholeQuoted(rest) else { throw LineProblem("expect needs a closing double quote after the text, and nothing after that but within <seconds>") }
                return .expect(target, Expectation(value: text), timeout: timeout)
            }
            let words = rest.lowercased().split(whereSeparator: \.isWhitespace)
            if let state = states.first(where: { $0.name == words.joined(separator: " ") }) { return .expect(target, state.expectation, timeout: timeout) }
            if words[0] == "holds", let text = wholeQuoted(String(rest.dropFirst("holds".count))) {
                return .expect(target, Expectation(holds: text), timeout: timeout)
            }
            if words.count == 2, words[0] == "count", let count = Int(words[1]), count > 0 {
                return .expect(target, Expectation(count: count), timeout: timeout)
            }
            throw LineProblem("expect takes \(expectedForms), \(example)")
        }
    }

    /// What `text` says of the last list read, as `items 40`, `first item "Milk"` or `last item
    /// "Eggs"`; nil when it starts with none of these.
    private static func items(_ text: String) throws -> ItemsExpectation? {
        let words = text.split(maxSplits: 2, whereSeparator: \.isWhitespace)
        switch words.first?.lowercased() {
        case "items"?:
            guard words.count == 2, let count = Int(words[1]), count >= 0 else { throw LineProblem("expect items takes how many items the last read gave, like expect items 40") }
            return .count(count)
        case let place? where ["first", "last"].contains(place) && words.count > 1 && words[1].lowercased() == "item":
            guard words.count == 3, let text = wholeQuoted(String(words[2])) else {
                throw LineProblem("expect \(place) item takes a text the item holds in double quotes, like expect \(place) item \"Total\"")
            }
            return place == "first" ? .first(text) : .last(text)
        default: return nil
        }
    }

    /// `hover` or `long-press`, a target and maybe for how long, from what follows the command
    /// word.
    static func hold(_ action: PointerAction, _ argument: String, seconds: Double) -> Parsed {
        guard !argument.isEmpty else { return .problem("\(action.rawValue) needs a target: \(pointerTargets)") }
        guard let (target, after) = pointerTarget(Substring(argument)) else { return .problem("\(action.rawValue) takes \(pointerTargets)") }
        guard !after.allSatisfy(\.isWhitespace) else { return .command(.hold(action, target, seconds: seconds)) }
        let number = after.trimmingCharacters(in: .whitespaces)
        guard after.first?.isWhitespace == true, let given = Double(number.hasSuffix("s") ? String(number.dropLast()) : number), given > 0, given <= 60 else {
            return .problem("\(action.rawValue) takes one target, and after it only how many seconds to hold, up to 60")
        }
        return .command(.hold(action, target, seconds: given))
    }

    /// `window` and what to do with it, from what follows the command word.
    static func window(_ argument: String) -> Parsed {
        let word = argument.prefix { !$0.isWhitespace }
        let rest = argument.dropFirst(word.count).trimmingCharacters(in: .whitespaces)
        guard let action = WindowActionMethod.Action(rawValue: word.lowercased()) else {
            let actions = WindowActionMethod.Action.allCases.map(\.rawValue).joined(separator: ", ")
            return .problem("window takes what to do with the window: \(actions); move takes where to, like window move 100,80, and resize a size, like window resize 800,600")
        }
        switch action {
        case .move:
            guard let (x, y) = pair(rest) else { return .problem("window move takes the window's new top-left corner on the screen, like window move 100,80") }
            return .command(.window(.move, x, y))
        case .resize:
            guard let (width, height) = pair(rest), width > 0, height > 0 else {
                return .problem("window resize takes the window's new width and height, like window resize 800,600")
            }
            return .command(.window(.resize, width, height))
        case .activate, .minimize, .restore, .fullscreen, .exitFullscreen, .close:
            return alone("window \(action.rawValue)", rest, .window(action))
        }
    }

    /// The two numbers `text` is, separated by a comma, a space or an x.
    static func pair(_ text: String) -> (Double, Double)? {
        let parts = text.lowercased().split { $0.isWhitespace || $0 == "," || $0 == "x" }
        guard parts.count == 2, let first = Double(parts[0]), let second = Double(parts[1]), first.isFinite, second.isFinite else { return nil }
        return (first, second)
    }

    /// `build` with what to build, or `build status <id>`, from what follows the command word.
    static func build(_ argument: String) throws -> Command {
        let given = try LineWords(argument, for: "build", options: BuildLine.options)
        guard given.words.first?.bare == "status" else { return .build(try BuildLine(given)) }
        guard given.words.count == 2, given.options.isEmpty else {
            throw LineProblem("build status takes the ID that build gave, like build status build-1")
        }
        return .buildStatus(given.words[1].text)
    }

    /// `record start`, `record stop` or `record frames`, from what follows the command word.
    static func record(_ argument: String) throws -> Command {
        let word = argument.prefix { !$0.isWhitespace }.lowercased()
        let options = ["start": ["max"], "frames": ["every", "folder"]][word] ?? []
        let given = try LineWords(argument, for: "record \(word)", options: options)
        let after = given.words.dropFirst().map(\.text)
        switch given.words.first?.bare {
        case "start"? where after.count <= 1: return .recordStart(after.first, seconds: try given.number("max", in: 1...86_400, for: "record start") ?? 600)
        case "stop"? where after.count <= 1: return .recordStop(after.first)
        case "frames"? where after.count == 1:
            return .recordFrames(after[0], every: try given.number("every", in: 0.1...3_600, for: "record frames") ?? 1, folder: given.value("folder"))
        default: throw LineProblem("write record start [<file>] [max=<seconds>], record stop [<id>], or record frames <file> [every=<seconds>] [folder=<path>]; put a file's name with spaces in double quotes")
        }
    }
}
