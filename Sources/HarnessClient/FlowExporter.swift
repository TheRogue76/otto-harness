import Foundation
import HarnessProtocol

/// Turns a journal session into a flow file of lines. Text that was typed, set or chosen wasn't
/// recorded, so it becomes `${text_N}` variables to fill in.
public enum FlowExporter {
    /// Methods that only read, or only look after the session, which a replay doesn't need.
    static let reads: Set<String> = [
        SnapshotMethod.name, FindMethod.name, ReadMethod.name, TabsMethod.name, CollectMethod.name, ScreenshotMethod.name, MenuMethod.name, AppsMethod.name,
        WindowsMethod.name, ClipboardMethod.name, RestrictMethod.name, RecordStartMethod.name, RecordStopMethod.name, HelloMethod.name, DoctorMethod.name,
    ]

    /// A variable for a text that wasn't recorded, and how long the text was.
    typealias Variable = (name: String, length: Int)

    /// The YAML for a flow that repeats the session's successful actions.
    public static func yaml(name: String, entries: [JournalEntry]) -> String {
        let actions = entries.filter { $0.error == nil && $0.afterwards == nil && !reads.contains($0.method) && !isStillness($0) }
        let counts = Dictionary(actions.compactMap(\.app).map { ($0, 1) }, uniquingKeysWith: +)
        let mainApp = counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        var variables: [Variable] = []
        var steps: [String] = []
        var skipped = 0
        for entry in actions {
            let lines = lines(for: entry, variables: &variables)
            if lines.isEmpty { skipped += 1 }
            for line in lines {
                guard let app = entry.app, app != mainApp else {
                    steps.append("  - \(line)")
                    continue
                }
                steps += ["  - do: \(line)", "    app: \(quote(app))"]
            }
        }

        var out = ["name: \(quote(name))"]
        if let mainApp { out.append("app: \(quote(mainApp))") }
        if !variables.isEmpty {
            out.append("vars:")
            for variable in variables {
                out.append("  \(variable.name): null  # \(variable.length) characters were given; the journal doesn't record them")
            }
        }
        out.append("steps:")
        out += steps.isEmpty ? ["  []"] : steps
        if skipped > 0 {
            out.append("# \(skipped) action\(skipped == 1 ? "" : "s") couldn't be turned into lines, as when an element had neither a label nor an identifier, or a copy of an app was quit by its pid.")
        }
        out.append("# Add expect lines to check the result.")
        return out.joined(separator: "\n") + "\n"
    }

    /// Whether an entry is a wait for the window to be still, which every line that reads does itself.
    private static func isStillness(_ entry: JournalEntry) -> Bool {
        entry.method == WaitMethod.name && entry.selector?.isEmpty ?? true && target(entry, entry.params?["element"]) == nil
    }

    /// The lines that do what `entry` did; none when it can't be told.
    static func lines(for entry: JournalEntry, variables: inout [Variable]) -> [String] {
        let params = entry.params
        switch entry.method {
        case LaunchMethod.name:
            let words = [params?["newInstance"]?.boolValue == true ? "new" : nil, params?["activate"]?.boolValue == true ? "activate" : nil]
            let files = params?["open"]?.arrayValue?.compactMap(\.stringValue).map(Lines.quoted) ?? []
            let options = ["appearance", "language", "locale"].compactMap { name in params?[name]?.stringValue.map { "\(name)=\($0)" } }
            return [(["launch"] + files + words.compactMap(\.self) + options).joined(separator: " ")]
        case QuitMethod.name where params?["app"]?.stringValue.flatMap(Int.init) != nil: return []
        case QuitMethod.name: return [params?["force"]?.boolValue == true ? "quit force" : "quit"]
        case MenuSelectMethod.name:
            let path = params?["path"]?.arrayValue?.compactMap(\.stringValue) ?? entry.value?.components(separatedBy: " › ") ?? []
            guard !path.isEmpty else { return [] }
            let titles = path.map { $0.contains(">") || $0.contains("\"") || $0 == Lines.extrasWord ? Lines.quoted($0) : $0 }.joined(separator: " > ")
            guard params?["extras"]?.boolValue == true else { return ["menu \(titles)"] }
            return ["menu \(params?["real"]?.boolValue == true ? "real " : "")extras > \(titles)"]
        case WindowActionMethod.name:
            guard let action = entry.action else { return [] }
            let numbers = ["x", "y", "width", "height"].compactMap { params?[$0]?.numberValue?.short }
            return ["window \(action)" + (numbers.isEmpty ? "" : " " + numbers.joined(separator: ","))]
        case WaitMethod.name:
            guard let target = target(entry, params?["element"]) else { return [] }
            let gone = params?["gone"]?.boolValue == true ? "gone " : ""
            let seconds = params?["timeout"]?.numberValue ?? 10
            return ["wait \(gone)\(target.written)" + (seconds == 10 ? "" : " within \(seconds.short)")]
        case ActMethod.name: return act(entry, variables: &variables)
        case PointerMethod.name: return pointer(entry).map { [$0] } ?? []
        case SimulatorMethod.name: return simulator(entry, variables: &variables).map { [$0] } ?? []
        case AndroidMethod.name: return android(entry).map { [$0] } ?? []
        default: return []
        }
    }

