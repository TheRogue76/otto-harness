import Foundation
@testable import HarnessClient
import HarnessProtocol
import Testing

/// What the lines never say: the command line's commands and options, and the tools and parameters
/// the MCP server had before 3.0.
private let oldNames = [
    #"\b[Ss]napshots?\b"#, #"\b[Ss]creenshots?\b"#, #"\bset[-_]value\b"#, #"\bmenu[-_]select\b"#, #"\bbuild_status\b"#, #"\bcollect\b"#,
    #"\b[a-z_]+=(true|false|last)\b"#, #"(^|[\s(`])--[a-z]"#, #"\bMCP\b"#, #"\bCLI\b"#, #"\botto live\b"#, #"\blive (session|line)"#, #"\(act\)"#,
    #"`(act|pointer|steps|apps|simulator|android|sim|collect|snapshot|find|read|press|click|type|key|window|windows|launch|quit|menu|focus|select)\b"#,
    #"\botto (sim|android|apps|windows|launch|quit)\b"#,
]

/// What holds an old name and may: options of Otto's server and of browsers, a permission of
/// Linux desktops by the name `otto permissions` takes, and a portal's name.
private let allowed = ["--force-renderer-accessibility", "--background-only", "otto permissions grant screenshots", "The Screenshot portal"]

/// The first old name in `text`, or nil when it has none.
private func oldName(in text: String) -> String? {
    let rest = allowed.reduce(text) { $0.replacingOccurrences(of: $1, with: "…") }
    return oldNames.lazy.compactMap { rest.range(of: $0, options: .regularExpression).map { String(rest[$0]) } }.first
}

/// The string literals of Swift source, an interpolation written `x`, or `otto` and `Otto` for the
/// product's names, and the literals inside interpolations beside them.
private func literals(in source: String) -> [String] {
    let characters = Array(source)
    var found: [String] = []
    var index = 0
    func has(_ text: String) -> Bool { characters[index...].starts(with: text) }
    func literal() -> String {
        var text = ""
        while index < characters.count, characters[index] != "\"" {
            guard characters[index] == "\\" else {
                text.append(characters[index])
                index += 1
                continue
            }
            index += 1
            guard characters[index] == "(" else {
                text.append(characters[index] == "n" ? "\n" : characters[index])
                index += 1
                continue
            }
            var depth = 0
            var inside = ""
            repeat {
                if characters[index] == "\"" {
                    index += 1
                    _ = literal()
                    continue
                }
                if characters[index] == "(" { depth += 1 }
                if characters[index] == ")" { depth -= 1 }
                inside.append(characters[index])
                index += 1
            } while depth > 0
            text += inside.contains("commandName") ? "otto" : inside.contains("displayName") ? "Otto" : "x"
        }
        index += 1
        found.append(text)
        return text
    }
    while index < characters.count {
        if has("//") {
            while index < characters.count, characters[index] != "\n" { index += 1 }
        } else if has("\"\"\"") {
            index += 3
            while index < characters.count, !has("\"\"\"") { index += 1 }
            index += 3
        } else if characters[index] == "\"" {
            index += 1
            _ = literal()
        } else {
            index += 1
        }
    }
    return found
}

/// The files of the helper whose texts never reach a line: what asks the user something or shows
/// them what agents do, spikes, commands Otto runs itself, and what answers parameters no line sends.
private let unread: Set<String> = [
    "HarnessPaths.swift", "TowerMethods.swift", "Activity.swift", "SnapshotMemory.swift", "SnapshotNarrowing.swift", "Spikes.swift", "SpikeOffSpace.swift",
    "Permissions.swift", "LinuxPermissions.swift", "LinuxShortcuts.swift", "StartAtLogin.swift", "NotificationPrompt.swift", "LinuxHelper.swift",
    "TrayController.swift", "PairingCoordinator.swift", "Simctl.swift", "AgentClassifier.swift",
]

/// Texts that are only parts of a message, which the tests below give whole, or no message at all.
private let parts: Set<String> = [
    " --real", "extras=true and real=true", "It was closed again; open it with menu-select --extrasx and just “x” as the path (menu_select with x over MCP) to get its elements as refs to press.",
    RefAdvice.appSource, RefAdvice.deviceSource, "pipewiresrc fd=3 path=x do-timestamp=true keepalive-time=1000 always-copy=true",
]

/// The sentences the helper, and the client's builds, answer a request with, as the source has them.
private func messages() throws -> [(file: String, text: String)] {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
    let folders = ["HarnessProtocol", "HarnessCore", "HarnessHelperCore", "HarnessMac", "HarnessLinux", "HarnessLinuxHelper", "HarnessImaging", "HarnessWayland"]
    var files = [sources.appendingPathComponent("HarnessClient/AppBuilder.swift"), sources.appendingPathComponent("HarnessClient/WindowTitles.swift")]
    for folder in folders {
        files += try FileManager.default.contentsOfDirectory(at: sources.appendingPathComponent(folder), includingPropertiesForKeys: nil)
    }
    return try files.filter { $0.pathExtension == "swift" && !unread.contains($0.lastPathComponent) }.flatMap { file in
        try literals(in: String(contentsOf: file, encoding: .utf8)).filter { $0.contains(" ") && !parts.contains($0) }.map { (file.lastPathComponent, $0) }
    }
}

@Suite struct LinesWordingTests {
    @Test func noMessageOfTheHelpersNamesAnOldCommandInALine() throws {
        let messages = try messages()
        #expect(messages.count > 500)
        #expect(messages.contains { oldName(in: $0.text) != nil })
        for (file, text) in messages where !text.hasPrefix("cmd ") {
            for said in [Lines.failure(message: text), Lines.message(Notice(kind: "other", message: text))] {
                let name = oldName(in: said)
                #expect(name == nil, "\(file): “\(said)” names \(name ?? "")")
            }
        }
    }

