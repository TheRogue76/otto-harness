import Foundation
import HarnessProtocol
import Yams

/// A scripted UI check: setup, steps and teardown, run against the helper the way an agent would.
public struct Flow: Equatable, Sendable {
    public var name: String
    /// The app steps act on unless they name another.
    public var app: String?
    /// Restrictions added to the user's policy while the flow runs.
    public var restrictions: PolicyRestrictions
    /// Failure artifacts go to the user's Library instead of next to the flow, since they may show
    /// personal data.
    public var isPrivate: Bool
    /// The platforms the flow runs on (`macos`, `linux`); nil runs it everywhere.
    public var platforms: Set<String>?
    /// The oldest major macOS version the flow runs on there (`min_macos`); nil runs it on any.
    public var minimumMacOS: Int?
    /// Apps whose running copy makes the flow skip (`skip_if_running`): flows that start an app
    /// with launch arguments leave the user's own copy alone.
    public var skipIfRunning: [String] = []
    public var setup: [FlowStep]
    public var steps: [FlowStep]
    public var teardown: [FlowStep]
    public var path: String?

    public init(
        name: String, app: String? = nil, restrictions: PolicyRestrictions = .init(), isPrivate: Bool = false,
        setup: [FlowStep] = [], steps: [FlowStep] = [], teardown: [FlowStep] = [], path: String? = nil
    ) {
        self.name = name
        self.app = app
        self.restrictions = restrictions
        self.isPrivate = isPrivate
        self.setup = setup
        self.steps = steps
        self.teardown = teardown
        self.path = path
    }
}

/// One step of a flow: a line as `do` takes it, or a shell command, with when and where it runs.
public struct FlowStep: Equatable, Sendable {
    public var action: Action
    /// The app the line is for; nil means the flow's.
    public var app: String?
    /// The window the line is for, by its ID or part of its title; nil means the focused one.
    public var window: String?
    /// What the step's result is called: the copy a `launch` or a `build` starts, so that later
    /// steps can say `app:` with it, or the file a `see` saves.
    public var name: String?
    /// Run the step only when this element is there; otherwise it's skipped.
    public var onlyIf: Lines.Target?
    /// Run a `quit` only when this flow launched the app; otherwise it's skipped.
    public var onlyIfLaunched = false
    /// The step passes only if the policy refuses it, which proves the policy is in force.
    public var mustBeRefused = false
    /// The platforms the step runs on (`macos`, `linux`); nil runs it everywhere.
    public var platforms: Set<String>?
    /// The step as reports give it: its line, without the text it types or sets.
    public var summary: String

    public init(action: Action, app: String? = nil, window: String? = nil, name: String? = nil, onlyIf: Lines.Target? = nil, summary: String) {
        self.action = action
        self.app = app
        self.window = window
        self.name = name
        self.onlyIf = onlyIf
        self.summary = summary
    }

    public enum Action: Equatable, Sendable {
        /// A line, and what it says.
        case line(String, Lines.Command)
        /// A command for the shell, run in the flow's folder.
        case shell(String)
    }

    /// Whether the step needs an app to act on.
    public var needsApp: Bool {
        guard case .line(_, let command) = action else { return false }
        return command.needsApp
    }
}

public struct FlowError: Error, CustomStringConvertible, Equatable {
    public var description: String

    public init(_ description: String) {
        self.description = description
    }
}

/// Reads flow files.
public enum FlowParser {
    static let topLevelKeys: Set<String> = [
        "name", "app", "vars", "policy", "private", "platforms", "min_macos", "skip_if_running", "setup", "steps", "teardown",
    ]
    static let platformNames: Set<String> = ["macos", "linux"]
    static let stepKeys: Set<String> = ["do", "shell", "app", "window", "as", "only_if", "if_launched", "refused", "platform"]
    /// The phases of a flow, each a list of steps.
    static let phases = ["setup", "steps", "teardown"]

