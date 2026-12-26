import Foundation
import HarnessProtocol

/// The lines of `otto live`: what a host writes, parsed into commands, and what Otto writes back,
/// one line each.
public enum LiveLines {
    /// An element a command names, written as a listing prints it: a ref, a label, a role and a
    /// label, or an identifier, with or without the role before it.
    public enum Target: Equatable, Sendable {
        case ref(String)
        case label(String)
        case named(role: String, label: String)
        case identifier(String, role: String? = nil)

        /// The selector the helper takes for it.
        public var selector: ElementSelector {
            switch self {
            case .ref(let ref): ElementSelector(ref: ref)
            case .label(let label): ElementSelector(text: LiveLines.wholeLabel(label))
            case .named(let role, let label): ElementSelector(text: LiveLines.wholeLabel(label), role: LiveLines.searchRole(role))
            case .identifier(let identifier, let role): ElementSelector(role: role.flatMap(LiveLines.searchRole), identifier: identifier)
            }
        }

        /// The element as a line writes it.
        public var written: String {
            switch self {
            case .ref(let ref): ref
            case .label(let label): Render.quote(label, limit: .max, escaped: true)
            case .named(let role, let label): "\(role) " + Render.quote(label, limit: .max, escaped: true)
            case .identifier(let identifier, let role): (role.map { $0 + " " } ?? "") + Render.identifierWord(identifier)
            }
        }
    }

    /// Where a pointer command acts: an element, or a point in the window, in its own points.
    public enum PointerTarget: Equatable, Sendable {
        case element(Target)
        case point(Point)

        /// The selector the helper takes for it; nil for a point.
        public var selector: ElementSelector? {
            guard case .element(let target) = self else { return nil }
            return target.selector
        }

        /// The point the helper takes for it; nil for an element.
        public var point: Point? {
            guard case .point(let point) = self else { return nil }
            return point
        }
    }

    /// One command a host wrote.
    public enum Command: Equatable, Sendable {
        /// Lists the window, or only what is inside one element.
        case look(Target?)
        /// Lists the elements that hold a text, or have a role and a label, or an identifier.
        case find(Target)
        /// Finds a text in the window's pixels, answering with points to click.
        case findDrawn(String)
        /// Takes a picture of the window, or only of one element.
        case see(Target?)
        /// Reads one element whole, a list or table to its end, or through the first item that
        /// holds `until`, or `max` items.
        case read(Target, until: String? = nil, max: Int? = nil)
        /// Reads the web page, or a list in it as `read` does with `until` and `max`.
        case readPage(until: String? = nil, max: Int? = nil)
        /// Waits for an element or a text to show in the window, or to go.
        case waitFor(Target, gone: Bool = false, timeout: Double = 10)
        /// Waits until the last action's wait has ended.
        case waitUntilSettled
        /// Fails unless the element is as expected within `timeout` seconds.
        case expect(Target, Expectation, timeout: Double = 5)
        /// Presses, selects, sets, focuses, scrolls to, types, pastes or sends a key: those that
        /// act on an element name it, `setValue`, `type`, `paste` and `key` carry text.
        case act(ElementAction, element: Target?, text: String?)
        /// Chooses an option in a pop-up button, a menu button or a combo box.
        case choose(Target, option: String)
        /// Answers the open file dialog with this path.
        case chooseFile(String)
        /// Sends a key with the real keyboard.
        case realKey(String)
        /// `press` with a key's name and no quotes: presses the element whose label is exactly
        /// that, or sends the key when there is none.
        case pressKey(String)
        /// Clicks once, twice or with the right button, with the real mouse when `real`, holding
        /// `modifiers`.
        case click(PointerAction, PointerTarget, real: Bool, modifiers: [String] = [])
        /// Hovers or presses and holds for this many seconds.
        case hold(PointerAction, PointerTarget, seconds: Double)
        /// Scrolls over a target by these amounts, as `pointer` takes them: positive `dx` left,
        /// positive `dy` up.
        case scroll(PointerTarget, dx: Double, dy: Double, real: Bool = false)
        /// Swipes from a target, moving the finger by these amounts: positive `dx` right, positive
        /// `dy` down.
        case swipe(PointerTarget, dx: Double, dy: Double)
        /// Drags from one target onto another, holding `modifiers`; `place` names the other window
        /// or app the second is in.
        case drag(PointerTarget, to: PointerTarget, modifiers: [String] = [], place: String? = nil)
        /// Chooses from the menu bar, or from the app's menu bar extras, down this path of titles.
        case menu([String], extras: Bool = false)
        /// Lists the menu bar, or the app's menu bar extras, or the menu at this path of titles.
        case menus([String], extras: Bool = false)
        /// Lists the app's windows.
        case windows
        /// Activates, moves, resizes, minimizes, restores or closes the window, or takes it in or
        /// out of full screen; the pair is where it moves to or its new size.
        case window(WindowActionMethod.Action, Double? = nil, Double? = nil)
        /// Lists a browser window's tabs.
        case tabs
        /// Shows a tab.
        case tab(Target)
        /// Presses the Close button inside a tab.
        case closeTab(Target)
        /// Loads the page again.
        case reload
        /// Starts the app, or opens files and addresses with it.
        case launch(LaunchLine)
        /// Quits the app, or kills it.
        case quit(force: Bool)
        /// Reads the clipboard.
        case clipboard
        /// Manages the simulator or Android device the session is for.
        case device(DeviceLine)
        /// Starts building an Xcode project.
        case build(BuildLine)
        /// Says how a build is doing.
        case buildStatus(String)
        /// Starts recording the app to this file, or to one of Otto's own, for at most so many
        /// seconds.
        case recordStart(String?, seconds: Double = 600)
        /// Stops one recording, or every one of the caller's.
        case recordStop(String?)
        /// Lists the commands, or explains one.
        case help(String?)

