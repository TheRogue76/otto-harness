import Foundation
import HarnessProtocol

/// What `device` asks of a simulator or an Android device, before it is known which of the two the
/// session is for.
public struct DeviceLine: Equatable, Sendable {
    public enum Action: String, CaseIterable, Sendable {
        case list, boot, shutdown, install, uninstall, launch, quit, open, button, permission, location, appearance, rotate
        case statusBar = "status-bar"
        case push, pasteboard
    }

    /// The request a line comes to.
    enum Request {
        case simulator(SimulatorMethod.Params)
        case android(AndroidMethod.Params)
    }

    public var action: Action
    /// The words after the action, in order.
    public var words: [String] = []
    /// Values by option name, for `status-bar` and `open`.
    public var options: [String: String] = [:]
    /// The arguments and environment of `launch`.
    public var arguments: [String] = []
    public var environment: [String: String] = [:]

    /// The form of an action, as its refusals give it.
    static func form(_ action: Action) -> String {
        let rest = switch action {
        case .list, .shutdown: ""
        case .boot: " [headless]"
        case .install: " <path>"
        case .uninstall, .quit: " <app id>"
        case .launch: " <app id> [arg=<argument> …] [env=<name>=<value> …]"
        case .open: " <url> [in=<app id>]"
        case .button: " <name>"
        case .permission: " <grant|revoke|reset> <what> <app id>"
        case .location: " <latitude>,<longitude>, or device location clear"
        case .appearance: " <light|dark>"
        case .rotate: " <left|right> on a simulator, <portrait|landscape|reverse-portrait|reverse-landscape|auto> on Android"
        case .statusBar: " <option=value …>, or device status-bar clear; the options are time=, battery=, battery-state=, wifi=, cellular=, network= and carrier="
        case .push: " <app id> <payload as JSON>"
        case .pasteboard: ", or device pasteboard set <text>"
        }
        return "device " + action.rawValue + rest
    }

    private static let batteryStates = ["charging", "charged", "discharging"]

    /// What follows the command word: the action, then what it takes.
    init(_ text: String) throws {
        let name = text.drop { $0.isWhitespace }.prefix { !$0.isWhitespace }
        let written = text[name.endIndex...].drop { $0.isWhitespace }
        let rest = written.trimmingCharacters(in: .whitespaces)
        guard let action = Action(rawValue: name.lowercased()) else {
            let start = name.isEmpty ? "device needs an action" : "device has no action \(name)"
            throw LineProblem("\(start); its actions are \(Action.allCases.map(\.rawValue).joined(separator: ", "))")
        }
        self.action = action
        let wanted = LineProblem("write \(Self.form(action))")
        switch action {
        case .push:
            let app = rest.prefix { !$0.isWhitespace }
            let payload = rest.dropFirst(app.count).trimmingCharacters(in: .whitespaces)
            guard !payload.isEmpty else { throw wanted }
            words = [String(app), payload]
        case .pasteboard:
            let operation = written.prefix { !$0.isWhitespace }
            let text = written.dropFirst(operation.count).dropFirst()
            switch operation.lowercased() {
            case "", "get":
                guard text.allSatisfy(\.isWhitespace) else { throw wanted }
            case "set":
                guard !text.isEmpty else { throw wanted }
                if let problem = Lines.unclosed(text, for: "device pasteboard set") { throw LineProblem(problem) }
                words = [Lines.unquoted(String(text))]
            default: throw wanted
            }
        default:
            let names: [String] = switch action {
            case .launch: ["arg", "env"]
            case .open: ["in"]
            case .statusBar: ["time", "battery", "battery-state", "wifi", "cellular", "network", "carrier"]
            default: []
            }
            let given = try LineWords(rest, for: "device \(action.rawValue)", options: names)
            words = given.words.map(\.text)
            arguments = given.values("arg")
            environment = try given.environment(for: "device launch")
            for (name, value) in given.options where !["arg", "env"].contains(name) { options[name] = value }
            guard takes(words) else { throw wanted }
            try checkStatusBar(given)
        }
    }

