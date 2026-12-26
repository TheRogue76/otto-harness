import Foundation
import HarnessProtocol

/// The lines of `otto live`: what a host writes, parsed into commands, and what Otto writes back,
/// one line each.
public enum LiveLines {
    /// An element a command names: a ref from a listing or a change, or a label to find.
    public enum Target: Equatable, Sendable {
        case ref(String)
        case label(String)

        /// The selector the helper takes for it.
        public var selector: ElementSelector {
            switch self {
            case .ref(let ref): ElementSelector(ref: ref)
            case .label(let label): ElementSelector(text: label)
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
        /// Lists the window, or only what is inside the element with this ref.
        case look(root: String?)
        /// Takes a picture of the window, or only of one element.
        case see(Target?)
        /// Presses, selects, sets, types or sends a key: `press`, `select` and `setValue` name an
        /// element, `setValue`, `type` and `key` carry text.
        case act(ElementAction, element: Target?, text: String?)
        /// Chooses from the menu bar, down this path of titles.
        case menu([String])
        /// Reads one element whole.
        case read(Target)
        /// Waits for this text to show in the window.
        case waitFor(String)
        /// Waits until the last action's wait has ended.
        case waitUntilSettled
        /// Clicks once, twice or with the right button, with the real mouse when `real`.
        case click(PointerAction, PointerTarget, real: Bool)
        /// Scrolls over a target by these amounts, as `pointer` takes them: positive `dx` left,
        /// positive `dy` up.
        case scroll(PointerTarget, dx: Double, dy: Double)
        /// Drags from one target onto another.
        case drag(PointerTarget, to: PointerTarget)
        /// `press` with a key's name and no quotes: presses the element whose label is exactly
        /// that, or sends the key when there is none.
        case pressKey(String)

        /// Whether the command only reads the window, so running it again changes nothing.
        public var onlyReads: Bool {
            switch self {
            case .look, .see, .read, .waitFor, .waitUntilSettled: true
            case .act, .menu, .click, .scroll, .drag, .pressKey: false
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
    public static let commandWords = ["look", "see", "press", "select", "set", "type", "key", "click", "scroll", "drag", "menu", "read", "wait"]

    /// The reply to each line read behind one that failed.
    public static let notRun = "not run: the line before it failed"

    /// Most elements a listing holds.
    public static let listingLimit = 200

    /// Most changes a reply or a later line holds.
    public static let changeLimit = 12

    /// Most characters a `read` reply holds.
    public static let readLimit = 2_000

    /// Most characters a failure's message holds.
    public static let failureLimit = 400

    private static let elementNeeded = "a ref from a listing or a label in double quotes"

    private static let pointerTargets = "a ref, a label in double quotes, or a point like 120,45"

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

        /// The window's point at the middle of the picture's pixel `point`.
        public func windowPoint(_ point: Point) -> Point {
            let across = horizontal > 0 ? horizontal : 1
            let down = vertical > 0 ? vertical : 1
            return Point(x: (point.x + 0.5) / across + corner.x, y: (point.y + 0.5) / down + corner.y)
        }
    }

    /// How far `scroll` goes when no amount is given, in points.
    public static let scrollAmount: Double = 300

    /// What one line of a host's input says.
    public static func parse(_ line: String) -> Parsed {
        var text = Substring(line)
        if text.hasSuffix("\r") { text = text.dropLast() }
        text = text.drop { $0.isWhitespace }
        guard !text.isEmpty else { return .blank }
        if text.first == ":" {
            let rest = text.dropFirst().drop { $0.isWhitespace }
            if commandWords.contains(String(rest.prefix { !$0.isWhitespace }).lowercased()) { return parse(String(rest)) }
        }
        let word = String(text.prefix { !$0.isWhitespace })
        let rest = text.dropFirst(word.count)
        let argument: String? = rest.isEmpty ? nil : String(rest.dropFirst())
        let trimmed = argument?.trimmingCharacters(in: .whitespaces) ?? ""
        switch word.lowercased() {
        case "look":
            if trimmed.isEmpty { return .command(.look(root: nil)) }
            let root = unbracketed(trimmed)
            if isRef(root) { return .command(.look(root: root)) }
            return .problem("look takes nothing, or a ref from a listing to list inside one element")
        case "see":
            if trimmed.isEmpty { return .command(.see(nil)) }
            return element(unbracketed(trimmed), for: "see").map { .command(.see($0)) }
        case "press":
            let pressed = unbracketed(trimmed)
            if pressed.first != "\"", !isRef(pressed), isKey(pressed) { return .command(.pressKey(pressed)) }
            return element(pressed, for: "press").map { .command(.act(.press, element: $0, text: nil)) }
        case "select":
            return element(unbracketed(trimmed), for: "select").map { .command(.act(.select, element: $0, text: nil)) }
        case "read":
            return element(unbracketed(trimmed), for: "read").map { .command(.read($0)) }
        case "set":
            return set(argument ?? "")
        case "type":
            guard let argument, !argument.isEmpty else { return .problem("type needs the text to type, like type hello") }
            return .command(.act(.type, element: nil, text: unquoted(argument)))
        case "key":
            guard !trimmed.isEmpty else { return .problem("key needs a key or shortcut, like return or \(exampleShortcut)") }
            return .command(.act(.key, element: nil, text: trimmed))
        case "menu":
            let bare = trimmed.count >= 2 && trimmed.hasPrefix("<") && trimmed.hasSuffix(">") ? String(trimmed.dropFirst().dropLast()) : trimmed
            let path = bare.split(separator: ">", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard !bare.trimmingCharacters(in: .whitespaces).isEmpty, !path.contains(where: \.isEmpty) else {
                return .problem("menu needs menu titles separated by >, like menu File > Save")
            }
            return .command(.menu(path))
        case "click":
            return click(argument ?? "")
        case "scroll":
            return scroll(argument ?? "")
        case "drag":
            return drag(argument ?? "")
        case "wait":
            guard let argument, !argument.isEmpty, !isPause(trimmed) else { return .command(.waitUntilSettled) }
            let wanted = unquoted(argument)
            guard !wanted.isEmpty else { return .problem("wait needs the text to wait for, like wait Saved") }
            return .command(.waitFor(wanted))
        default:
            let list = commandWords.dropLast().joined(separator: ", ") + " and " + (commandWords.last ?? "")
            return .problem("\"\(word)\" isn't a command; the commands are \(list)")
        }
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

    /// The one element of `press`, `select` or `read`: a ref, a quoted label, or any other text as
    /// a label.
    private static func element(_ argument: String, for command: String) -> ParsedTarget {
        guard !argument.isEmpty else { return .problem("\(command) needs an element: \(elementNeeded)") }
        if argument.first == "\"" {
            guard let (label, after) = quotedLabel(argument) else {
                return .problem("\(command) needs a closing double quote after the label")
            }
            guard after.allSatisfy(\.isWhitespace) else {
                return .problem("\(command) takes one element; nothing goes after the label's closing quote")
            }
            return .target(.label(label))
        }
        let first = String(argument.prefix { !$0.isWhitespace })
        if isRef(first) {
            guard first == argument else { return .problem("\(command) takes one element; nothing goes after \(first)") }
            return .target(.ref(first))
        }
        return .target(.label(argument))
    }

    /// An element written in angle brackets, `<e12>` or `<"Save">`, without them; anything else
    /// as it is.
    static func unbracketed(_ argument: String) -> String {
        guard argument.count >= 2, argument.hasPrefix("<"), argument.hasSuffix(">") else { return argument }
        let inner = argument.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
        if isRef(inner) { return inner }
        if inner.first == "\"", let (_, after) = quotedLabel(inner), after.allSatisfy(\.isWhitespace) { return inner }
        return argument
    }

    /// The element `<e3>` or `<"Name">` at the start of `text`, and what follows its closing
    /// bracket; nil when it doesn't start with one.
    private static func bracketedElement(_ text: Substring) -> (Target, Substring)? {
        guard text.first == "<" else { return nil }
        let inner = text.dropFirst()
        if inner.first == "\"" {
            guard let (label, after) = quotedLabel(inner), after.first == ">" else { return nil }
            return (.label(label), after.dropFirst())
        }
        let ref = String(inner.prefix { $0 != ">" && !$0.isWhitespace })
        let after = inner.dropFirst(ref.count)
        guard isRef(ref), after.first == ">" else { return nil }
        return (.ref(ref), after.dropFirst())
    }

    /// `set <el> <text>`, from what follows the command word.
    private static func set(_ argument: String) -> Parsed {
        let start = argument.drop { $0.isWhitespace }
        let target: Target
        let after: Substring
        if let (bracketed, rest) = bracketedElement(start) {
            target = bracketed
            after = rest
        } else if start.first == "\"" {
            guard let (label, rest) = quotedLabel(start) else { return .problem("set needs a closing double quote after the label") }
            target = .label(label)
            after = rest
        } else {
            let first = String(start.prefix { !$0.isWhitespace })
            guard isRef(first) else { return .problem("set needs an element first, \(elementNeeded), then the text") }
            target = .ref(first)
            after = start.dropFirst(first.count)
        }
        guard let separator = after.first, separator.isWhitespace, after.count > 1 else {
            return .problem("set needs text after the element, like set \"Name\" hello, or set \"Name\" \"\" to empty it")
        }
        return .command(.act(.setValue, element: target, text: unquoted(String(after.dropFirst()))))
    }

    /// `click [twice] [right] [real] <target>`, from what follows the command word.
    private static func click(_ argument: String) -> Parsed {
        var rest = Substring(argument).drop { $0.isWhitespace }
        var words: Set<String> = []
        while true {
            let word = rest.prefix { !$0.isWhitespace }
            let lowered = word.lowercased()
            guard ["twice", "right", "real"].contains(lowered) else { break }
            guard words.insert(lowered).inserted else { return .problem("click takes \(lowered) once") }
            rest = rest.dropFirst(word.count).drop { $0.isWhitespace }
        }
        if words.contains("twice"), words.contains("right") {
            return .problem("click takes twice or right, not both: a right-click is one click")
        }
        guard !rest.isEmpty else { return .problem("click needs a target: \(pointerTargets)") }
        guard let (target, after) = pointerTarget(rest) else { return .problem("click takes \(pointerTargets)") }
        guard after.allSatisfy(\.isWhitespace) else { return .problem("click takes one target; nothing goes after it") }
        let action: PointerAction = words.contains("twice") ? .doubleClick : words.contains("right") ? .rightClick : .click
        return .command(.click(action, target, real: words.contains("real")))
    }

    private static let scrollDirections = ["up", "down", "left", "right"]

    /// `scroll <target> <direction> [amount]`, from what follows the command word.
    private static func scroll(_ argument: String) -> Parsed {
        let start = Substring(argument).drop { $0.isWhitespace }
        let example = "like scroll \"Notes\" down"
        guard !start.isEmpty else { return .problem("scroll needs a target, then a direction, \(example)") }
        guard let (target, after) = pointerTarget(start) else {
            let first = start.prefix { !$0.isWhitespace }.lowercased()
            if scrollDirections.contains(first) { return .problem("scroll needs a target before the direction, \(example)") }
            return .problem("scroll takes \(pointerTargets)")
        }
        let words = after.split(whereSeparator: \.isWhitespace)
        guard after.first?.isWhitespace == true, let direction = words.first?.lowercased() else {
            return .problem("scroll needs a direction after the target: up, down, left or right")
        }
        guard scrollDirections.contains(direction) else { return .problem("scroll's direction is up, down, left or right") }
        guard words.count <= 2 else { return .problem("scroll takes a target, a direction and an amount; nothing goes after the amount") }
        var amount = scrollAmount
        if words.count == 2 {
            guard let given = Double(words[1]), given.isFinite, given > 0 else {
                return .problem("scroll's amount is a positive number of points, like scroll \"Notes\" down 300")
            }
            amount = given
        }
        switch direction {
        case "up": return .command(.scroll(target, dx: 0, dy: amount))
        case "down": return .command(.scroll(target, dx: 0, dy: -amount))
        case "left": return .command(.scroll(target, dx: amount, dy: 0))
        default: return .command(.scroll(target, dx: -amount, dy: 0))
        }
    }

    /// `drag <target> to <target>`, from what follows the command word.
    private static func drag(_ argument: String) -> Parsed {
        let start = Substring(argument).drop { $0.isWhitespace }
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
        guard end.allSatisfy(\.isWhitespace) else { return .problem("drag takes two targets; nothing goes after the second") }
        return .command(.drag(from, to: to))
    }

    /// The pointer target `text` starts with, and what follows it: a ref, a label in double
    /// quotes, either in angle brackets, or a point `x,y`; nil when it starts with none of them.
    static func pointerTarget(_ text: Substring) -> (PointerTarget, Substring)? {
        if let (target, after) = bracketedElement(text) { return (.element(target), after) }
        if text.first == "\"" {
            guard let (label, after) = quotedLabel(text) else { return nil }
            return (.element(.label(label)), after)
        }
        if let (point, after) = point(text) { return (.point(point), after) }
        let word = String(text.prefix { !$0.isWhitespace })
        guard isRef(word) else { return nil }
        return (.element(.ref(word)), text.dropFirst(word.count))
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
    private static func quotedLabel<S: StringProtocol>(_ text: S) -> (String, Substring)? {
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

    /// The text of `set`, `type` or `wait`: one pair of surrounding double quotes taken off, then
    /// unescaped.
    static func unquoted(_ text: String) -> String {
        var inner = Substring(text)
        if inner.count >= 2, inner.first == "\"", inner.last == "\"" { inner = inner.dropFirst().dropLast() }
        return unescaped(String(inner), escapes: textEscapes)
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

    /// An element of `press`, `select` or `read`, or what was wrong with it.
    private enum ParsedTarget {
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
        if elements.count > listingLimit { parts.append("(+\(elements.count - listingLimit) more; look <ref> lists inside one element)") }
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
            let worded = Render.change(change)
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
        "editing": "not kept until editing ends: key tab or key return",
        "fieldHoldsText": "nothing else changed, but the field now holds the text",
        "fieldUnreadable": "the field's value can't be read",
        "unconfirmed": "the app didn't confirm it; it may be showing a dialog",
        "changedOutOfView": "elements out of view changed",
        "pixelsOnly": "only the window's pixels changed",
        "focusUnknown": "it isn't known what has the focus, so the keys went to the window",
        "backgroundUnconfirmed": "nothing visible changed after the background click; it may still have worked. If it didn't, click real uses the real mouse",
        "backgroundNoEffect": "the real mouse was used",
        "backgroundOff": "the real mouse was used: background clicks are turned off",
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
        case "valueReverted":
            return notice.message + " The app put it back: press it and type, or choose the value from its list"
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
        if let selected = focus.selectedText, !selected.isEmpty { text += ", with \(Render.quote(selected, limit: 40)) selected" }
        return text
    }

    /// The items of a reply or a later line: its changes, where the focus went, then its notices.
    static func items(changes: [UIChange], more: Int, focus: FocusMove?, notices: [Notice]) -> [String] {
        [self.changes(changes, more: more), focus.map(self.focus)].compactMap { $0 } + messages(notices)
    }

    /// The items of a reply: what a set element holds when that isn't as asked, then the changes
    /// so far, where the focus went and the notices.
    static func items(_ result: ActionResult) -> [String] {
        let held = HeldValue.stated(in: result.performed).map { $0 + (result.effect == "unverifiable" ? ", not what was asked: check it" : "") }
        return [held].compactMap { $0 } + items(changes: result.changes, more: result.moreChanges, focus: result.focus, notices: result.notices)
    }

    /// The reply to an action: its `items`, or with none of them, the verdict of an action that
    /// answered once, or `ok`.
    public static func reply(_ result: ActionResult) -> String {
        let parts = items(result)
        if !parts.isEmpty { return parts.joined(separator: "; ") }
        guard result.following != true else { return "ok" }
        return verdict(result.effect) ?? "ok"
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

    /// The reply to `read`: the element's text, else its table's rows, else its whole value, else
    /// its whole label, else the element; cut at `readLimit` characters.
    public static func read(_ result: ReadMethod.Result) -> String {
        let whole: String
        if let text = result.text, !text.isEmpty {
            whole = text
        } else if let table = result.table {
            let rows = (table.columns.isEmpty ? [] : [table.columns]) + table.rows
            whole = rows.isEmpty ? "no rows" : rows.map { $0.joined(separator: " | ") }.joined(separator: "; ")
        } else if let value = result.element.value, !value.isEmpty {
            whole = value
        } else if let label = result.element.label, !label.isEmpty {
            whole = label
        } else {
            whole = element(result.element)
        }
        guard whole.count > readLimit else { return whole }
        return String(whole.prefix(readLimit)) + "…(+\(whole.count - readLimit) more characters)"
    }

    /// The reply to `wait <text>`: the element found, or why it failed.
    public static func wait(_ result: WaitMethod.Result, text: String) -> (failed: Bool, text: String) {
        guard result.satisfied else {
            let seconds = Int((Double(result.milliseconds) / 1000).rounded())
            return (true, "\"\(text)\" didn't show in \(seconds) s")
        }
        return (false, result.node.map(element) ?? "found")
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

    /// The shortcut the examples show: `cmd+s` on the Mac, `ctrl+s` elsewhere.
    static var exampleShortcut: String {
        #if os(macOS)
        "cmd+s"
        #else
        "ctrl+s"
        #endif
    }

    /// The command list for a model's prompt, as `otto live --describe` prints it.
    public static var describe: String { describe(pictures: false) }

    /// The command list for a model's prompt, with the lines about pictures when `pictures`, as
    /// `otto live --describe --pictures` prints it.
    public static func describe(pictures: Bool) -> String {
        ([opening] + commandLines(pictures: pictures) + [elementSentence, replySentence]).joined(separator: "\n")
    }

    /// The first line of the command list.
    static let opening = "You operate one app window by writing commands, one per line, and nothing else. Each line gets one line back."

    /// One line of the command list: a command's form, padded, and what it does; `pictures` when it
    /// is one of the lines about pictures.
    struct CommandHelp {
        var form: String
        var meaning: String
        var pictures = false

        /// The line as the list shows it.
        var line: String {
            form.padding(toLength: max(form.count, 17), withPad: " ", startingAt: 0) + " " + meaning
        }

        /// The command word it starts with.
        var word: String { String(form.prefix { $0 != " " }) }
    }

    /// Every line of the command list, in order.
    static var commandHelp: [CommandHelp] {
        [
            CommandHelp(form: "look", meaning: #"list what is in the window, each element as: ref role "label" state"#),
            CommandHelp(form: "look <ref>", meaning: "list only what is inside one element"),
            CommandHelp(form: "see", meaning: "a picture of the window", pictures: true),
            CommandHelp(form: "see <el>", meaning: "a picture of one element", pictures: true),
            CommandHelp(form: "press <el>", meaning: "press a button, link, tab or other control"),
            CommandHelp(form: "select <el>", meaning: "select a row or item, such as a file in a list by its name"),
            CommandHelp(form: "set <el> <text>", meaning: "replace a field's text or a control's value"),
            CommandHelp(form: "type <text>", meaning: "type at the keyboard focus"),
            CommandHelp(form: "key <keys>", meaning: "send a key or shortcut: return, tab, escape, \(exampleShortcut)"),
            CommandHelp(
                form: "click <el>",
                meaning: "click it with the mouse when press can't reach it; click twice <el>; click right <el> opens a menu whose items come back to press"
            ),
            CommandHelp(form: "click <x>,<y>", meaning: "click a point as it is in the last picture", pictures: true),
            CommandHelp(form: "scroll <el> <dir>", meaning: "scroll over it: up, down, left or right"),
            CommandHelp(form: "drag <el> to <el>", meaning: "drag one thing onto another"),
            CommandHelp(form: "menu <path>", meaning: "choose a menu bar command, written like: menu File > Save"),
            CommandHelp(form: "read <el>", meaning: "the whole text of one element"),
            CommandHelp(form: "wait <text>", meaning: "wait until that text shows in the window"),
        ]
    }

    /// The command list's lines, with those about pictures when `pictures`, leaving out the commands
    /// in `leaving`.
    static func commandLines(pictures: Bool, leaving: Set<String> = []) -> [String] {
        commandHelp.filter { (pictures || !$0.pictures) && !leaving.contains($0.word) }.map(\.line)
    }

    /// What the list says `<el>` is.
    static let elementSentence =
        #"<el> is the element's label in double quotes, like "Save", or its ref, copied from a listing exactly as it is written there; use the ref when a label is shared or missing."#

    /// What the list says the marks of the replies mean.
    static let replySentence =
        "A reply that starts with = says what changed, and where the keyboard focus went if it moved. One that starts with ! says why the line failed: the lines before it ran, and the lines after it were not run. A line that starts with ~ is a change that landed after the reply."
}