        /// Whether the command only reads, so running it again changes nothing.
        public var onlyReads: Bool {
            switch self {
            case .look, .find, .findDrawn, .see, .read, .readPage, .waitFor, .waitUntilSettled, .expect, .menus, .windows, .tabs, .clipboard,
                 .buildStatus, .help: true
            case .device(let line): line.action == .list
            case .act, .choose, .chooseFile, .realKey, .pressKey, .click, .hold, .scroll, .swipe, .drag, .menu, .window, .tab, .closeTab, .reload, .launch, .quit,
                 .build, .recordStart, .recordStop: false
            }
        }
    }

    /// What one line of input is.
    public enum Parsed: Equatable, Sendable {
        case blank
        case command(Command)
        /// A line that isn't a command, with what to tell its writer.
        case problem(String)
    }

    /// The mark a line of Otto's starts with.
    public enum Mark: String, Sendable {
        /// The reply to a command.
        case reply = "="
        /// What changed after an action's reply.
        case later = "~"
        /// The command failed or wasn't run.
        case failure = "!"
    }

    /// The command words, in the order they're listed.
    public static let commandWords = verbs.map(\.word)

    /// The reply to each line read behind one that failed.
    public static let notRun = "not run: the line before it failed"

    /// Most elements a listing holds.
    public static let listingLimit = 200

    /// Most changes a reply or a later line holds.
    public static let changeLimit = 12

    /// Most characters a `read` reply holds.
    public static let readLimit = 20_000

    /// Most characters a failure's message holds.
    public static let failureLimit = 400

    static let elementNeeded = #"a ref from a listing, a label in double quotes, a role and a label like button "Save", or an identifier like #save-button"#

    static let pointerTargets = #"a ref, a label in double quotes, a role and a label like button "Save", an identifier like #save-button, or a point like 120,45"#

    /// How a picture's pixels lie on the window: pixels per window point across and down, and the
    /// window's point at the picture's top-left corner.
    public struct PictureMeasure: Equatable, Sendable {
        public var horizontal: Double
        public var vertical: Double
        public var corner: Point

        public init(horizontal: Double, vertical: Double, corner: Point) {
            self.horizontal = horizontal
            self.vertical = vertical
            self.corner = corner
        }

        /// The measure of a picture the helper gave, from its size in pixels over the size in
        /// window points of what it shows, the element's area or the whole window; the helper's
        /// rounded `scale` stands in where a size in points isn't above 0, and where the ratio is
        /// more than a tenth from it, as when the window's frame isn't the space the picture shows.
        public init(_ result: ScreenshotMethod.Result) {
            horizontal = Self.ratio(result.width, over: result.crop?.width ?? result.window.frame.width, scale: result.scale)
            vertical = Self.ratio(result.height, over: result.crop?.height ?? result.window.frame.height, scale: result.scale)
            corner = Point(x: result.crop?.x ?? 0, y: result.crop?.y ?? 0)
        }

        /// Pixels per point from `pixels` over `points`, or `scale` when `points` isn't above 0 or
        /// the ratio is more than a tenth from a `scale` above 0.
        static func ratio(_ pixels: Int, over points: Double, scale: Double) -> Double {
            guard points > 0 else { return scale }
            let own = Double(pixels) / points
            guard scale > 0 else { return own }
            return abs(own / scale - 1) <= 0.1 ? own : scale
        }

        /// One pixel to a window point, from the window's corner.
        static let window = PictureMeasure(horizontal: 1, vertical: 1, corner: Point(x: 0, y: 0))

        /// The picture's pixel at the window's point `point`.
        func pixel(_ point: Point) -> Point {
            let across = horizontal > 0 ? horizontal : 1
            let down = vertical > 0 ? vertical : 1
            return Point(x: max(((point.x - corner.x) * across - 0.5).rounded(), 0), y: max(((point.y - corner.y) * down - 0.5).rounded(), 0))
        }

        /// The window's point at the middle of the picture's pixel `point`.
        public func windowPoint(_ point: Point) -> Point {
            let across = horizontal > 0 ? horizontal : 1
            let down = vertical > 0 ? vertical : 1
            return Point(x: (point.x + 0.5) / across + corner.x, y: (point.y + 0.5) / down + corner.y)
        }
    }

    /// How far `scroll` goes when no amount is given, in points.
    public static let scrollAmount: Double = 300