    /// Whether `words` are as many as the action takes, and those it has a list for are on it.
    private func takes(_ words: [String]) -> Bool {
        let first = words.first?.lowercased()
        return switch action {
        case .list, .shutdown: words.isEmpty
        case .boot: words.isEmpty || (words.count == 1 && first == "headless")
        case .install, .uninstall, .launch, .quit, .open, .button, .rotate: words.count == 1
        case .permission: (first == "reset" ? 2...3 : 3...3).contains(words.count) && ["grant", "revoke", "reset"].contains(first)
        case .location: words == ["clear"] || Self.place(words) != nil
        case .appearance: words.count == 1 && ["light", "dark"].contains(first)
        case .statusBar: words == ["clear"] ? options.isEmpty : words.isEmpty && !options.isEmpty
        case .push, .pasteboard: true
        }
    }

    private func checkStatusBar(_ given: LineWords) throws {
        guard action == .statusBar else { return }
        for (name, most) in [("battery", 100.0), ("wifi", 3), ("cellular", 4)] {
            _ = try given.number(name, in: 0...most, for: "device status-bar")
        }
        _ = try given.choice("battery-state", of: Self.batteryStates, for: "device status-bar")
    }

    /// The latitude and longitude `words` give, written `37.33,-122.03` with or without a space.
    private static func place(_ words: [String]) -> (latitude: Double, longitude: Double)? {
        Lines.pair(words.joined(separator: " ")).map { ($0.0, $0.1) }
    }

    private var statusBar: StatusBarOverrides? {
        guard !options.isEmpty else { return nil }
        func whole(_ name: String) -> Int? { options[name].flatMap(Double.init).map { Int(bounded: $0) } }
        return StatusBarOverrides(
            time: options["time"], batteryLevel: whole("battery"), batteryState: options["battery-state"]?.lowercased(), wifiBars: whole("wifi"),
            cellularBars: whole("cellular"), dataNetwork: options["network"], operatorName: options["carrier"]
        )
    }

    /// The request for the device `target` names, or why there is none. A path that isn't whole
    /// starts from `directory`.
    func request(for target: Target, directory: String = FileManager.default.currentDirectoryPath) throws -> Request {
        if let device = target.simulatorDevice {
            var params = try simulator(device)
            params.path = params.path.map { LaunchMethod.openItem($0, relativeTo: directory) }
            return .simulator(params)
        }
        if let device = target.androidDevice {
            var params = try android(device)
            params.path = params.path.map { LaunchMethod.openItem($0, relativeTo: directory) }
            return .android(params)
        }
        throw LineProblem("device works on the device named as the app: sim:<device> for an iOS Simulator, android:<device> for Android, and booted for the one running, like sim:booted")
    }