    /// Parses a flow file, filling `${name}` variables from the file's `vars`, then `overrides`.
    public static func parse(file path: String, overrides: [String: String] = [:]) throws -> Flow {
        let text: String
        do {
            text = try String(contentsOfFile: path, encoding: .utf8)
        } catch {
            throw FlowError("\(path): can't read it (\(error.localizedDescription))")
        }
        do {
            return try parse(text, path: path, overrides: overrides)
        } catch let error as FlowError {
            throw FlowError("\(path): \(error.description)")
        }
    }

    public static func parse(_ text: String, path: String? = nil, overrides: [String: String] = [:]) throws -> Flow {
        let loaded: Any?
        do {
            loaded = try Yams.load(yaml: FlowLines.quoted(in: text))
        } catch let error as FlowError {
            throw error
        } catch {
            throw FlowError("invalid YAML: \(error)")
        }
        guard let document = loaded as? [String: Any] else {
            throw FlowError("a flow is a mapping with `steps:` and optionally `name`, `app`, `vars`, `policy`, `private`, `setup` and `teardown`")
        }
        if let unknown = document.keys.sorted().first(where: { !topLevelKeys.contains($0) }) {
            throw FlowError("unknown key `\(unknown)`")
        }
        let variables = try variables(document["vars"], overrides: overrides, path: path)
        let resolved = try substitute(document.filter { !phases.contains($0.key) }, variables: variables, location: "flow") as? [String: Any] ?? [:]

        let fileName = path.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
        let name = try string(resolved["name"], "name", optional: true) ?? fileName ?? "Untitled flow"
        var flow = Flow(
            name: name,
            app: try string(resolved["app"], "app", optional: true),
            isPrivate: try bool(resolved["private"], "private") ?? false,
            path: path
        )
        if flow.app?.allSatisfy(\.isWhitespace) == true { throw FlowError("`app` is there and empty") }
        if let policy = resolved["policy"] {
            guard let map = policy as? [String: Any] else { throw FlowError("`policy` takes `blocked` and `read_only` lists and `background_only`") }
            if let unknown = map.keys.sorted().first(where: { !["blocked", "read_only", "background_only"].contains($0) }) {
                throw FlowError("unknown key `\(unknown)` in policy; use `blocked`, `read_only` and `background_only`")
            }
            flow.restrictions = PolicyRestrictions(
                blocked: try strings(map["blocked"], "policy.blocked"),
                readOnly: try strings(map["read_only"], "policy.read_only"),
                backgroundOnly: try bool(map["background_only"], "policy.background_only") == true ? true : nil
            )
        }
        flow.platforms = try platforms(resolved["platforms"], "platforms")
        flow.minimumMacOS = try number(resolved["min_macos"], "min_macos").map { Int(bounded: $0) }
        flow.skipIfRunning = try strings(resolved["skip_if_running"], "skip_if_running")
        flow.setup = try steps(document["setup"], phase: "setup", variables: variables, flowApp: flow.app)
        flow.steps = try steps(document["steps"], phase: "steps", variables: variables, flowApp: flow.app)
        flow.teardown = try steps(document["teardown"], phase: "teardown", variables: variables, flowApp: flow.app)
        guard !flow.steps.isEmpty else { throw FlowError("the flow has no `steps`") }
        return flow
    }

    static func variables(_ raw: Any?, overrides: [String: String], path: String?) throws -> [String: String?] {
        var variables: [String: String?] = [
            "home": HarnessPaths.homeDirectory,
            "flow_dir": path.map { URL(fileURLWithPath: $0).standardizedFileURL.deletingLastPathComponent().path }
                ?? FileManager.default.currentDirectoryPath,
        ]
        if let raw {
            guard let map = raw as? [String: Any] else { throw FlowError("`vars` is a mapping of names to values") }
            for (name, value) in map {
                variables[name] = value is NSNull ? String?.none : scalarText(value)
            }
        }
        for (name, value) in overrides { variables[name] = value }
        return try expandReferences(in: variables)
    }

    /// Variables whose values use other variables (`folder: "${home}/x"`), expanded; a cycle is an error.
    static func expandReferences(in variables: [String: String?]) throws -> [String: String?] {
        var expanded = variables
        for _ in 0...variables.count {
            var changed = false
            for (name, value) in expanded {
                guard let value, value.contains("${") else { continue }
                let next = try substitute(value, variables: expanded)
                if next != value {
                    expanded[name] = next
                    changed = true
                }
            }
            if !changed { break }
        }
        if let name = expanded.first(where: { $0.value?.contains("${") == true })?.key {
            throw FlowError("variable `\(name)` refers to itself through other variables")
        }
        return expanded
    }