    /// What one line of a host's input says; without `pictures` there is no `see`.
    public static func parse(_ line: String, pictures: Bool = true) -> Parsed {
        var text = Substring(line)
        if text.hasSuffix("\r") { text = text.dropLast() }
        text = text.drop { $0.isWhitespace }
        guard !text.isEmpty else { return .blank }
        if text.first == ":" {
            let rest = text.dropFirst().drop { $0.isWhitespace }
            if commandWords.contains(String(rest.prefix { !$0.isWhitespace }).lowercased()) { return parse(String(rest), pictures: pictures) }
        }
        let word = String(text.prefix { !$0.isWhitespace })
        let rest = text.dropFirst(word.count)
        let argument: String? = rest.isEmpty ? nil : String(rest.dropFirst())
        let trimmed = argument?.trimmingCharacters(in: .whitespaces) ?? ""
        switch word.lowercased() {
        case "look":
            guard !trimmed.isEmpty else { return .command(.look(nil)) }
            return element(trimmed, for: "look").map { .command(.look($0)) }
        case "find": return find(argument ?? "")
        case "see":
            guard pictures else { return .problem("see isn't offered here: pictures are turned off") }
            guard !trimmed.isEmpty else { return .command(.see(nil)) }
            return element(trimmed, for: "see").map { .command(.see($0)) }
        case "read": return read(trimmed)
        case "wait": return wait(argument ?? "")
        case "expect": return expect(trimmed)
        case "press":
            let pressed = unbracketed(trimmed)
            if pressed.first != "\"", !isRef(pressed), isKey(pressed) { return .command(.pressKey(pressed)) }
            return element(pressed, for: "press").map { .command(.act(.press, element: $0, text: nil)) }
        case "select": return select(argument ?? "")
        case "choose-file":
            let path = unquoted(trimmed)
            guard !path.isEmpty else { return .problem("choose-file needs the file's whole path, like choose-file ~/Pictures/photo.png") }
            return .command(.chooseFile(path))
        case "focus": return element(trimmed, for: "focus").map { .command(.act(.focus, element: $0, text: nil)) }
        case "scroll-to": return element(trimmed, for: "scroll-to").map { .command(.act(.scrollTo, element: $0, text: nil)) }
        case "set": return set(argument ?? "")
        case "type":
            guard let argument, !argument.isEmpty else { return .problem("type needs the text to type, like type hello") }
            return .command(.act(.type, element: nil, text: unquoted(argument)))
        case "paste":
            guard let argument, !argument.isEmpty else { return .problem("paste needs the text to paste, like paste hello") }
            return .command(.act(.paste, element: nil, text: unquoted(argument)))
        case "key":
            let first = trimmed.prefix { !$0.isWhitespace }
            let keys = trimmed.dropFirst(first.count).trimmingCharacters(in: .whitespaces)
            if first.lowercased() == "real", !keys.isEmpty { return .command(.realKey(keys)) }
            guard !trimmed.isEmpty else { return .problem("key needs a key or shortcut, like return or \(exampleShortcut)") }
            return .command(.act(.key, element: nil, text: trimmed))
        case "click": return click(argument ?? "")
        case "hover": return hold(.hover, trimmed, seconds: 1.2)
        case "long-press": return hold(.longPress, trimmed, seconds: 1)
        case "scroll": return scroll(argument ?? "")
        case "swipe": return swipe(argument ?? "")
        case "drag": return drag(argument ?? "")
        case "menu":
            guard let (path, extras) = menuPath(trimmed), !path.isEmpty else {
                return .problem(#"menu needs menu titles separated by >, like menu File > Save; a title that holds > goes in double quotes"#)
            }
            return .command(.menu(path, extras: extras))
        case "menus":
            guard let (path, extras) = menuPath(trimmed) else {
                return .problem("menus takes nothing, or menu titles separated by >, like menus File > Open Recent; a title that holds > goes in double quotes")
            }
            return .command(.menus(path, extras: extras))
        case "windows": return alone("windows", trimmed, .windows)
        case "window": return window(trimmed)
        case "tabs": return alone("tabs", trimmed, .tabs)
        case "tab": return element(trimmed, for: "tab").map { .command(.tab($0)) }
        case "close-tab": return element(trimmed, for: "close-tab").map { .command(.closeTab($0)) }
        case "reload": return alone("reload", trimmed, .reload)
        case "launch": return parsed { .launch(try LaunchLine(trimmed)) }
        case "quit":
            guard ["", "force"].contains(trimmed.lowercased()) else {
                return .problem("quit takes nothing, or force to kill the app without saving; it quits the app the lines are for")
            }
            return .command(.quit(force: !trimmed.isEmpty))
        case "clipboard": return alone("clipboard", trimmed, .clipboard)
        case "device": return parsed { .device(try DeviceLine(argument ?? "")) }
        case "build": return parsed { try build(trimmed) }
        case "record": return parsed { try record(trimmed) }
        case "help":
            guard !trimmed.isEmpty else { return .command(.help(nil)) }
            let asked = unquoted(trimmed).prefix { !$0.isWhitespace }.lowercased()
            guard commandWords.contains(asked) else { return .problem(unknown(asked, pictures: pictures)) }
            return .command(.help(asked))
        default:
            return .problem(unknown(word, pictures: pictures))
        }
    }

    /// The refusal of a word that isn't a command, with the words that are.
    static func unknown(_ word: String, pictures: Bool = true) -> String {
        let words = commandWords.filter { pictures || $0 != "see" }
        let list = words.dropLast().joined(separator: ", ") + " and " + (words.last ?? "")
        return "\"\(word)\" isn't a command; the commands are \(list)"
    }

    /// The refusal of `press` with a key's name, for when the window couldn't be searched for an
    /// element with that label.
    public static func keyRefusal(_ key: String) -> String {
        "\(key) is a key: write key \(key), or press \"\(key)\" for an element with that label"
    }

    /// Whether `text` is a length of time, a number with or without a unit: `1`, `1.5`, `2s`,
    /// `500ms`; `wait` then lets the window settle.
    static func isPause(_ text: String) -> Bool {
        let number = text.prefix { $0.isASCII && ($0.isNumber || $0 == ".") }
        guard !number.isEmpty, Double(number) != nil else { return false }
        let unit = text.dropFirst(number.count).trimmingCharacters(in: .whitespaces).lowercased()
        return ["", "s", "ms", "sec", "secs", "second", "seconds"].contains(unit)
    }

    /// Whether `text` names a key rather than a label: tab, return, enter, escape or esc, or a
    /// combination starting with a modifier, such as cmd+s.
    static func isKey(_ text: String) -> Bool {
        let lowered = text.lowercased()
        if ["tab", "return", "enter", "escape", "esc"].contains(lowered) { return true }
        guard lowered.contains("+"), let first = lowered.split(separator: "+", omittingEmptySubsequences: false).first else { return false }
        return ["cmd", "command", "ctrl", "control", "alt", "option", "opt", "shift", "super", "meta", "win", "fn"].contains(String(first))
    }

    /// Whether `word` is a ref: lowercase letters followed by digits.
    static func isRef(_ word: String) -> Bool {
        let letters = word.prefix { $0.isASCII && $0.isLowercase }
        let digits = word.dropFirst(letters.count)
        return !letters.isEmpty && !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// The one element of a command that takes nothing else: in any form a listing prints, or any
    /// other text as a label.
    static func element(_ given: String, for command: String) -> ParsedTarget {
        let argument = unbracketed(given)
        guard !argument.isEmpty else { return .problem("\(command) needs an element: \(elementNeeded)") }
        if let (target, after) = elementPrefix(Substring(argument)) {
            guard after.allSatisfy(\.isWhitespace) else { return .problem("\(command) takes one element; nothing goes after \(end(of: target))") }
            return .target(target)
        }
        guard !isUnclosed(argument) else { return .problem("\(command) needs a closing double quote after the label") }
        return .target(.label(argument))
    }

    /// The last thing written of an element, as a refusal names it.
    private static func end(of target: Target) -> String {
        switch target {
        case .ref(let ref): ref
        case .label, .named: "the label's closing quote"
        case .identifier: target.written
        }
    }

    /// Whether `text` starts with a double quote, or a role and one, that nothing closes.
    static func isUnclosed<S: StringProtocol>(_ text: S) -> Bool {
        var rest = Substring(text)
        if rest.first != "\"", let (_, after) = roleWord(rest) { rest = after }
        return rest.first == "\"" && quotedLabel(rest) == nil
    }

    /// An element written in angle brackets, `<e12>` or `<"Save">`, without them; anything else
    /// as it is.
    static func unbracketed(_ argument: String) -> String {
        guard argument.count >= 2, argument.hasPrefix("<"), argument.hasSuffix(">") else { return argument }
        let inner = argument.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
        guard let (_, after) = elementPrefix(Substring(inner)), after.allSatisfy(\.isWhitespace) else { return argument }
        return inner
    }

    /// The element `text` starts with, in any form a listing prints and in angle brackets or not,
    /// and what follows it; nil when it doesn't start with one.
    static func elementPrefix(_ text: Substring) -> (Target, Substring)? {
        guard text.first == "<" else { return bareElement(text, until: nil) }
        guard let (target, after) = bareElement(text.dropFirst(), until: ">"), after.first == ">" else { return nil }
        return (target, after.dropFirst())
    }

    /// The element `text` starts with and what follows it, a ref or an identifier ending at a
    /// space or at `closing`.
    private static func bareElement(_ text: Substring, until closing: Character?) -> (Target, Substring)? {
        if text.first == "\"" { return quotedLabel(text).map { (.label($0), $1) } }
        if let (identifier, after) = identifier(text, until: closing) { return (.identifier(identifier), after) }
        if let (role, rest) = roleWord(text) {
            if let (identifier, after) = identifier(rest, until: closing) { return (.identifier(identifier, role: role), after) }
            return quotedLabel(rest).map { (.named(role: role, label: $0), $1) }
        }
        let word = String(text.prefix { !$0.isWhitespace && $0 != closing })
        return isRef(word) ? (.ref(word), text.dropFirst(word.count)) : nil
    }

    /// The identifier `text` starts with, written `#name` or `#"a name"`, and what follows it.
    private static func identifier(_ text: Substring, until closing: Character?) -> (String, Substring)? {
        guard text.first == "#" else { return nil }
        let inner = text.dropFirst()
        if inner.first == "\"" { return quotedLabel(inner) }
        let word = inner.prefix { !$0.isWhitespace && $0 != closing }
        return word.isEmpty ? nil : (String(word), inner.dropFirst(word.count))
    }

    /// The role `text` starts with, when a quoted label or an identifier follows it, and the text
    /// from there.
    private static func roleWord(_ text: Substring) -> (String, Substring)? {
        let word = text.prefix { $0.isASCII && $0.isLetter }
        let rest = text.dropFirst(word.count)
        let named = rest.drop { $0 == " " || $0 == "\t" }
        guard !word.isEmpty, rest.first?.isWhitespace == true, named.first == "\"" || named.first == "#" else { return nil }
        return Render.printedRoles.contains(word.lowercased()) ? (String(word), named) : nil
    }

    /// The part of `label` to search for when it was copied from a listing, which cuts a long
    /// label, ending it in `…`, and prints a line break as ` ⏎ `: a label of a length a listing
    /// cuts to is the start of one.
    static func wholeLabel(_ label: String) -> String {
        var text = label
        if text.last == "…", Render.cuts.contains(text.count - 1) {
            text = String(text.dropLast())
            for rest in [" ⏎ ", " ⏎", " "] where text.hasSuffix(rest) {
                text = String(text.dropLast(rest.count))
                break
            }
        }
        return text.replacingOccurrences(of: " ⏎ ", with: "\n")
    }

    /// The role the helper searches by for one a listing prints; nil for one it can't search by.
    static func searchRole(_ printed: String) -> String? {
        switch printed.lowercased() {
        case "securefield": "AXSecureTextField"
        case "indicator": "AXValueIndicator"
        case "screen": nil
        default: printed
        }
    }

    /// `select <el>` or `select <el> <option>`, from what follows the command word.
    private static func select(_ argument: String) -> Parsed {
        let start = argument.drop { $0.isWhitespace }
        if let (target, after) = elementPrefix(start), after.first?.isWhitespace == true, !after.allSatisfy(\.isWhitespace) {
            return .command(.choose(target, option: unquoted(after.trimmingCharacters(in: .whitespaces))))
        }
        return element(argument.trimmingCharacters(in: .whitespaces), for: "select").map { .command(.act(.select, element: $0, text: nil)) }
    }

    /// `set <el> <value>`, from what follows the command word.
    private static func set(_ argument: String) -> Parsed {
        let start = argument.drop { $0.isWhitespace }
        guard let (target, after) = elementPrefix(start) else {
            if isUnclosed(start) { return .problem("set needs a closing double quote after the label") }
            return .problem("set needs an element first, \(elementNeeded), then the value")
        }
        guard let separator = after.first, separator.isWhitespace, after.count > 1 else {
            return .problem("set needs a value after the element, like set \"Name\" hello or set \"Wi-Fi\" on, or set \"Name\" \"\" to empty it")
        }
        return .command(.act(.setValue, element: target, text: unquoted(String(after.dropFirst()))))
    }

    /// `click [twice] [right] [real] [cmd|shift|opt|ctrl] <target>`, from what follows the command
    /// word.
    private static func click(_ argument: String) -> Parsed {
        var rest = Substring(argument).drop { $0.isWhitespace }
        var words: Set<String> = []
        var modifiers: [String] = []
        while true {
            let word = rest.prefix { !$0.isWhitespace }
            let lowered = word.lowercased()
            if ["twice", "right", "real"].contains(lowered) {
                guard words.insert(lowered).inserted else { return .problem("click takes \(lowered) once") }
            } else if let held = heldKeys(lowered) {
                modifiers += held
            } else {
                break
            }
            rest = rest.dropFirst(word.count).drop { $0.isWhitespace }
        }
        if words.contains("twice"), words.contains("right") {
            return .problem("click takes twice or right, not both: a right-click is one click")
        }
        guard !rest.isEmpty else { return .problem("click needs a target: \(pointerTargets)") }
        guard let (target, after) = pointerTarget(rest) else { return .problem("click takes \(pointerTargets)") }
        guard after.allSatisfy(\.isWhitespace) else { return .problem("click takes one target; nothing goes after it") }
        let action: PointerAction = words.contains("twice") ? .doubleClick : words.contains("right") ? .rightClick : .click
        return .command(.click(action, target, real: words.contains("real"), modifiers: modifiers))
    }

    /// The keys `word` holds during a click or a drag, such as `cmd` or `cmd+shift`; nil when it
    /// names anything else.
    static func heldKeys(_ word: String) -> [String]? {
        let names = [
            "cmd": "cmd", "command": "cmd", "shift": "shift", "opt": "opt", "option": "opt", "alt": "opt", "ctrl": "ctrl", "control": "ctrl",
        ]
        let keys = word.split(separator: "+", omittingEmptySubsequences: false).map { names[String($0)] }
        let held = keys.compactMap(\.self)
        return held.count == keys.count ? held : nil
    }

    private static let directions = ["up", "down", "left", "right"]

    /// What `scroll` and `swipe` take: a target, a direction and how far.
    private struct Movement {
        var target: PointerTarget
        var direction: String
        var amount: Double
    }

    /// `<target> <direction> [amount]`, from what follows `verb`.
    private static func movement(_ argument: Substring, for verb: String) throws -> Movement {
        let start = argument.drop { $0.isWhitespace }
        let example = "like \(verb) \"Notes\" down"
        guard !start.isEmpty else { throw LineProblem("\(verb) needs a target, then a direction, \(example)") }
        guard let (target, after) = pointerTarget(start) else {
            let first = start.prefix { !$0.isWhitespace }.lowercased()
            if directions.contains(first) { throw LineProblem("\(verb) needs a target before the direction, \(example)") }
            throw LineProblem("\(verb) takes \(pointerTargets)")
        }
        let words = after.split(whereSeparator: \.isWhitespace)
        guard after.first?.isWhitespace == true, let direction = words.first?.lowercased() else {
            throw LineProblem("\(verb) needs a direction after the target: up, down, left or right")
        }
        guard directions.contains(direction) else { throw LineProblem("\(verb)'s direction is up, down, left or right") }
        guard words.count <= 2 else { throw LineProblem("\(verb) takes a target, a direction and an amount; nothing goes after the amount") }
        guard words.count == 2 else { return Movement(target: target, direction: direction, amount: scrollAmount) }
        guard let amount = Double(words[1]), amount.isFinite, amount > 0 else {
            throw LineProblem("\(verb)'s amount is a positive number of points, like \(verb) \"Notes\" down 300")
        }
        return Movement(target: target, direction: direction, amount: amount)
    }

    /// `scroll [real] <target> <direction> [amount]`, from what follows the command word.
    private static func scroll(_ argument: String) -> Parsed {
        var rest = Substring(argument).drop { $0.isWhitespace }
        let first = rest.prefix { !$0.isWhitespace }
        let real = first.lowercased() == "real"
        if real { rest = rest.dropFirst(first.count) }
        return parsed {
            let moved = try movement(rest, for: "scroll")
            switch moved.direction {
            case "up": return .scroll(moved.target, dx: 0, dy: moved.amount, real: real)
            case "down": return .scroll(moved.target, dx: 0, dy: -moved.amount, real: real)
            case "left": return .scroll(moved.target, dx: moved.amount, dy: 0, real: real)
            default: return .scroll(moved.target, dx: -moved.amount, dy: 0, real: real)
            }
        }
    }

    /// `swipe <target> <direction> [amount]`, from what follows the command word.
    private static func swipe(_ argument: String) -> Parsed {
        parsed {
            let moved = try movement(Substring(argument), for: "swipe")
            switch moved.direction {
            case "up": return .swipe(moved.target, dx: 0, dy: -moved.amount)
            case "down": return .swipe(moved.target, dx: 0, dy: moved.amount)
            case "left": return .swipe(moved.target, dx: -moved.amount, dy: 0)
            default: return .swipe(moved.target, dx: moved.amount, dy: 0)
            }
        }
    }

    /// `drag [cmd|shift|opt|ctrl] <target> to <target> [in <window or app>]`, from what follows the command word.
    private static func drag(_ argument: String) -> Parsed {
        var start = Substring(argument).drop { $0.isWhitespace }
        var modifiers: [String] = []
        while let held = heldKeys(start.prefix { !$0.isWhitespace }.lowercased()) {
            modifiers += held
            start = start.drop { !$0.isWhitespace }.drop { $0.isWhitespace }
        }
        let example = "like drag \"Report\" to \"Trash\""
        guard !start.isEmpty else { return .problem("drag needs two targets, \(example)") }
        guard let (from, after) = pointerTarget(start) else { return .problem("drag takes \(pointerTargets)") }
        let words = after.drop { $0.isWhitespace }
        let joiner = words.prefix { !$0.isWhitespace }
        guard after.first?.isWhitespace == true, joiner.lowercased() == "to" else {
            return .problem("drag needs to between its two targets, \(example)")
        }
        let second = words.dropFirst(joiner.count)
        let destination = second.drop { $0.isWhitespace }
        guard !destination.isEmpty else { return .problem("drag needs a target after to, \(example)") }
        guard second.first?.isWhitespace == true, let (to, end) = pointerTarget(destination) else {
            return .problem("drag takes \(pointerTargets)")
        }
        let rest = end.trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return .command(.drag(from, to: to, modifiers: modifiers)) }
        let place = unquoted(rest.dropFirst(2).trimmingCharacters(in: .whitespaces))
        guard end.first?.isWhitespace == true, rest.prefix(3).lowercased() == "in ", !place.isEmpty else {
            return .problem("drag takes two targets; after the second goes only in and the window or app it is in")
        }
        return .command(.drag(from, to: to, modifiers: modifiers, place: place))
    }

    /// The pointer target `text` starts with, and what follows it: a point `x,y`, or an element in
    /// any form a listing prints; nil when it starts with neither.
    static func pointerTarget(_ text: Substring) -> (PointerTarget, Substring)? {
        if let (point, after) = point(text) { return (.point(point), after) }
        return elementPrefix(text).map { (.element($0), $1) }
    }

    /// The point `x,y` `text` starts with, spaces allowed around the comma, and what follows it;
    /// nil when it doesn't start with one.
    private static func point(_ text: Substring) -> (Point, Substring)? {
        func number(_ text: Substring) -> (Double, Substring)? {
            let digits = text.prefix { ($0.isASCII && $0.isNumber) || $0 == "." }
            guard digits.contains(where: \.isNumber), let value = Double(digits) else { return nil }
            return (value, text.dropFirst(digits.count))
        }
        guard let (x, afterX) = number(text) else { return nil }
        let comma = afterX.drop { $0 == " " || $0 == "\t" }
        guard comma.first == "," else { return nil }
        guard let (y, afterY) = number(comma.dropFirst().drop { $0 == " " || $0 == "\t" }) else { return nil }
        guard afterY.first?.isWhitespace ?? true else { return nil }
        return (Point(x: x, y: y), afterY)
    }

    /// The label inside the double quotes `text` starts with, unescaped, and what follows the
    /// closing quote; nil when there is none.
    static func quotedLabel<S: StringProtocol>(_ text: S) -> (String, Substring)? {
        let inner = Substring(text).dropFirst()
        var index = inner.startIndex
        while index < inner.endIndex {
            let character = inner[index]
            if character == "\\" {
                index = inner.index(after: index)
                if index < inner.endIndex { index = inner.index(after: index) }
                continue
            }
            if character == "\"" {
                return (unescaped(String(inner[inner.startIndex..<index]), escapes: labelEscapes), inner[inner.index(after: index)...])
            }
            index = inner.index(after: index)
        }
        return nil
    }

    /// A line's text exactly as it is written, unless the whole of it, spaces at its ends aside, is
    /// one string in double quotes: then what is inside them, unescaped.
    static func unquoted(_ text: String) -> String {
        wholeQuoted(text) ?? text
    }

    /// What is inside the double quotes when `text`, spaces at its ends aside, is one string in
    /// them, unescaped; nil when it is anything else.
    static func wholeQuoted(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.first == "\"", let (_, after) = quotedLabel(trimmed), after.isEmpty else { return nil }
        return unescaped(String(trimmed.dropFirst().dropLast()), escapes: textEscapes)
    }

    private static let textEscapes: [Character: Character] = ["n": "\n", "t": "\t", "\"": "\"", "\\": "\\"]
    private static let labelEscapes: [Character: Character] = ["\"": "\"", "\\": "\\"]

    /// `text` with each backslash and a character in `escapes` replaced; any other backslash stays.
    private static func unescaped(_ text: String, escapes: [Character: Character]) -> String {
        var result = ""
        var characters = text.makeIterator()
        var pending: Character? = characters.next()
        while let character = pending {
            pending = characters.next()
            guard character == "\\", let next = pending, let replacement = escapes[next] else {
                result.append(character)
                continue
            }
            result.append(replacement)
            pending = characters.next()
        }
        return result
    }

    /// The one element of a command, or what was wrong with it.
    enum ParsedTarget {
        case target(Target)
        case problem(String)

        func map(_ command: (Target) -> Parsed) -> Parsed {
            switch self {
            case .target(let target): command(target)
            case .problem(let message): .problem(message)
            }
        }
    }
}

extension LiveLines {
    /// A whole line: the mark, a space and `text`, with every newline or carriage return in it
    /// written `\n`.
    public static func line(_ mark: Mark, _ text: String) -> String {
        var flat = ""
        var afterReturn = false
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\r":
                flat += "\\n"
                afterReturn = true
                continue
            case "\n":
                if !afterReturn { flat += "\\n" }
            default:
                flat.unicodeScalars.append(scalar)
            }
            afterReturn = false
        }
        return mark.rawValue + " " + flat
    }

    /// An element as a listing shows it: `e12 button "Save" disabled`.
    public static func element(_ node: UINode) -> String {
        Render.node(node, lean: true)
    }

    /// A snapshot as one listing: its elements depth first, leaving out those with no label and
    /// no value that only hold others unless they are selected rows, then its notices.
    public static func listing(_ result: SnapshotMethod.Result) -> String {
        var elements: [String] = []
        func visit(_ node: UINode) {
            if node.label != nil || node.value != nil || node.children.isEmpty || isSelectedRow(node) { elements.append(element(node)) }
            node.children.forEach(visit)
        }
        visit(result.root)
        var parts = Array(elements.prefix(listingLimit))
        if elements.count > listingLimit { parts.append("(+\(elements.count - listingLimit) more; look <el> lists inside one element)") }
        if parts.isEmpty { parts.append("nothing listed") }
        parts += messages(result.notices).map { "(note: \($0))" }
        return parts.joined(separator: " | ")
    }

    /// Whether `node` is a selected row, which a listing shows though it has no label or value.
    static func isSelectedRow(_ node: UINode) -> Bool {
        node.role == "AXRow" && node.selected == true
    }

    /// One change: `e7 text "0" → "1"`, `+ e45 sheet "Save"`, `- e12 button "OK"`.
    public static func change(_ change: UIChange) -> String {
        switch change.kind {
        case "added": return "+ " + element(change.node)
        case "removed": return "- " + element(change.node)
        default:
            guard change.before != nil else { return element(change.node) }
            let worded = Render.change(change, escaped: true)
            return worded.hasPrefix("~ ") ? String(worded.dropFirst(2)) : worded
        }
    }

    /// Changes joined with `; `, at most `changeLimit` and then how many more; nil when there are
    /// none.
    public static func changes(_ changes: [UIChange], more: Int) -> String? {
        let left = max(0, changes.count - changeLimit) + more
        var text = changes.prefix(changeLimit).map(change).joined(separator: "; ")
        if left > 0 { text += (text.isEmpty ? "" : " ") + "(+\(left) more; look)" }
        return text.isEmpty ? nil : text
    }

    /// The kinds of notice live lines leave out.
    static let unwrittenNotices: Set<String> = ["notFrontmost", "outsideTree", "frontRestored", "cursor", "scaled"]

    /// The messages of the notices a line shows, in the live wording.
    static func messages(_ notices: [Notice]) -> [String] {
        notices.filter { !unwrittenNotices.contains($0.kind) }.map(message)
    }

    /// The live wording of the notices that come up most, by kind.
    static let noticeWording = [
        "editing": "nothing else in the window took it: if it should show elsewhere, key tab or key return ends the editing",
        "fieldHoldsText": "nothing else changed, but the field now holds the text",
        "fieldUnreadable": "the field's value can't be read",
        "unconfirmed": "the app didn't confirm it; it may be showing a dialog",
        "changedOutOfView": "elements out of view changed",
        "pixelsOnly": "only the window's pixels changed",
        "focusUnknown": "it isn't known what has the focus, so the keys went to the window",
        "backgroundUnconfirmed": "nothing visible changed after the background click; it may still have worked. If it didn't, click real uses the real mouse",
        "backgroundNoEffect": "the real mouse was used",
        "backgroundOff": "the real mouse was used: background clicks are turned off",
        "partialList": "it holds a list, and only part of its items; read the list itself to read it to its end",
        "launchArgumentsIgnored": "its options weren't applied: quit it first, or add new",
    ]

    /// A notice's message in the live wording: wording of its own for the common kinds and for a
    /// click that skipped the background (by why), the helper's message without the commands it
    /// names for a listing's notes, and otherwise the helper's message.
    static func message(_ notice: Notice) -> String {
        if let wording = noticeWording[notice.kind] { return wording }
        switch notice.kind {
        case "backgroundSkipped":
            guard notice.message.hasPrefix("Text fields") else { return "the real mouse was used, as sheets don't take background clicks" }
            return "the real mouse was used, as text fields don't take background clicks; set <el> <text> puts text in one without a click"
        case "offscreen":
            let count = notice.message.prefix { $0 != ";" }
            return count + "; a label still finds them"
        case "rowsOutOfView":
            guard let end = notice.message.range(of: ". ") else { return notice.message }
            return notice.message[..<end.upperBound] + "read <ref> on the table gives every row"
        default:
            return notice.message
        }
    }

    /// The item for where the keyboard focus went: `focus is now in e12 textfield "notes.txt",
    /// with "notes" selected`.
    static func focus(_ focus: FocusMove) -> String {
        var text = "focus is now in " + element(focus.element)
        if let selected = focus.selectedText, !selected.isEmpty { text += ", with \(Render.quote(selected, limit: 40, escaped: true)) selected" }
        return text
    }

    /// The items of a reply or a later line: its changes, where the focus went, then its notices.
    static func items(changes: [UIChange], more: Int, focus: FocusMove?, notices: [Notice]) -> [String] {
        [self.changes(changes, more: more), focus.map(self.focus)].compactMap { $0 } + messages(notices)
    }

    /// The items of a reply: what a set element holds when that isn't as asked, then the changes
    /// so far, where the focus went and the notices, and what a drag changed in the other window
    /// it ended in.
    static func items(_ result: ActionResult) -> [String] {
        let held = HeldValue.stated(in: result.performed).map { $0 + (result.effect == "unverifiable" ? ", not what was asked: check it" : "") }
        let there = result.destination.flatMap { there in
            changes(there.changes, more: there.moreChanges).map { "in window \(there.window.id) \(Render.quote(there.window.title, limit: 80, escaped: true)): \($0)" }
        }
        return [held].compactMap { $0 } + items(changes: result.changes, more: result.moreChanges, focus: result.focus, notices: result.notices)
            + [there].compactMap { $0 }
    }

    /// The reply to an action: its `items`, or with none of them, the verdict of an action that
    /// answered once, or `ok`.
    public static func reply(_ result: ActionResult) -> String {
        let parts = items(result)
        if !parts.isEmpty { return parts.joined(separator: "; ") }
        guard result.following != true else { return "ok" }
        return verdict(result.effect) ?? "ok"
    }

    /// The reply to a window action: its `items`, and the verdict when its effect wasn't seen.
    static func windowReply(_ result: ActionResult) -> String {
        let parts = items(result) + [verdict(result.effect)].compactMap { $0 }
        return parts.isEmpty ? "ok" : parts.joined(separator: "; ")
    }

    /// Whether a reply shows a change, a focus that moved or a notice.
    public static func reports(_ result: ActionResult) -> Bool {
        !items(result).isEmpty
    }

    /// Whether a later line shows a change, a focus that moved or a notice.
    public static func reports(_ later: LaterChanges) -> Bool {
        !items(changes: later.changes, more: later.moreChanges, focus: later.focus, notices: later.notices).isEmpty
    }

    /// A line that followed an action's reply: its changes, where the focus went and its new
    /// notices; on the last line of a wait that wasn't cut, when nothing has been `reported` for
    /// the action, the verdict instead. Nil when there is nothing to say.
    public static func later(_ later: LaterChanges, reported: Bool) -> String? {
        let parts = items(changes: later.changes, more: later.moreChanges, focus: later.focus, notices: later.notices)
        if !parts.isEmpty { return parts.joined(separator: "; ") }
        guard later.done, later.cut != true, !reported, later.effect != "confirmed" else { return nil }
        return verdict(later.effect) ?? "no change seen in the window"
    }

    /// The live wording of an effect that isn't confirmed; nil for any other effect.
    static func verdict(_ effect: String?) -> String? {
        switch effect {
        case "noChange": "no change seen in the window"
        case "unverifiable": "no change seen in the window; it may still have worked"
        default: nil
        }
    }

    /// The reply to `read`: a table's columns and rows, else the element's text, else its whole
    /// value, else its whole label, else the element; cut at `readLimit` characters.
    /// What it couldn't show follows.
    public static func read(_ result: ReadMethod.Result) -> String {
        let whole: String
        if let table = result.table {
            let rows = (table.columns.isEmpty ? [] : [table.columns]) + table.rows
            whole = rows.isEmpty ? "no rows" : rows.map { $0.joined(separator: " | ") }.joined(separator: "; ")
        } else if let text = result.text, !text.isEmpty {
            whole = text
        } else if let value = result.element.value, !value.isEmpty {
            whole = value
        } else if let label = result.element.label, !label.isEmpty {
            whole = label
        } else {
            whole = element(result.element)
        }
        let shown = whole.count > readLimit ? String(whole.prefix(readLimit)) + "…(+\(whole.count - readLimit) more characters)" : whole
        return ([shown] + partial(result).map { "(note: \($0))" }).joined(separator: " ")
    }

    /// How long the helper waits between two looks, in milliseconds: a wait that ended sooner ended
    /// at the first.
    static let firstLook = 200

    /// The reply to `wait` for a text or an element: the element found, `gone`, or why it failed.
    public static func wait(_ result: WaitMethod.Result, for target: Target, gone: Bool = false) -> (failed: Bool, text: String) {
        guard result.satisfied else {
            let seconds = Int((Double(result.milliseconds) / 1000).rounded())
            let notes = messages(result.notices ?? []).map { "; \($0)" }.joined()
            return (true, "\(target.written) \(gone ? "is still there after" : "didn't show in") \(seconds) s\(notes)")
        }
        guard gone else { return (false, result.node.map(element) ?? "found") }
        return (false, result.milliseconds < firstLook ? "gone; it wasn't there at the first look" : "gone")
    }

    /// The reply to `see`: `picture`, the file at `path` or, with no path, the picture itself as a
    /// data URL, its size, then its notices.
    public static func picture(_ result: ScreenshotMethod.Result, path: String?) -> String {
        picture(result, place: path ?? "data:image/png;base64," + result.pngBase64)
    }

    /// The reply to `see` when the picture goes to the session's owner: `picture`, its size, then
    /// its notices.
    public static func picture(_ result: ScreenshotMethod.Result) -> String {
        picture(result, place: nil)
    }

    private static func picture(_ result: ScreenshotMethod.Result, place: String?) -> String {
        let words = ["picture", place, "\(result.width)x\(result.height)"].compactMap(\.self).joined(separator: " ")
        return ([words] + messages(result.notices)).joined(separator: "; ")
    }

    /// A failure's message on one line, at most `failureLimit` characters.
    public static func failure(_ error: RPCError) -> String {
        failure(message: error.message)
    }

    /// A failure's message on one line as `failure` gives it, `adding` after it within
    /// `failureLimit` characters; a ref from before the helper restarted whose letters aren't
    /// `refLetters`, the letters the refs of the last listing start with, is said to be no ref here.
    public static func failure(_ error: RPCError, refLetters: String?, adding: String? = nil) -> String {
        if let refLetters, let middle = error.message.range(of: RefAdvice.staleMiddle) {
            let ref = String(error.message[..<middle.lowerBound])
            if isRef(ref), Self.refLetters(ref) != refLetters {
                return "\(ref) isn't a ref here: refs start with \(refLetters) now. look lists them." + (adding ?? "")
            }
        }
        guard let adding else { return failure(error) }
        let message = failure(error)
        guard message.count + adding.count > failureLimit else { return message + adding }
        return String(message.prefix(max(failureLimit - adding.count - 1, 0))) + "…" + adding
    }

    /// The letters a ref starts with: `x` for `x1714`; nil for what isn't a ref.
    public static func refLetters(_ ref: String) -> String? {
        isRef(ref) ? String(ref.prefix { $0.isLetter }) : nil
    }

    /// The live wording of the helper's closing advice, which names commands the live lines don't
    /// have.
    static let advice = [
        (SelectorAdvice.nothingMatches, "look lists what is there."),
        (SelectorAdvice.severalMatch, "Use one of these refs."),
        ("; `find --role tab` searches it too.", "."),
        ("Try `find` or `snapshot` to see what's there.", "look lists what is there."),
    ]

    /// The ending of the message for real input stopped because the user moved the mouse, typed,
    /// or the app left the front.
    static let stoppedPartway = "so the action stopped partway."

    /// What a failure that ends with `stoppedPartway` says after it.
    static let waitAMoment = " Wait a moment before writing it again."

    /// A message on one line, at most `failureLimit` characters, its closing advice in the live
    /// wording; real input stopped by the user also says to wait a moment.
    public static func failure(message: String) -> String {
        var message = withoutCommandAdvice(refMessage(message) ?? message)
        if let (helper, live) = advice.first(where: { message.hasSuffix($0.0) }) {
            message = String(message.dropLast(helper.count)) + live
        }
        if message.hasSuffix(stoppedPartway) { message += waitAMoment }
        let flat = message.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }.joined(separator: " ")
        guard flat.count > failureLimit else { return flat }
        return String(flat.prefix(failureLimit - 1)) + "…"
    }

    /// `message` without a sentence telling the reader to run the `apps` command, which a live
    /// session has no line for: one that starts with "Run `" and names `apps`.
    static func withoutCommandAdvice(_ message: String) -> String {
        guard let start = message.range(of: "Run `") else { return message }
        let rest = message[start.lowerBound...]
        let end = rest.range(of: ". ").map(\.lowerBound).map { rest.index(after: $0) } ?? rest.endIndex
        let sentence = rest[..<end]
        guard sentence.contains(" apps`") else { return message }
        let before = message[..<start.lowerBound].trimmingCharacters(in: .whitespaces)
        let after = message[end...].trimmingCharacters(in: .whitespaces)
        return [before, after].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The live wording of the helper's message for a ref that is unknown, from before the helper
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

    /// The key that starts an app's shortcuts: `cmd` on the Mac, `ctrl` elsewhere.
    static var shortcutKey: String {
        #if os(macOS)
        "cmd"
        #else
        "ctrl"
        #endif
    }

    /// The shortcut the examples show.
    static var exampleShortcut: String { shortcutKey + "+s" }
}
