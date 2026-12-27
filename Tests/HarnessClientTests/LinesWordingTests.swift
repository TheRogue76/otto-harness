import Foundation
@testable import HarnessClient
import HarnessProtocol
import Testing

/// What no message says: the commands and options the command line had before 3.0, and the tools and
/// parameters the MCP server had.
private let oldNames = [
    #"\b[Ss]napshots?\b"#, #"\b[Ss]creenshots?\b"#, #"\bset[-_]value\b"#, #"\bmenu[-_]select\b"#, #"\bbuild_status\b"#, #"\bcollect\b"#,
    #"\b[a-z_]+=(true|false|last)\b"#, #"(^|[\s(`])--[a-z]"#, #"\bMCP\b"#, #"\bCLI\b"#, #"\botto live\b"#, #"\blive (session|line)"#, #"\(act\)"#,
    #"`(act|pointer|steps|apps|simulator|android|sim|collect|snapshot|find|read|press|click|type|key|window|windows|launch|quit|menu|focus|select)\b"#,
    #"\botto (sim|android|apps|windows|launch|quit)\b"#,
]

/// What holds an old name and may: options of Otto's server and of browsers, a permission of
/// Linux desktops by the name `otto permissions` takes, and a portal's name.
private let allowed = ["--force-renderer-accessibility", "--background-only", "otto permissions grant screenshots", "The Screenshot portal", "Allow screenshots…"]

/// The first old name in `text`, or nil when it has none.
private func oldName(in text: String) -> String? {
    let rest = allowed.reduce(text) { $0.replacingOccurrences(of: $1, with: "…") }
    return oldNames.lazy.compactMap { rest.range(of: $0, options: .regularExpression).map { String(rest[$0]) } }.first
}

/// A text of several lines on one, its interpolations written as `literals` writes them.
private func plain(_ text: String) -> String {
    let joined = text.replacingOccurrences(of: "\\\n", with: "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    let named = joined.replacingOccurrences(of: #"\\\([^()]*commandName\)"#, with: "otto", options: .regularExpression)
    return named.replacingOccurrences(of: #"\\\([^()]*displayName\)"#, with: "Otto", options: .regularExpression).replacingOccurrences(of: #"\\\([^()]*\)"#, with: "x", options: .regularExpression)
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
            var text = ""
            while index < characters.count, !has("\"\"\"") {
                text.append(characters[index])
                index += 1
            }
            index += 3
            found.append(plain(text))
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
    "HarnessPaths.swift", "TowerMethods.swift", "Activity.swift", "Spikes.swift", "SpikeOffSpace.swift",
    "Permissions.swift", "LinuxPermissions.swift", "LinuxShortcuts.swift", "StartAtLogin.swift", "NotificationPrompt.swift", "LinuxHelper.swift",
    "TrayController.swift", "PairingCoordinator.swift", "Simctl.swift", "AgentClassifier.swift",
]

/// A text that names something of another program's by a word of Otto's before 3.0.
private let parts: Set<String> = [
    "pipewiresrc fd=3 path=x do-timestamp=true keepalive-time=1000 always-copy=true", "--stream-name=What you say",
    "bindsym --no-repeat Ctrl+Alt+space exec x ask --pressed\nbindsym --release Ctrl+Alt+space exec x ask --released",
]

/// The sentences the helper, and the client's builds, answer a request with, as the source has them.
private func messages() throws -> [(file: String, text: String)] {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
    let folders = ["HarnessProtocol", "HarnessCore", "HarnessHelperCore", "HarnessMac", "HarnessLinux", "HarnessLinuxHelper", "HarnessImaging", "HarnessWayland", "HarnessTower", "MacosHarnessHelper"]
    var files = [sources.appendingPathComponent("HarnessClient/AppBuilder.swift"), sources.appendingPathComponent("HarnessClient/WindowTitles.swift")]
    for folder in folders {
        files += try FileManager.default.contentsOfDirectory(at: sources.appendingPathComponent(folder), includingPropertiesForKeys: nil)
    }
    return try files.filter { $0.pathExtension == "swift" && !unread.contains($0.lastPathComponent) }.flatMap { file in
        try literals(in: String(contentsOf: file, encoding: .utf8)).filter { $0.contains(" ") && !parts.contains($0) }.map { (file.lastPathComponent, $0) }
    }
}

@Suite struct LinesWordingTests {
    @Test func noMessageOfTheHelpersNamesAnOldCommand() throws {
        let messages = try messages()
        #expect(messages.count > 500)
        for (file, text) in messages where !text.hasPrefix("cmd ") {
            let name = oldName(in: text)
            #expect(name == nil, "\(file): “\(text)” names \(name ?? "")")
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

    @Test func aRefThatEndedIsSaidShortly() {
        #expect(Lines.failure(message: RefAdvice.unknown("k4", for: "Notes")) == "Unknown ref k4: look again for the refs there are now.")
        #expect(Lines.failure(message: RefAdvice.stale("k4", of: "Notes")) == "k4 is from before the helper restarted: look again.")
        #expect(Lines.failure(message: RefAdvice.gone("k4", in: "Notes")) == "k4 no longer exists: look again.")
        #expect(Lines.failure(message: RefAdvice.offScreen("e4", of: "Pixel")) == "e4 is no longer on Pixel's screen; look again.")
    }

    @Test func aCallerWithNoPicturesIsntToldToLookAtOne() throws {
        let drawing: Set<String> = [
            "ScreenshotService.swift", "ScreenImaging.swift", "AndroidService.swift", "LinuxScreenshot.swift", "GnomeCompositor.swift", "KWinCompositor.swift", "ActionEffect.swift", "Policy.swift", "LinuxSecrets.swift",
            "RulesPage.swift",
        ]
        Lines.$offersPictures.withValue(false) {
            for (file, text) in (try? messages()) ?? [] where !drawing.contains(file) {
                let said = Lines.failure(message: text)
                #expect(said.range(of: #"pictures?\b|(with|use) see\b"#, options: .regularExpression) == nil, "\(file): “\(said)”")
            }
        }
        #expect(Lines.worded("Check with see.") == "Check with see.")
        let advice = "To act in it work from pictures: see, then click <x>,<y>; open <url> opens an address."
        #expect(Lines.worded(advice) == advice)
        #expect(Lines.$offersPictures.withValue(false) { Lines.worded(advice) } == #"To act in it read what is drawn with find ocr <text>, then click ocr "<text>"; open <url> opens an address."#)
    }
}
