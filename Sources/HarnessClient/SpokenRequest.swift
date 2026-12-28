import Foundation
import HarnessProtocol

/// What a person asks for in plain words, said or typed, as the lines that do it. Only whole
/// requests of a known form are read; anything else is nobody's guess here.
public struct SpokenRequest: Equatable, Sendable {
    /// The app the request names, such as Safari in “open Safari”; nil when it is for the app in use.
    public var app: String?
    /// The lines that do it, in order.
    public var lines: [String]
    /// Whether the user asked for it to be done in the background.
    public var inBackground = false
    /// Whether the user is still speaking and nothing follows it yet, so that a name it gives may go on.
    var mayGoOn = false

    init(_ lines: String..., app: String? = nil) {
        self.lines = lines
        self.app = app
    }

    /// Whether it puts a value somewhere, which may go on for as long as the user speaks.
    var takesValue: Bool {
        guard lines.count == 1, lines[0].hasPrefix("set ") else { return false }
        return !lines[0].hasSuffix(" on") && !lines[0].hasSuffix(" off")
    }

    /// The name of what it presses, selects or switches; nil when it does something else.
    var label: String? {
        guard lines.count == 1, let match = lines[0].wholeMatch(of: /(?:press|select|click twice|click right|hover|scroll-to|set) "(?<label>[^"\\]+)"(?: on| off)?/) else { return nil }
        return String(match.label)
    }

    /// Whether `text` says only to do things in the background.
    static func isBackgroundAlone(_ text: String) -> Bool {
        plain(text).wholeMatch(of: /(?:do (?:it|this|that) )?in (?:the )?background(?:[ ,]+(?:please|thanks|thank you))*[ .!?]*/.ignoresCase()) != nil
    }

    /// Whether it only quits an app.
    var quitsApp: Bool { lines == ["quit"] }

    /// What the bar shows for it, with the name of the app it is about.
    func shown(app name: String?) -> [String] {
        guard let name, app != nil else { return lines }
        if quitsApp { return ["quit \(name)"] }
        return lines == ["launch"] || lines == ["launch", "window activate"] ? ["open \(name)"] : lines
    }

    /// Whether it opens an app, a file or a folder.
    var opensApp: Bool { lines.first?.hasPrefix("launch") == true }

    /// A browser people have, for the examples.
    private static var browser: String {
        #if os(Linux)
        "Firefox"
        #else
        "Safari"
        #endif
    }

    /// Some requests that are known, for a message.
    public static let examples = ["scroll down", "open \(browser)", "press Save", "next tab", "turn on Wi-Fi", "type hello"]

    /// The lines for `text`; nil when it isn't a request of a known form.
    public static func understood(_ text: String) -> SpokenRequest? {
        let (request, inBackground) = background(text)
        guard var known = form(request) else { return nil }
        known.inBackground = inBackground
        return known
    }

    /// The lines for a request of a known form.
    private static func form(_ text: String) -> SpokenRequest? {
        let said = plain(text)
        guard !said.isEmpty, !said.contains(where: \.isNewline) else { return nil }
        let bare = withoutEnd(said)
        if let typed = typing(said) { return typed }
        if let known = fixed[bare.lowercased()] { return known }
        let forms: [(String) -> SpokenRequest?] = [scrolling, keys, menu, setting, address, apps, pressing]
        for form in forms {
            if let request = form(bare) { return request }
        }
        return nil
    }

    /// `text` without “in the background” before or after the request, and whether it said so. After a
    /// text to type it is part of the text.
    public static func background(_ text: String) -> (request: String, inBackground: Bool) {
        let said = plain(text)
        if let start = said.prefixMatch(of: /(?:do this |do it )?in (?:the )?background[ ,.:]+/.ignoresCase()) {
            return (plain(String(said[start.range.upperBound...])), true)
        }
        guard typing(said) == nil, let end = said.firstMatch(of: /[ ,]+(?:and )?(?:do (?:it|this|that) )?in (?:the )?background(?:[ ,]+(?:please|thanks|thank you|for me))*[ .!?]*$/.ignoresCase()) else {
            return (text, false)
        }
        return (String(said[..<end.range.lowerBound]), true)
    }

    /// What was heard, as it would be typed. Speech to text ends every phrase with a full stop, which
    /// isn't part of a text to type, and puts commas where the speaker paused, which mean nothing
    /// outside one.
    public static func asTyped(_ heard: String) -> String {
        let said = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let ended = said.hasSuffix(".") && !said.hasSuffix("..") ? String(said.dropLast()) : said
        return typing(plain(ended)) == nil ? ended.replacing(",", with: "") : ended
    }

    /// The lines for `text` when it asks for more of `last`, the request before it: “again” is the
    /// same once more, “a little more” a short way on after a scroll, and “two pages” or “to the bottom”
    /// what is left of that way after a scroll that was begun before it was said; otherwise what
    /// `understood` gives.
    public static func understood(_ text: String, after last: SpokenRequest?) -> SpokenRequest? {
        let said = withoutEnd(plain(text)).lowercased()
        if let last, ["again", "once more", "do it again", "do that again", "one more time"].contains(said) { return last }
        let words = last?.lines.count == 1 ? last?.lines[0].split(separator: " ") ?? [] : []
        if words.count >= 2, words[0] == "scroll" {
            if ["more", "some more", "even more", "more please", "scroll more", "scroll some more", "further", "scroll further", "keep going", "keep scrolling", "go on"].contains(said) { return SpokenRequest("scroll \(words[1])") }
            if ["a little more", "a bit more", "a little bit more", "scroll a little more", "scroll a bit more", "a little further", "a bit further"].contains(said) { return SpokenRequest("scroll \(words[1]) \(Distance.little)") }
            if words.count == 2, let rest = restOfScroll(String(words[1]), said) { return rest }
        }
        return understood(text)
    }

    /// What is left to scroll when `far` is how far a scroll `way` should have gone that went the usual
    /// way; no lines when it went that far already.
    private static func restOfScroll(_ way: String, _ far: String) -> SpokenRequest? {
        guard let whole = scrolling("scroll \(way) \(far)"), let last = whole.lines[0].split(separator: " ").last, let distance = Int(last) else { return nil }
        guard whole.lines[0].hasPrefix("scroll \(way) ") else { return whole }
        guard distance > Distance.usual else {
            var done = whole
            done.lines = []
            return done
        }
        return SpokenRequest("scroll \(way) \(distance - Distance.usual)")
    }

    /// How far each way of saying it scrolls, in points.
    enum Distance {
        static let little = 120
        /// As far as a scroll goes that says nothing of it.
        static let usual = 300
        static let much = 1_200
        static let page = 600
        static let end = 100_000
    }

    private static let shortcut = Lines.shortcutKey
    private static var isMac: Bool { shortcut == "cmd" }

    /// The requests that are always said in one of a few ways, by those ways in small letters.
    private static let fixed: [String: SpokenRequest] = {
        let forms: [(String, [String])] = [
            ("tab next", ["next tab", "go to the next tab", "switch to the next tab"]),
            ("tab previous", ["previous tab", "go to the previous tab", "switch to the previous tab"]),
            ("key \(shortcut)+t", ["new tab", "open a new tab", "open new tab"]),
            ("key \(shortcut)+w", ["close tab", "close the tab", "close this tab"]),
            ("key \(shortcut)+shift+t", ["reopen tab", "reopen the closed tab", "reopen closed tab", "reopen the last tab"]),
            ("key \(shortcut)+n", ["new window", "open a new window", "open new window"]),
            ("reload", ["reload", "refresh", "reload the page", "refresh the page", "reload this page", "refresh this page"]),
            ("key " + (isMac ? "cmd+[" : "alt+left"), ["back", "go back"]),
            ("key " + (isMac ? "cmd+]" : "alt+right"), ["forward", "go forward"]),
            ("key \(shortcut)+f", ["find", "find on page", "find on this page", "find in page", "search this page"]),
            ("key \(shortcut)+z", ["undo", "undo that", "undo it"]),
            ("key " + (isMac ? "cmd+shift+z" : "ctrl+shift+z"), ["redo", "redo that", "redo it"]),
            ("key \(shortcut)+c", ["copy", "copy that", "copy this", "copy it"]),
            ("key \(shortcut)+x", ["cut", "cut that", "cut this", "cut it"]),
            ("key \(shortcut)+v", ["paste", "paste it", "paste that"]),
            ("key \(shortcut)+a", ["select all", "select everything"]),
            ("key \(shortcut)+s", ["save", "save it", "save this", "save the file", "save the document"]),
            ("key \(shortcut)+p", ["print", "print it", "print this"]),
            ("key \(shortcut)+=", ["zoom in"]),
            ("key \(shortcut)+-", ["zoom out"]),
            ("key \(shortcut)+0", ["reset zoom", "reset the zoom", "actual size"]),
            ("window minimize", ["minimize", "minimize the window", "minimize this window", "minimize window"]),
            ("window fullscreen", ["full screen", "fullscreen", "go full screen", "make it full screen", "enter full screen"]),
            ("window exit-fullscreen", ["exit full screen", "leave full screen", "exit fullscreen"]),
            ("window close", ["close window", "close the window", "close this window"]),
            ("window activate", ["bring it to the front", "bring to front", "bring it forward"]),
            ("quit", ["quit", "quit the app", "quit this app", "close the app", "close this app"]),
        ]
        var known: [String: SpokenRequest] = [:]
        for (line, ways) in forms {
            for way in ways { known[way] = SpokenRequest(line) }
        }
        return known
    }()

    /// `text` on one line's spacing, without what is said before a request: to call Otto, to be
    /// polite or to think.
    private static func plain(_ text: String) -> String {
        var said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let courtesy = said.firstMatch(of: /^(?:hey|hi|ok|okay|otto|please|um+|uh+|er+|hm+|oh|so|well|now|alright|all right|just|like|go ahead and|(?:can|could|would|will) you|i want you to|i'd like you to|i’d like you to|let's|let’s)\b(?:[ ,.…]+|$)/.ignoresCase()), !courtesy.0.isEmpty {
            said.removeSubrange(courtesy.range)
        }
        return said
    }

    /// `text` without the full stop or the “please” it ends with, and with single spaces.
    private static func withoutEnd(_ text: String) -> String {
        text.replacing(/(?:[ ,]+(?:please|thanks|thank you|for me|now))+[.!?]*$/.ignoresCase(), with: "").replacing(/[ .!?]+$/, with: "").replacing(/\s+/, with: " ")
    }

    /// `label` as a line writes it, in double quotes.
    private static func quoted(_ label: Substring) -> String {
        Render.quote(label.trimmingCharacters(in: .whitespaces), limit: .max, escaped: true)
    }

    /// A control's name as people say it, without “the” and the kind of control after it; nil for
    /// what only points at one, such as “it” or “the first result”, and for more than one request.
    private static func name(_ said: Substring) -> Substring? {
        var name = said
        if let quoted = name.wholeMatch(of: /["“](?<label>[^"“”]+)["”](?: (?:button|link|field|box|switch|checkbox|slider))?/.ignoresCase()) { return quoted.label }
        if let article = name.firstMatch(of: /^(?:on )?(?:the |a |an |my )?/.ignoresCase()) { name = name[article.range.upperBound...] }
        if let kind = name.firstMatch(of: /\ (?:button|link|field|text field|box|checkbox|switch|toggle|slider|item)$/.ignoresCase()) { name = name[..<kind.range.lowerBound] }
        let words = name.lowercased().split(separator: " ").map(String.init)
        let pointing: Set = ["it", "this", "that", "them", "these", "those", "here", "there", "something", "everything", "one"]
        let ordinals: Set = ["first", "second", "third", "fourth", "fifth", "last", "next", "previous", "top", "bottom"]
        guard let first = words.first, words.count <= 6, !pointing.contains(first), !words.contains("then"), !name.contains("\""),
              !(words.count > 1 && ordinals.contains(first)) else { return nil }
        return name
    }

    /// “Type …”, whose text is kept as it was given, and “type … into <field>”.
    private static func typing(_ said: String) -> SpokenRequest? {
        guard let start = said.firstMatch(of: /^(?:type|write|enter)\s+(?<text>\S.*)$/.ignoresCase()) else { return nil }
        var text = start.text
        guard !isMeantElsewhere(text) else { return nil }
        if let field = text.wholeMatch(of: /(?<value>.+?) (?:into|in) (?<field>(?:the )?.+? (?:field|box))[.!]?/.ignoresCase())
            ?? text.wholeMatch(of: /(?<value>.+?) into (?<field>.+?)[.!]?/.ignoresCase()) {
            return name(field.field).map { SpokenRequest("set \(quoted($0)) \(quoted(unquoted(field.value)))") }
        }
        var ending: String?
        if let sent = text.wholeMatch(of: /(?<value>.+?),? (?:and|then|and then) (?:press|hit) (?:return|enter)[.!]?/.ignoresCase()) {
            (text, ending) = (sent.value, "key return")
        } else if start.0.lowercased().hasPrefix("enter"), text.wholeMatch(of: /(?:full ?screen|the .*)[.!]?/.ignoresCase()) != nil {
            return nil
        }
        var request = SpokenRequest("type \(quoted(unquoted(text)))")
        if let ending { request.lines.append(ending) }
        return request
    }

    /// Whether what follows “write” isn't the text itself: a word for what was said before, or a text and the app or the
    /// chat it is for.
    private static func isMeantElsewhere(_ text: Substring) -> Bool {
        text.wholeMatch(of: /(?:this|that|it|all (?:of )?(?:this|that)|what i (?:just )?said)(?: (?:down|in|into|to|on|for|there|here)\b.*)?[.!]?/.ignoresCase()) != nil
            || text.wholeMatch(of: /.+ (?:in|into|to|on) (?:the |that |this |my )?(?:\S+ ){0,3}(?:app|window|chat|conversation|channel)[.!]?/.ignoresCase()) != nil
    }

    /// `text` without the quotation marks around all of it.
    private static func unquoted(_ text: Substring) -> Substring {
        text.wholeMatch(of: /["“](?<inner>[^"“”]+)["”]/)?.inner ?? text
    }

    /// “Scroll down”, with how far.
    private static func scrolling(_ said: String) -> SpokenRequest? {
        if let page = said.wholeMatch(of: /page (?<way>up|down)/.ignoresCase()) { return SpokenRequest("scroll \(page.way.lowercased()) \(Distance.page)") }
        if let end = said.wholeMatch(of: /(?:scroll|go|jump) (?:back )?(?:(?:up|down) )?to the (?<end>top|bottom|end)(?: of the page)?/.ignoresCase()) {
            return SpokenRequest("scroll \(end.end.lowercased() == "top" ? "up" : "down") \(Distance.end)")
        }
        guard let asked = said.wholeMatch(of: /scroll (?<way>up|down|left|right)(?: (?<far>.+))?/.ignoresCase()) else { return nil }
        let way = asked.way.lowercased()
        guard let far = asked.far?.lowercased() else { return SpokenRequest("scroll \(way)") }
        switch far {
        case "more", "some more", "even more", "further": return SpokenRequest("scroll \(way)")
        case "a bit", "a little", "a little bit", "slightly", "a bit more", "a little more", "a little bit more", "a bit further", "a little further": return SpokenRequest("scroll \(way) \(Distance.little)")
        case "a lot", "far": return SpokenRequest("scroll \(way) \(Distance.much)")
        case "half a page": return SpokenRequest("scroll \(way) \(Distance.page / 2)")
        default:
            guard let pages = far.wholeMatch(of: /(?<count>a|one|two|three|four|five|\d{1,2}) (?:full )?(?:page|screen)s?/) else { return nil }
            let count = ["a": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5][pages.count] ?? Int(pages.count) ?? 0
            return count > 0 ? SpokenRequest("scroll \(way) \(count * Distance.page)") : nil
        }
    }

    /// “Press return”, “press command S” and “press the delete key”.
    private static func keys(_ said: String) -> SpokenRequest? {
        guard let asked = said.wholeMatch(of: /(?:press|hit) (?:the )?(?<keys>.+?)(?<named> key)?/.ignoresCase()) else { return nil }
        let words = asked.keys.lowercased().split(whereSeparator: { " +-,".contains($0) }).map(String.init)
        let modifiers = [
            "command": "cmd", "cmd": "cmd", "control": "ctrl", "ctrl": "ctrl", "option": "opt", "opt": "opt", "alt": "opt", "shift": "shift",
        ]
        let held = words.prefix { modifiers[$0] != nil }.compactMap { modifiers[$0] }
        let last = words.dropFirst(held.count).joined(separator: " ")
        let always = [
            "return": "return", "enter": "return", "escape": "escape", "esc": "escape", "tab": "tab", "space": "space", "space bar": "space", "spacebar": "space",
            "up arrow": "up", "down arrow": "down", "left arrow": "left", "right arrow": "right",
        ]
        let asKeys = [
            "delete": "delete", "backspace": "delete", "home": "home", "end": "end", "page up": "pageup", "page down": "pagedown",
            "up": "up", "down": "down", "left": "left", "right": "right",
        ]
        let isShortcut = !held.isEmpty || asked.named != nil
        var key = always[last]
        if key == nil, isShortcut { key = asKeys[last] }
        if key == nil, isShortcut, last.count == 1 || last.wholeMatch(of: /f\d{1,2}/) != nil { key = last }
        guard let key else { return nil }
        return SpokenRequest("key " + (held + [key]).joined(separator: "+"))
    }

    /// “Choose Export from the File menu”.
    private static func menu(_ said: String) -> SpokenRequest? {
        guard let asked = said.wholeMatch(of: /(?:choose|pick|select|click|press) (?<item>.+?) (?:from|in|on) the (?<menu>\S+(?: \S+)?) menu/.ignoresCase()),
              let item = name(asked.item) else { return nil }
        return SpokenRequest("menu \(quoted(asked.menu)) > \(quoted(item))")
    }

    /// “Turn on Wi-Fi”, “check Agree” and “set Name to Ada”.
    private static func setting(_ said: String) -> SpokenRequest? {
        if let asked = said.wholeMatch(of: /(?:turn|switch) (?<state>on|off) (?<name>.+)/.ignoresCase()) {
            return name(asked.name).map { SpokenRequest("set \(quoted($0)) \(asked.state.lowercased())") }
        }
        if let asked = said.wholeMatch(of: /(?:turn|switch) (?<name>.+) (?<state>on|off)/.ignoresCase()) {
            return name(asked.name).map { SpokenRequest("set \(quoted($0)) \(asked.state.lowercased())") }
        }
        if let asked = said.wholeMatch(of: /(?<verb>check|tick|uncheck|untick) (?<name>.+)/.ignoresCase()) {
            guard asked.name.wholeMatch(of: /(?:if|whether|what|that|for|out|in|on|my|with|how|when|where|who|why)\b.*/.ignoresCase()) == nil else { return nil }
            return name(asked.name).map { SpokenRequest("set \(quoted($0)) \(asked.verb.lowercased().hasPrefix("un") ? "off" : "on")") }
        }
        if let asked = said.wholeMatch(of: /set (?<name>.+?) to (?<value>.+)/.ignoresCase()) {
            let value = asked.value.wholeMatch(of: /(?<number>\d+(?:\.\d+)?)(?: ?%| percent)?/)?.number ?? unquoted(asked.value)
            return name(asked.name).map { SpokenRequest("set \(quoted($0)) \(quoted(value))") }
        }
        if let asked = said.wholeMatch(of: /put (?<value>.+?) (?:into|in) (?<name>.+? (?:field|box))/.ignoresCase()) {
            return name(asked.name).map { SpokenRequest("set \(quoted($0)) \(quoted(unquoted(asked.value)))") }
        }
        if let asked = said.wholeMatch(of: /fill (?:in )?(?<name>.+?) with (?<value>.+)/.ignoresCase()) {
            return name(asked.name).map { SpokenRequest("set \(quoted($0)) \(quoted(unquoted(asked.value)))") }
        }
        return nil
    }

    /// “Go to example.com”, and “open example.com” in a new tab.
    private static func address(_ said: String) -> SpokenRequest? {
        guard let asked = said.wholeMatch(of: /(?<verb>go to|visit|open) (?<address>(?:https?:\/\/)?[^\s\/]+\.[a-z]{2,}(?::\d+)?(?:[\/?#]\S*)?)/.ignoresCase()),
              asked.address.wholeMatch(of: /.*\.(?:app|txt|md|pdf|docx?|xlsx?|pages|png|jpe?g|zip|dmg|swift|py|js|json|html?)/.ignoresCase()) == nil else { return nil }
        let line = (asked.verb.lowercased() == "open" ? "open " : "go ") + asked.address
        guard case .command = Lines.parse(line) else { return nil }
        return SpokenRequest(line)
    }

    /// “Open Safari”, “switch to Notes”, “quit Mail” and, on the Mac, “open the Downloads folder”.
    private static func apps(_ said: String) -> SpokenRequest? {
        guard let asked = said.wholeMatch(of: /(?<verb>open|launch|start|switch to|go to|quit|close) (?<name>.+)/.ignoresCase()) else { return nil }
        let verb = asked.verb.lowercased()
        let opens = ["open", "launch", "start"].contains(verb)
        if opens || verb == "go to", isMac, let folder = asked.name.wholeMatch(of: /(?:the |my )?(?<folder>\w+)(?<said> folder)?/.ignoresCase()) {
            let folders = [
                "desktop": "~/Desktop", "documents": "~/Documents", "downloads": "~/Downloads", "pictures": "~/Pictures", "movies": "~/Movies",
                "home": "~", "applications": "/Applications",
            ]
            if let path = folders[folder.folder.lowercased()], folder.said != nil || folder.folder.lowercased() != "home" {
                return SpokenRequest("launch \(path)", app: "Finder")
            }
        }
        guard verb != "go to", let app = asked.name.wholeMatch(of: /(?:the )?(?<name>[\p{L}\d][\p{L}\d.&+'’-]*(?: [\p{L}\d][\p{L}\d.&+'’-]*){0,3}?)(?: app)?/.ignoresCase())?.name else { return nil }
        let words = app.lowercased().split(separator: " ").map(String.init)
        let others: Set = [
            "a", "an", "my", "this", "that", "it", "some", "new", "in", "on", "to", "with", "for", "from", "and", "then", "file", "folder", "tab", "window", "menu", "link", "page",
            "first", "second", "last", "next", "previous",
        ]
        guard others.isDisjoint(with: words) else { return nil }
        let name = isMac && ["settings", "system preferences"].contains(words.joined(separator: " ")) ? "System Settings" : String(app)
        if verb == "switch to" { return SpokenRequest("launch", "window activate", app: name) }
        return SpokenRequest(opens ? "launch" : "quit", app: name)
    }

    /// “Press Save”, “double click notes.txt” and “select Inbox”.
    private static func pressing(_ said: String) -> SpokenRequest? {
        guard let asked = said.wholeMatch(of: /(?<verb>press|click|tap|hit|push|select|choose|pick|double[- ]click|right[- ]click|hover over|scroll to) (?<name>.+)/.ignoresCase()),
              let name = name(asked.name), !name.lowercased().split(separator: " ").allSatisfy({ ["command", "control", "option", "shift"].contains($0) }) else { return nil }
        let word = switch asked.verb.lowercased().replacing("-", with: " ") {
        case "select", "choose", "pick": "select"
        case "double click": "click twice"
        case "right click": "click right"
        case "hover over": "hover"
        case "scroll to": "scroll-to"
        default: "press"
        }
        return SpokenRequest("\(word) \(quoted(name))")
    }
}