    private func simulator(_ device: String) throws -> SimulatorMethod.Params {
        var params = SimulatorMethod.Params(action: .list, device: action == .list ? nil : device)
        let first = words.first
        switch action {
        case .list: break
        case .boot:
            guard words.isEmpty else { throw LineProblem("headless is for Android emulators; write device boot") }
            params.action = .boot
        case .shutdown: params.action = .shutdown
        case .install:
            params.action = .install
            params.path = first
        case .uninstall:
            params.action = .uninstall
            params.bundleIdentifier = first
        case .launch:
            params.action = .launch
            params.bundleIdentifier = first
            params.arguments = arguments
            params.environment = environment
        case .quit:
            params.action = .terminate
            params.bundleIdentifier = first
        case .open:
            guard options.isEmpty else { throw LineProblem("in= is for Android; a simulator picks the app itself") }
            params.action = .openURL
            params.url = first
        case .button:
            params.action = .button
            params.button = try Self.button(first, SimulatorButton.self, on: "a simulator")
        case .permission:
            params.action = .privacy
            params.operation = first?.lowercased()
            params.service = words[1]
            params.bundleIdentifier = words.count > 2 ? words[2] : nil
        case .location:
            params.action = .location
            params.operation = words == ["clear"] ? "clear" : "set"
            (params.latitude, params.longitude) = Self.place(words).map { ($0.latitude, $0.longitude) } ?? (nil, nil)
        case .appearance:
            params.action = .appearance
            params.appearance = first?.lowercased()
        case .rotate:
            params.action = .button
            params.button = try Self.button(first.map { "rotate-" + $0 }, SimulatorButton.self, on: "a simulator", saying: "rotate takes left or right on a simulator")
        case .statusBar:
            params.action = .statusBar
            params.operation = statusBar == nil ? "clear" : "override"
            params.statusBar = statusBar
        case .push:
            params.action = .push
            params.bundleIdentifier = first
            params.payload = words[1]
        case .pasteboard:
            params.action = .pasteboard
            params.operation = first == nil ? "get" : "set"
            params.text = first
        }
        return params
    }

    private func android(_ device: String) throws -> AndroidMethod.Params {
        var params = AndroidMethod.Params(action: .list, device: action == .list ? nil : device)
        let first = words.first
        switch action {
        case .list: break
        case .boot:
            params.action = .boot
            params.headless = words.isEmpty ? nil : true
        case .shutdown: params.action = .shutdown
        case .install:
            params.action = .install
            params.path = first
        case .uninstall:
            params.action = .uninstall
            params.package = first
        case .launch:
            guard arguments.isEmpty, environment.isEmpty else { throw LineProblem("arg= and env= are for simulators; Android starts an app without them") }
            params.action = .launch
            params.package = first
        case .quit:
            params.action = .terminate
            params.package = first
        case .open:
            params.action = .openURL
            params.url = first
            params.package = options["in"]
        case .button:
            params.action = .button
            params.button = try Self.button(first, AndroidButton.self, on: "Android")
        case .permission:
            guard first?.lowercased() != "reset" || words.count == 2 else {
                throw LineProblem("on Android, device permission reset <app id> takes back every permission of an app; revoke takes back one")
            }
            params.action = .permission
            params.operation = first?.lowercased()
            params.package = words.last
            params.permission = words.count > 2 ? words[1] : nil
        case .location:
            params.action = .location
            params.operation = words == ["clear"] ? "clear" : "set"
            (params.latitude, params.longitude) = Self.place(words).map { ($0.latitude, $0.longitude) } ?? (nil, nil)
        case .appearance:
            params.action = .appearance
            params.appearance = first?.lowercased()
        case .rotate:
            let turns = ["portrait", "landscape", "reverse-portrait", "reverse-landscape", "auto"]
            guard let turn = first?.lowercased(), turns.contains(turn) else { throw LineProblem("rotate takes \(turns.joined(separator: ", ")) on Android") }
            params.action = .rotate
            params.orientation = turn
        case .statusBar:
            guard options["network"] == nil, options["carrier"] == nil else { throw LineProblem("network= and carrier= are for simulators; Android's status bar has neither") }
            params.action = .statusBar
            params.operation = statusBar == nil ? "clear" : "set"
            params.statusBar = statusBar
        case .push, .pasteboard:
            throw LineProblem("device \(action.rawValue) is for iOS Simulators; Android has none")
        }
        return params
    }

    /// The button `name` names, or a refusal listing those there are.
    private static func button<Button: RawRepresentable & CaseIterable>(
        _ name: String?, _ type: Button.Type, on device: String, saying refusal: String? = nil
    ) throws -> Button where Button.RawValue == String {
        if let button = name.flatMap({ Button(rawValue: $0.lowercased()) }) { return button }
        throw LineProblem(refusal ?? "the buttons on \(device) are \(Button.allCases.map(\.rawValue).joined(separator: ", "))")
    }
}