    @Test func nothingTheServerOrTheLinesSayNamesAnOldCommand() {
        var texts = [MCPTools.instructions(pictures: true), Lines.help(nil), MCPTools.launchAdvice] + Lines.commandWords.map { Lines.help($0) }
        texts += Lines.noticeWording.values
        texts += MCPTools.definitions(pictures: true).map { String(describing: $0) }
        for word in Lines.commandWords + ["dance", "snap"] {
            for rest in ["", " ", " \"", " e1 e2 e3 now", " x y z w", " real", " ocr", " gone", " nonsense=1", " start a b c", " > "] {
                if case .problem(let problem) = Lines.parse(word + rest) { texts.append(problem) }
            }
        }
        #expect(texts.count > 150)
        for text in texts {
            let name = oldName(in: text)
            #expect(name == nil, "“\(text)” names \(name ?? "")")
        }
    }

    @Test func theHelpersAdviceIsInLines() {
        let said = [
            "No simulator is booted. Boot one with `otto sim boot \"<name>\"`; `otto sim list` shows them.":
                "No simulator is booted. Boot one with the line device boot on app sim:<name>; device list shows them.",
            "To start an app on a simulator, use `sim launch iPhone 18 <bundle-id>` (MCP: simulator with action launch).":
                "To start an app on a simulator, use device launch <app id>.",
            "Notes is hidden (⌘H), so it shows no windows. `launch \"Notes\" --activate` shows it.":
                "Notes is hidden (⌘H), so it shows no windows. launch activate shows it.",
            "Notes is still running; it may be asking to save changes. Take a snapshot to see, or use --force (unsaved work is lost).":
                "Notes is still running; it may be asking to save changes. look shows what it asks; quit force kills it, and unsaved work is lost.",
            "Notes has no focused element; name one with a ref or --text.": "Notes has no focused element; focus <el> puts the focus in one.",
            "It was closed again; open it with menu-select --extras --real and just “Timer” as the path (menu_select with extras=true and real=true over MCP) to get its elements as refs to press.":
                "It was closed again; open it with menu real extras > Timer to get its elements as refs to press.",
            "It was closed again; open it with menu-select --extras and just “Timer” as the path (menu_select with extras=true over MCP) to get its elements as refs to press.":
                "It was closed again; open it with menu extras > Timer to get its elements as refs to press.",
            RefAdvice.unknown("k4", for: "Notes"): "Unknown ref k4: look again for the refs there are now.",
            "field “Name” (k3) doesn't take text through accessibility; type into it with the real keyboard (`type --real`, real=true).":
                #"field “Name” (k3) doesn't take text through accessibility; focus it, then write type real "<text>"."#,
            "Keys would go to Notes's focused window, where Codex is working. Name the field to type into, bring your own window forward first (`window activate`), or use `press` or `menu-select`.":
                "Keys would go to Notes's focused window, where Codex is working. Put the text in a field with set <el> <text>, bring your own window forward first (window activate), or use press or menu.",
            "The drop may need a longer hold (hold) or another spot; take a snapshot of the destination.":
                "The drop may need to be held longer first (drag <el> to <el> hold 1) or another spot; look at the destination.",
            "so this needs the front. Use accessibility actions (act) and clicks, scrolls and keys that go to the window in the background.":
                "so this needs the front. Use press, set and the other lines that act on an element, and clicks, scrolls and keys that go to the window in the background.",
            "e4 is no longer on Pixel's screen; take a new snapshot.": "e4 is no longer on Pixel's screen; look again.",
        ]
        for (helper, line) in said { #expect(Lines.failure(message: helper) == line) }
    }

    @Test func whatAMessageQuotesStaysAsItIs() {
        let titles = "No window of Preview has “take a snapshot” in its title. Its windows: 12 “`collect` --real set-value”"
        #expect(Lines.failure(message: titles) == titles)
        #expect(Lines.failure(message: #"Boot it with `otto sim boot "My set-value phone"`."#) == "Boot it with the line device boot on app sim:My set-value phone.")
        #expect(Lines.worded("Open “half a quote and take a screenshot") == "Open “half a quote and take a picture")
        for own in [
            #"Nothing matches "say \"take a screenshot\" and set-value"."#, "field “a “take a snapshot” set-value” (k3) is disabled.", "The file /tmp/set-value/--real.png is there.",
            "Couldn't write /tmp/my set-value movie.mov: it is there.", "~/take a snapshot.txt isn't a movie.", "The cell holds “one” and “take a snapshot”.",
        ] {
            #expect(Lines.worded(own) == own)
        }
        #expect(Lines.worded("“a” isn't “b”; take a new snapshot.") == "“a” isn't “b”; look again.")
        #expect(Lines.worded("/tmp/a.png is open; take a new snapshot.") == "/tmp/a.png is open; look again.")
    }

    @Test func aCallerWithNoPicturesIsntToldToLookAtOne() throws {
        let drawing: Set<String> = [
            "ScreenshotService.swift", "ScreenImaging.swift", "AndroidService.swift", "LinuxScreenshot.swift", "GnomeCompositor.swift", "KWinCompositor.swift", "ActionEffect.swift", "Policy.swift",
        ]
        Lines.$offersPictures.withValue(false) {
            for (file, text) in (try? messages()) ?? [] where !drawing.contains(file) {
                let said = Lines.failure(message: text)
                #expect(said.range(of: #"pictures?\b|(with|use) see\b"#, options: .regularExpression) == nil, "\(file): “\(said)”")
            }
        }
        #expect(Lines.worded("Check with `screenshot -a sim:…`.") == "Check with see.")
    }
}