    static func substitute(_ value: Any, variables: [String: String?], location: String) throws -> Any {
        switch value {
        case let text as String:
            return try substitute(text, variables: variables)
        case let list as [Any]:
            return try list.map { try substitute($0, variables: variables, location: location) }
        case let map as [String: Any]:
            var result: [String: Any] = [:]
            for (key, item) in map where key != "vars" {
                result[key] = try substitute(item, variables: variables, location: location)
            }
            return result
        default:
            return value
        }
    }

    /// A step with its variables filled in: in its line and in the element of `only_if`, a value that
    /// goes inside double quotes has its own quotes and backslashes escaped, so that it stays what it
    /// is; everywhere else values go in as they are.
    static func substitute(step: Any, variables: [String: String?]) throws -> Any {
        if let line = step as? String { return try substitute(line, variables: variables, inLine: true) }
        guard let map = step as? [String: Any] else { return step }
        var filled = map
        for (key, value) in map {
            guard ["do", "only_if"].contains(key), let line = value as? String else {
                filled[key] = try substitute(value, variables: variables, location: key)
                continue
            }
            filled[key] = try substitute(line, variables: variables, inLine: true)
        }
        return filled
    }

    /// Whether `text`, the start of a line, ends inside double quotes.
    private static func isInsideQuotes(_ text: String) -> Bool {
        var inside = false
        var escaped = false
        for character in text {
            if escaped {
                escaped = false
            } else if character == "\\", inside {
                escaped = true
            } else if character == "\"" {
                inside.toggle()
            }
        }
        return inside
    }

    static func substitute(_ text: String, variables: [String: String?], inLine: Bool = false) throws -> String {
        var result = ""
        var rest = Substring(text)
        while let start = rest.range(of: "${") {
            result += rest[..<start.lowerBound]
            guard let end = rest[start.upperBound...].firstIndex(of: "}") else {
                throw FlowError("unclosed `${` in “\(text)”")
            }
            let name = String(rest[start.upperBound..<end])
            guard let entry = variables[name] else {
                throw FlowError("unknown variable `${\(name)}`; define it under `vars` or pass --var \(name)=…")
            }
            guard let value = entry else {
                throw FlowError("variable `\(name)` has no value; pass --var \(name)=…")
            }
            let isQuoted = inLine && isInsideQuotes(result)
            result += isQuoted ? value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") : value
            rest = rest[rest.index(after: end)...]
        }
        return result + rest
    }

    static func steps(_ raw: Any?, phase: String, variables: [String: String?], flowApp: String?) throws -> [FlowStep] {
        guard let raw else { return [] }
        guard let list = raw as? [Any] else { throw FlowError("`\(phase)` is a list of steps") }
        return try list.enumerated().map { index, item in
            do {
                return try step(substitute(step: item, variables: variables), flowApp: flowApp)
            } catch let error as FlowError {
                throw FlowError("step \(index + 1) in \(phase): \(error.description)")
            }
        }
    }

    /// Why a step that is neither a line nor a mapping with one can't be read.
    static let stepsAreLines = "a step is a line since Otto 3, as `do` takes it, like - press \"Save\", and this flow is written another way; this guide has the new form of each step: https://github.com/TheRogue76/otto-harness/blob/main/docs/moving-to-3.md#flows"

