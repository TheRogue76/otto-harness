import Foundation
import HarnessProtocol

/// What `launch` asks for: files and addresses to open with the app, and how to start it.
public struct LaunchLine: Equatable, Sendable {
    public var open: [String] = []
    public var arguments: [String] = []
    public var environment: [String: String] = [:]
    public var activate = false
    public var newInstance = false
    public var allowIdle = false
    public var appearance: String?
    public var language: String?
    public var locale: String?
    /// Seconds to wait for the first window.
    public var timeout: Double = 15

    static let options = ["appearance", "language", "locale", "arg", "env", "timeout"]

    /// A line that asks for the app and nothing more.
    public init() {}

    /// What follows the command word: files and addresses, the words `new`, `activate` and `idle`,
    /// and options.
    init(_ text: String) throws {
        let given = try LineWords(text, for: "launch", options: Self.options)
        for word in given.words {
            switch word.bare {
            case "new"?: newInstance = true
            case "activate"?: activate = true
            case "idle"?: allowIdle = true
            default:
                guard word.quoted || word.text.contains(where: { "/.~:".contains($0) }) else {
                    throw LineProblem("launch starts the app the lines are for; \(word.text) is no file or address to open with it: write its path, or put its name in double quotes")
                }
                open.append(word.text)
            }
        }
        arguments = given.values("arg")
        environment = try given.environment(for: "launch")
        appearance = try given.choice("appearance", of: ["light", "dark"], for: "launch")
        language = given.value("language")
        locale = given.value("locale")
        timeout = try given.number("timeout", in: 1...600, for: "launch") ?? 15
    }

    /// Starts `app`, or opens the line's files and addresses with it, in the window `window` names
    /// when it is running, and gives what came of it and the app it is now. `running` is what a
    /// running copy answers to, when that isn't `app`, such as for one given by its path. A line that asks for nothing more leaves an
    /// app with a window alone and asks a running one with none to open one. `sending` is called
    /// before the request that launches, which isn't safe to send twice.
    func run(
        app: String, running: String? = nil, window: String?, on connection: HarnessConnection, sending: () -> Void = {}
    ) throws -> (reply: String, app: AppRef?) {
        guard Target.simulatorDevice(in: app) == nil, Target.androidDevice(in: app) == nil else {
            throw LineProblem("launch starts an app on this computer; on a device, write device launch <app id>.")
        }
        let isPlain = self == LaunchLine()
        let running = running ?? app
        var windows: [WindowInfo]?
        do {
            windows = try connection.call(WindowsMethod.self, .init(app: running)).windows
        } catch let error as RPCError where newInstance || MCPTools.isNotRunning(error) {}
        if isPlain, let window = windows?.first { return ("already running", window.app) }
        let opensIn: UInt32? = try open.isEmpty || newInstance ? nil : windows.flatMap { windows in
            try window.map { try UInt32($0) ?? WindowTitles.id(of: $0, in: windows, app: app) }
        }
        sending()
        let result = try connection.call(LaunchMethod.self, .init(
            app: windows == nil || newInstance ? app : running, arguments: arguments, environment: environment, open: open.map { LaunchMethod.openItem($0) }, activate: activate,
            timeout: timeout, newInstance: newInstance ? true : nil, appearance: appearance, language: language, locale: locale,
            allowIdleWhenCovered: allowIdle ? true : nil, window: opensIn, openWindow: open.isEmpty ? true : nil
        ), timeout: timeout + LineSession.margin)
        return (reply(result, hadWindow: windows?.isEmpty == false, isPlain: isPlain), result.app)
    }

    /// The reply for a launch: whether it started the app, as which process for a new copy, its
    /// window, and unless the line `isPlain` the helper's notes.
    private func reply(_ result: LaunchMethod.Result, hadWindow: Bool, isPlain: Bool) -> String {
        let title = result.windows.first.map { "window \"\($0.title)\"" }
        let notes = isPlain ? [] : Lines.messages(result.notices ?? [])
        var parts: [String]
        if !result.alreadyRunning {
            parts = [newInstance ? "launched another copy, pid \(result.app.pid)" : "launched"] + [title].compactMap(\.self)
        } else if !open.isEmpty {
            parts = ["asked the running app to open " + (open.count == 1 ? "it" : "them")]
        } else if hadWindow {
            parts = ["already running"]
        } else {
            guard let title else { return (["already running, with no window; a menu command may open one, like menu File > New"] + notes).joined(separator: "; ") }
            parts = ["already running; opened \(title)"]
        }
        parts += notes
        return parts.joined(separator: "; ")
    }
}
