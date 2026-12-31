import Foundation
import HarnessCore
import HarnessProtocol
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Quitting Linux desktop apps, and finding what starts them.
public enum LinuxApps {
    /// How to start an app: the program and the arguments its desktop entry gives.
    struct Command: Equatable {
        var executable: String
        var arguments: [String]
    }

    public static func quit(_ params: QuitMethod.Params, context: ActionContext = .unattended) async throws -> QuitMethod.Result {
        try refuseDevices(params.app, verb: "stop an app on", android: "android terminate", simulator: "sim terminate")
        guard let app = try? await runningApp(params.app) else {
            return QuitMethod.Result(app: AppRef(name: params.app, bundleIdentifier: nil, pid: 0), quit: true, message: "\(params.app) wasn't running.")
        }
        try OwnUI.refuse(app)
        guard app.pid > 0, isAlive(app.pid) else {
            return QuitMethod.Result(app: app, quit: true, message: "\(app.name) wasn't running.")
        }
        try await context.ask(before: AskedStep(params.force ? .quitForced : .other("Quit \(app.name)?"), in: app))
        LinuxDepartures.shared.note(app.pid)
        LinuxDepartures.shared.remember(app, command: (try? LinuxBrowser.running(app.pid, name: app.name))?.command)
        kill(app.pid, params.force ? SIGKILL : SIGTERM)
        let deadline = Date().addingTimeInterval(params.timeout)
        while Date() < deadline, isAlive(app.pid) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if !isAlive(app.pid) {
            return QuitMethod.Result(app: app, quit: true, message: "\(app.name) quit.")
        }
        return QuitMethod.Result(
            app: app, quit: false,
            message: "\(app.name) is still running; it may be asking to save changes. look shows what it asks; quit force kills it, and unsaved work is lost."
        )
    }