    static func step(_ raw: Any, flowApp: String?) throws -> FlowStep {
        if let line = raw as? String { return try step(line: line, [:], flowApp: flowApp) }
        guard let map = raw as? [String: Any], map["do"] != nil || map["shell"] != nil else { throw FlowError(stepsAreLines) }
        if let unknown = map.keys.sorted().first(where: { !stepKeys.contains($0) }) {
            throw FlowError("unknown key `\(unknown)`; beside `do` or `shell` a step takes \(stepKeys.subtracting(["do", "shell"]).sorted().joined(separator: ", "))")
        }
        guard map["shell"] != nil else {
            guard let line = map["do"] as? String else { throw FlowError("`do` takes one line, like do: press \"Save\"") }
            return try step(line: line, map, flowApp: flowApp)
        }
        guard map["do"] == nil else { throw FlowError("a step has `do` or `shell`, not both") }
        guard let command = map["shell"] as? String else { throw FlowError("`shell` takes a command as text") }
        if let key = ["as", "if_launched", "refused"].first(where: { map[$0] != nil }) { throw FlowError("`\(key)` goes with a line, not with `shell`") }
        var step = FlowStep(action: .shell(command), summary: "shell \(command)")
        try addTarget(map, to: &step)
        if map["only_if"] == nil, let key = ["app", "window"].first(where: { map[$0] != nil }) {
            throw FlowError("`\(key)` beside `shell` says where `only_if` looks, and there is none")
        }
        if map["only_if"] != nil, step.app ?? flowApp == nil { throw FlowError("`only_if` needs an app to look in: add `app:` to the flow or the step") }
        try addConditions(map, to: &step)
        return step
    }

    /// The step a line is, with the keys beside it in `map`.
    static func step(line: String, _ map: [String: Any], flowApp: String?) throws -> FlowStep {
        let command: Lines.Command
        switch Lines.parse(line) {
        case .command(let parsed): command = parsed
        case .problem(let problem): throw FlowError("`\(line)`: \(problem)")
        case .blank: throw FlowError("the step has no line")
        }
        var step = FlowStep(action: .line(line, command), summary: command.summary(of: line))
        try addTarget(map, to: &step)
        step.name = try string(map["as"], "as", optional: true)
        step.onlyIfLaunched = try bool(map["if_launched"], "if_launched") ?? false
        step.mustBeRefused = try bool(map["refused"], "refused") ?? false
        try check(command, step)
        guard let app = step.app ?? flowApp else {
            if command.needsApp { throw FlowError("`\(line)`: say which app: add `app:` to the flow or the step") }
            try addConditions(map, to: &step)
            return step
        }
        if case .device(let device) = command {
            do {
                _ = try device.request(for: Target(app: app))
            } catch let problem as LineProblem {
                throw FlowError("`\(line)`: \(problem.message)")
            }
        }
        if step.name != nil { step.summary += " as \(step.name ?? "")" }
        if step.onlyIfLaunched { step.summary += " (if this flow launched it)" }
        if step.mustBeRefused { step.summary += " (must be refused)" }
        try addConditions(map, to: &step)
        return step
    }

    /// Adds the app and the window a step names; one that is named and empty is refused, since it
    /// would mean the flow's app or the focused window.
    private static func addTarget(_ map: [String: Any], to step: inout FlowStep) throws {
        for key in ["app", "window", "as"] where map[key] != nil {
            guard try string(map[key], key, optional: true)?.allSatisfy(\.isWhitespace) == false else { throw FlowError("`\(key)` is there and empty") }
        }
        step.app = try string(map["app"], "app", optional: true)
        step.window = try string(map["window"], "window", optional: true)
    }

    /// Refuses `as` and `if_launched` beside a line they do nothing for.
    private static func check(_ command: Lines.Command, _ step: FlowStep) throws {
        if step.onlyIfLaunched {
            guard case .quit = command else { throw FlowError("`if_launched` goes with quit") }
        }
        guard step.name != nil else { return }
        switch command {
        case .launch, .see: return
        case .build(let line) where line.run: return
        default: throw FlowError("`as` names the copy that launch or build … run starts, or the file see saves")
        }
    }

    /// Adds when and where a step runs.
    private static func addConditions(_ map: [String: Any], to step: inout FlowStep) throws {
        if let condition = try string(map["only_if"], "only_if", optional: true) {
            let target = try element(condition)
            step.onlyIf = target
            step.summary += " (only if \(target.written))"
        } else if map["only_if"] != nil {
            throw FlowError("`only_if` needs an element, as a line names one")
        }
        if let platforms = try platforms(map["platform"], "platform") {
            step.platforms = platforms
            step.summary += " (\(platforms.sorted().joined(separator: ", ")) only)"
        }
    }