    /// Adds a variable for a text of `length` characters and gives how a line writes it.
    private static func variable(_ kind: String, _ entry: JournalEntry, in variables: inout [Variable]) -> String {
        variables.append(("\(kind)_\(variables.count + 1)", entry.redactedLength ?? 0))
        return "${\(variables[variables.count - 1].name)}"
    }

    static func act(_ entry: JournalEntry, variables: inout [Variable]) -> [String] {
        let action = entry.action ?? entry.params?["action"]?.stringValue ?? ""
        let real = entry.params?["real"]?.boolValue == true
        let target = target(entry, entry.params?["element"])
        switch action {
        case "type", "paste":
            let text = variable("text", entry, in: &variables)
            let given = entry.selector?.isEmpty == false || entry.params?["element"] != nil ? target : nil
            let focus = given.map { ["focus \($0.written)"] } ?? []
            return focus + [action == "type" && real ? "type real \"\(text)\"" : "\(action) \(text)"]
        case "set-value":
            return target.map { ["set \($0.written) \(variable("text", entry, in: &variables))"] } ?? []
        case "select":
            guard let target else { return [] }
            return ["select \(target.written)" + (entry.redactedLength == nil ? "" : " " + variable("option", entry, in: &variables))]
        case "key":
            return (entry.value ?? entry.params?["value"]?.stringValue).map { ["key \(real ? "real " : "")\($0)"] } ?? []
        case "choose-file": return ["choose-file \(variable("path", entry, in: &variables))"]
        case "press", "focus", "scroll-to": return target.map { ["\(action) \($0.written)"] } ?? []
        default: return []
        }
    }

