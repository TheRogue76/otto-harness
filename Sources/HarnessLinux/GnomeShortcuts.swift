import Foundation
import HarnessCore

/// The global shortcuts GNOME keeps for each app, which its dialog doesn't compare with those another
/// app asks for.
enum GnomeShortcuts {
    /// An app and the keys GNOME keeps for it.
    struct Owner: Equatable, Sendable {
        var name: String
        var keys: Set<ShortcutKeys>
    }

    static let schema = "org.gnome.settings-daemon.global-shortcuts"

    /// The program that reads and writes GNOME's settings.
    static var program: String {
        ["/usr/bin/gsettings", "/bin/gsettings"].first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/usr/bin/gsettings"
    }

    /// The installed apps that have shortcuts, but for `own`. GNOME keeps the shortcuts of apps that were
    /// removed, which have no keys any more, and doesn't say which apps run.
    static func owners(except own: String, installed: InstalledApps = .shared) async -> [Owner] {
        guard let listed = try? await ToolRunner.run(program, ["get", schema, "applications"], timeout: 5).text else { return [] }
        var owners: [Owner] = []
        for (id, name) in names(of: strings(in: listed).filter { $0 != own }, among: installed.all) {
            let path = "\(schema).application:/org/gnome/settings-daemon/global-shortcuts/\(id)/"
            guard let stored = try? await ToolRunner.run(program, ["get", path, "shortcuts"], timeout: 5).text else { continue }
            owners.append(Owner(name: name, keys: keys(in: stored)))
        }
        return owners
    }

    /// Those of the apps GNOME names by `ids` that are still installed, with their names.
    static func names(of ids: [String], among installed: [InstalledApp]) -> [(id: String, name: String)] {
        ids.compactMap { id in
            installed.first { !$0.program.isEmpty && ($0.id == id || $0.snap.map { "snap.\($0)" } == id) }.map { (id, $0.name) }
        }
    }

    /// The keys in the value of an app's `shortcuts`, such as
    /// `[('quick', {'description': <'Quick note'>, 'shortcuts': <['<Control><Alt>space']>})]`.
    static func keys(in stored: String) -> Set<ShortcutKeys> {
        var found: Set<ShortcutKeys> = []
        let parts = parts(of: stored)
        for (index, part) in parts.enumerated() where part == .text("shortcuts") && parts.dropFirst(index + 1).first == .mark(":") {
            let list = parts.dropFirst(index + 2).drop { $0 != .mark("[") }.prefix { $0 != .mark("]") }
            for case .text(let keys) in list where !keys.isEmpty { found.insert(ShortcutKeys(keys)) }
        }
        return found
    }

    /// The texts in a printed value.
    static func strings(in value: String) -> [String] {
        parts(of: value).compactMap { if case .text(let text) = $0 { text } else { nil } }
    }

    private enum Part: Equatable {
        case text(String)
        case mark(Character)
    }

    /// A printed value as its texts, without their quotes, and the characters between them.
    private static func parts(of value: String) -> [Part] {
        var parts: [Part] = []
        var rest = value[...]
        while let next = rest.popFirst() {
            guard next == "'" || next == "\"" else {
                if !next.isWhitespace { parts.append(.mark(next)) }
                continue
            }
            var text = ""
            while let character = rest.popFirst(), character != next {
                if character == "\\" { rest.popFirst().map { text.append($0) } } else { text.append(character) }
            }
            parts.append(.text(text))
        }
        return parts
    }
}

/// Keys that are pressed together, the same however a desktop writes them.
struct ShortcutKeys: Hashable, Sendable {
    /// The keys as people write them, such as Ctrl+Alt+Space.
    let text: String
    private let parts: Set<String>

    private static let modifiers = [
        "control": "Ctrl", "primary": "Ctrl", "ctrl": "Ctrl", "alt": "Alt", "mod1": "Alt", "super": "Super", "mod4": "Super", "logo": "Super",
        "meta": "Super", "shift": "Shift", "shft": "Shift",
    ]
    private static let names = ["period": ".", "comma": ",", "slash": "/", "plus": "+", "escape": "Esc", "space": "Space"]

    /// Reads `<Control><Alt>space`, as GNOME writes keys, or `CTRL+ALT+space`, as the portal and KDE do.
    init(_ written: String) {
        let joined = written.replacingOccurrences(of: "<", with: "").replacingOccurrences(of: ">", with: "+")
        let endsInPlus = joined.hasSuffix("+")
        var words = joined.split(separator: "+").map(String.init)
        let key = endsInPlus ? "+" : words.popLast() ?? ""
        let shown = words.map { Self.modifiers[$0.lowercased()] ?? $0 } + [Self.names[key.lowercased()] ?? (key.count == 1 ? key.uppercased() : key)]
        text = shown.joined(separator: "+")
        parts = Set(shown.map { $0.lowercased() })
    }

    static func == (one: ShortcutKeys, other: ShortcutKeys) -> Bool { one.parts == other.parts }
    func hash(into hasher: inout Hasher) { hasher.combine(parts) }
}