    /// The element `only_if` names, as a line names one, or a role alone. Anything else is refused: a
    /// guard that can't be read would never let its step run, and no one would know.
    static func element(_ text: String) throws -> Lines.Target {
        let start = Substring(text.trimmingCharacters(in: .whitespaces))
        let wanted = FlowError(
            "`only_if: \(text)` isn't an element as a line names one: its label in double quotes, like only_if: \"Save\", its role and label, like button \"Save\", or its identifier, like #save"
        )
        guard let (target, after) = Lines.drawnText(start) ?? Lines.elementPrefix(start) ?? Lines.kind(start), after.allSatisfy(\.isWhitespace) else { throw wanted }
        if case .ref = target { throw FlowError("`only_if: \(text)` names a ref, which ends with the app: use the element's label or identifier") }
        if case .label(let label) = target, label.isEmpty || Lines.elementPrefix(Substring(label))?.1.isEmpty == true, label.contains("\"") || label.isEmpty { throw wanted }
        return target
    }

    /// A platform name or list of them, checked.
    static func platforms(_ raw: Any?, _ key: String) throws -> Set<String>? {
        guard let raw else { return nil }
        let names: [String]
        if let one = raw as? String {
            names = [one]
        } else if let list = raw as? [Any], list.allSatisfy({ $0 is String }) {
            names = list.compactMap { $0 as? String }
        } else {
            throw FlowError("`\(key)` takes macos, linux or a list of them")
        }
        let lowered = Set(names.map { $0.lowercased() })
        if let unknown = lowered.sorted().first(where: { !platformNames.contains($0) }) {
            throw FlowError("unknown platform `\(unknown)` in `\(key)`; use macos or linux")
        }
        guard !lowered.isEmpty else { throw FlowError("`\(key)` needs at least one platform") }
        return lowered
    }

    static func scalarText(_ value: Any) -> String {
        switch value {
        case let text as String: text
        case let flag as Bool: flag ? "true" : "false"
        case let number as Int: String(number)
        case let number as Double: number.short
        default: String(describing: value)
        }
    }

    static func string(_ value: Any?, _ key: String, optional: Bool) throws -> String? {
        guard let value, !(value is NSNull) else { return nil }
        if value is [Any] || value is [String: Any] { throw FlowError("`\(key)` should be text") }
        return scalarText(value)
    }

    static func strings(_ value: Any?, _ key: String) throws -> [String] {
        guard let value, !(value is NSNull) else { return [] }
        guard let list = value as? [Any] else { throw FlowError("`\(key)` should be a list") }
        return try list.map { item in
            guard let text = try string(item, key, optional: true) else { throw FlowError("`\(key)` has an empty item") }
            return text
        }
    }

    static func bool(_ value: Any?, _ key: String) throws -> Bool? {
        guard let value, !(value is NSNull) else { return nil }
        guard let flag = value as? Bool else { throw FlowError("`\(key)` should be true or false") }
        return flag
    }

    static func number(_ value: Any?, _ key: String) throws -> Double? {
        guard let value, !(value is NSNull) else { return nil }
        if let number = value as? Int { return Double(number) }
        if let number = value as? Double { return number }
        if let text = value as? String, let number = Double(text) { return number }
        throw FlowError("`\(key)` should be a number")
    }
}

extension Lines.Command {
    /// `line`, which is this command, as a report gives it: without the text it types, sets or
    /// pastes.
    func summary(of line: String) -> String {
        func hiding(_ text: String?) -> String { "(\(text?.count ?? 0) characters)" }
        return switch self {
        case .act(.setValue, let element?, let text): "set \(element.written) \(hiding(text))"
        case .act(.type, _, let text): "type \(hiding(text))"
        case .act(.paste, _, let text): "paste \(hiding(text))"
        case .real(.type, let text): "type real \(hiding(text))"
        case .device(let device) where device.action == .pasteboard: "device pasteboard \(device.words.isEmpty ? "" : "set " + hiding(device.words[0]))"
        default: line
        }
    }
}