    static func refuseDevices(_ app: String, verb: String, android: String, simulator: String) throws {
        if let device = Target.androidDevice(in: app) {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "To \(verb) Android, use `\(android) \(device) <package>`.")
        }
        if Target.simulatorDevice(in: app) != nil {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "iOS Simulators need macOS.")
        }
    }

    /// The running app a name, a pid or the path of its program means, as a reference.
    static func runningApp(_ query: String) async throws -> AppRef {
        let apps = try await ATSPI.apps(on: ATSPIBus.shared.connection())
        if let app = try? LaunchTarget.pick(query, from: apps) { return LinuxDesktop.ref(of: app) }
        return try LinuxDesktop.ref(of: LaunchTarget.pick(query, from: await UnlistedWindows.apps(besides: apps)))
    }

    /// Whether the app's windows have something in them: GTK shows a window before its contents
    /// reach the accessibility tree.
    static func hasContent(_ query: String) async -> Bool {
        guard let connection = try? await ATSPIBus.shared.connection(),
              let app = try? LinuxDesktop.pick(query, from: try await ATSPI.apps(on: connection)),
              let items = try? await ATSPI.items(of: app.bus, on: connection) else { return false }
        let children = ATSPI.children(of: items)
        return items.contains { $0.parent == ATSPI.root && LinuxDesktop.windowRoles.contains($0.role) && !(children[$0.path] ?? []).isEmpty }
    }

    /// Whether a process exists and hasn't exited.
    static func isAlive(_ pid: pid_t) -> Bool {
        guard kill(pid, 0) == 0 else { return false }
        guard let stat = try? String(contentsOfFile: "/proc/\(pid)/stat", encoding: .utf8),
              let close = stat.lastIndex(of: ")") else { return true }
        let state = stat[stat.index(after: close)...].split(separator: " ").first
        return state != "Z" && state != "X"
    }

    /// The command that starts the app a name means: a path, a desktop entry, or a program
    /// named like the app next to the helper or on PATH.
    static func command(
        for name: String, environment: [String: String] = ProcessInfo.processInfo.environment,
        helperDirectory: String = (CommandLine.arguments.first.map { ($0 as NSString).deletingLastPathComponent }) ?? ""
    ) -> Command? {
        let files = FileManager.default
        if name.contains("/") {
            return files.isExecutableFile(atPath: name) ? Command(executable: name, arguments: []) : nil
        }
        for directory in applicationDirectories(environment) {
            guard let entries = try? files.contentsOfDirectory(atPath: directory) else { continue }
            for entry in entries.sorted() where entry.hasSuffix(".desktop") {
                guard let text = try? String(contentsOfFile: "\(directory)/\(entry)", encoding: .utf8),
                      let desktop = DesktopEntry(text), !desktop.hidden else { continue }
                let id = String(entry.dropLast(".desktop".count))
                let names = [desktop.name, id, String(id.split(separator: ".").last ?? "")].compactMap { $0 }
                guard names.contains(where: { matches(name, $0) }), let exec = desktop.exec else { continue }
                let words = execWords(exec)
                guard let program = words.first, let path = resolve(program, environment: environment) else { continue }
                return Command(executable: path, arguments: Array(words.dropFirst()))
            }
        }
        let programs = Set([name.lowercased().replacingOccurrences(of: " ", with: "-"), name.replacingOccurrences(of: " ", with: ""), name])
        for program in programs.sorted() {
            let beside = "\(helperDirectory)/\(program)"
            if !helperDirectory.isEmpty, files.isExecutableFile(atPath: beside) { return Command(executable: beside, arguments: []) }
        }
        for program in programs.sorted() {
            if let path = resolve(program, environment: environment) { return Command(executable: path, arguments: []) }
        }
        return nil
    }

    /// Whether two app names are the same ignoring case, spaces, dashes and underscores.
    static func matches(_ a: String, _ b: String) -> Bool {
        let normalize = { (text: String) in text.lowercased().filter { !" -_".contains($0) } }
        return !a.isEmpty && normalize(a) == normalize(b)
    }

    /// Where desktop entries live, most personal first.
    static func applicationDirectories(_ environment: [String: String]) -> [String] {
        let home = environment["HOME"] ?? NSHomeDirectory()
        let dataHome = environment["XDG_DATA_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? "\(home)/.local/share"
        let dataDirs = (environment["XDG_DATA_DIRS"].flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/local/share:/usr/share").split(separator: ":").map(String.init)
        let flatpak = ["\(dataHome)/flatpak/exports/share", "/var/lib/flatpak/exports/share"]
        var seen: Set<String> = []
        return ([dataHome] + dataDirs + flatpak).map { "\($0)/applications" }.filter { seen.insert($0).inserted }
    }

    /// A program name as a path, searching PATH.
    static func resolve(_ program: String, environment: [String: String]) -> String? {
        if program.hasPrefix("/") { return FileManager.default.isExecutableFile(atPath: program) ? program : nil }
        let path = environment["PATH"] ?? "/usr/local/bin:/usr/bin:/bin"
        return path.split(separator: ":").map { "\($0)/\(program)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// A desktop entry's Exec line as words, without its field codes.
    static func execWords(_ exec: String) -> [String] {
        var words: [String] = []
        var current = ""
        var quoted = false
        var escaped = false
        var started = false
        for character in exec {
            if escaped {
                current.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                quoted.toggle()
                started = true
            } else if character == " ", !quoted {
                if started { words.append(current) }
                current = ""
                started = false
            } else {
                current.append(character)
                started = true
            }
        }
        if started { words.append(current) }
        let codes: Set<String> = ["%f", "%F", "%u", "%U", "%i", "%c", "%k", "%d", "%D", "%n", "%N", "%v", "%m"]
        return words.filter { !codes.contains($0) }.map { $0.replacingOccurrences(of: "%%", with: "%") }
    }

    /// The parts of a desktop entry's main group that launching needs.
    struct DesktopEntry {
        var name: String?
        var exec: String?
        var hidden = false
        /// Whether menus leave it out.
        var noDisplay = false
        /// The program that has to be there for it to be shown.
        var tryExec: String?
        /// The desktops it is shown on alone, and those it isn't shown on.
        var onlyShownIn: [String] = []
        var notShownIn: [String] = []
        /// What its windows are called.
        var windowClass: String?
        /// The snap it belongs to.
        var snap: String?

        /// Whether the menus of a desktop that goes by `desktops` show it.
        func isShown(on desktops: [String]) -> Bool {
            guard !hidden, !noDisplay else { return false }
            if !onlyShownIn.isEmpty { return onlyShownIn.contains(where: desktops.contains) }
            return !notShownIn.contains(where: desktops.contains)
        }

        init?(_ text: String) {
            var inMain = false
            for line in text.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("[") {
                    inMain = trimmed == "[Desktop Entry]"
                    continue
                }
                guard inMain, let equals = trimmed.firstIndex(of: "=") else { continue }
                let key = trimmed[..<equals].trimmingCharacters(in: .whitespaces)
                let value = trimmed[trimmed.index(after: equals)...].trimmingCharacters(in: .whitespaces)
                switch key {
                case "Name": name = value
                case "Exec": exec = value
                case "Type": if value != "Application" { hidden = true }
                case "Hidden": if value == "true" { hidden = true }
                case "NoDisplay": noDisplay = value == "true"
                case "TryExec": tryExec = value
                case "OnlyShowIn": onlyShownIn = value.split(separator: ";").map(String.init)
                case "NotShowIn": notShownIn = value.split(separator: ";").map(String.init)
                case "StartupWMClass": windowClass = value
                case "X-SnapInstanceName": snap = value
                default: break
                }
            }
            guard name != nil || exec != nil else { return nil }
        }
    }
}