    static func pointer(_ entry: JournalEntry) -> String? {
        let params = entry.params
        guard let action = entry.action ?? params?["action"]?.stringValue else { return nil }
        let held = params?["modifiers"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let real = params?["real"]?.boolValue == true ? ["real"] : []
        guard let place = target(entry, params?["element"])?.written ?? point(params?["point"]) else { return nil }
        let (dx, dy) = (params?["dx"]?.numberValue ?? 0, params?["dy"]?.numberValue ?? 0)
        func way(_ dx: Double, _ dy: Double) -> String {
            abs(dy) >= abs(dx) ? "\(dy < 0 ? "up" : "down") \(abs(dy).short)" : "\(dx < 0 ? "left" : "right") \(abs(dx).short)"
        }
        func said(_ words: [String]) -> String { words.joined(separator: " ") }
        switch action {
        case "click": return said(["click"] + real + held + [place])
        case "double-click": return said(["click twice"] + real + held + [place])
        case "right-click": return said(["click right"] + real + held + [place])
        case "scroll": return said(["scroll"] + real + [place, way(-dx, -dy)])
        case "swipe": return said(["swipe", place, way(dx, dy)])
        case "hover", "long-press": return said([action, place] + (params?["hold"]?.numberValue.map { [$0.short] } ?? []))
        case "drag":
            guard let end = target(nil, params?["to"])?.written ?? point(params?["toPoint"]) else { return nil }
            let elsewhere = params?["toTarget"]
            let window = elsewhere?["window"]?.numberValue.map { String(UInt32(windowID: $0)) }
            let there = (window ?? elsewhere?["app"]?.stringValue).map { ["in", Lines.quoted($0)] } ?? []
            let hold = params?["hold"]?.numberValue.flatMap { $0 == 0.3 ? nil : ["hold", $0.short] } ?? []
            return said(["drag"] + held + [place, "to", end] + hold + there)
        default: return nil
        }
    }

    static func simulator(_ entry: JournalEntry, variables: inout [Variable]) -> String? {
        guard let name = entry.action ?? entry.params?["action"]?.stringValue, let action = SimulatorAction(rawValue: name) else { return nil }
        func field(_ name: String) -> String { entry.params?[name]?.stringValue.map(Lines.quoted) ?? "" }
        let app = field("bundleIdentifier")
        let said: String? = switch action {
        case .boot: "boot"
        case .shutdown: "shutdown"
        case .install: "install \(field("path"))"
        case .uninstall: "uninstall \(app)"
        case .launch: "launch \(app)"
        case .terminate: "quit \(app)"
        case .openURL: "open \(field("url"))"
        case .button: "button \(field("button"))"
        case .privacy: "permission \(field("operation")) \(field("service")) \(app)"
        case .location: location(entry)
        case .appearance: "appearance \(field("appearance"))"
        case .pasteboard: entry.redactedLength == nil ? nil : "pasteboard set \(variable("text", entry, in: &variables))"
        default: nil
        }
        return said.map { "device " + $0.trimmingCharacters(in: .whitespaces) }
    }

    static func android(_ entry: JournalEntry) -> String? {
        guard let name = entry.action ?? entry.params?["action"]?.stringValue, let action = AndroidAction(rawValue: name) else { return nil }
        func field(_ name: String) -> String { entry.params?[name]?.stringValue.map(Lines.quoted) ?? "" }
        let app = field("package")
        let said: String? = switch action {
        case .boot: entry.params?["headless"]?.boolValue == true ? "boot headless" : "boot"
        case .shutdown: "shutdown"
        case .install: "install \(field("path"))"
        case .uninstall: "uninstall \(app)"
        case .launch: "launch \(app)"
        case .terminate: "quit \(app)"
        case .openURL: "open \(field("url"))" + (app.isEmpty ? "" : " in=\(app)")
        case .button: "button \(field("button"))"
        case .permission: "permission \(field("operation")) \(field("permission")) \(app)".replacingOccurrences(of: "  ", with: " ")
        case .location: location(entry)
        case .appearance: "appearance \(field("appearance"))"
        case .rotate: "rotate \(field("orientation"))"
        default: nil
        }
        return said.map { "device " + $0 }
    }

    private static func location(_ entry: JournalEntry) -> String {
        guard let latitude = entry.params?["latitude"]?.numberValue, let longitude = entry.params?["longitude"]?.numberValue else { return "location clear" }
        return "location \(latitude.short),\(longitude.short)"
    }

    /// The most stable way to find the element again: its identifier, then its role and label, then
    /// what the agent named it by, but never a ref, which ends with the app.
    static func target(_ entry: JournalEntry?, _ requested: JSONValue?) -> Lines.Target? {
        func named(_ role: String?, _ label: String) -> Lines.Target {
            guard let role = role.map(Render.shortRole), Render.printedRoles.contains(role.lowercased()) else { return .label(label) }
            return .named(role: role, label: label)
        }
        if let element = entry?.element {
            if let identifier = element.identifier, !identifier.isEmpty { return .identifier(identifier) }
            if let label = element.label, !label.isEmpty { return named(element.role, label) }
        }
        let selector = (requested ?? entry?.selector.flatMap { try? JSONValue(encoding: $0) }).flatMap { try? $0.decode(as: ElementSelector.self) }
        guard let selector else { return nil }
        if let identifier = selector.identifier { return .identifier(identifier, role: selector.role) }
        guard let text = selector.text, !text.isEmpty else { return nil }
        return selector.ocr == true ? .drawn(text) : named(selector.role, text)
    }

    static func point(_ value: JSONValue?) -> String? {
        guard let x = value?["x"]?.numberValue, let y = value?["y"]?.numberValue else { return nil }
        return "\(max(x, 0).short),\(max(y, 0).short)"
    }

    /// A YAML double-quoted string (JSON string syntax is valid YAML).
    static func quote(_ text: String) -> String {
        let data = (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}

extension Lines {
    /// A word of a line as it stands, or in double quotes when it holds a space or a quote.
    static func quoted(_ word: String) -> String {
        guard word.isEmpty || word.contains(where: { $0.isWhitespace || $0 == "\"" }) else { return word }
        return Render.quote(word, limit: .max, escaped: true)
    }
}
