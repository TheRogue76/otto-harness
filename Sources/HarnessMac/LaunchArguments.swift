import Foundation
import HarnessCore
import HarnessProtocol

/// The launch arguments a `launch` passes: the caller's, the appearance, language and locale
/// presets, the argument that turns App Nap off for a native app, the flag that keeps Chromium
/// apps working when other windows cover them, and the one that builds Chromium browsers' and
/// CEF apps' page trees.
enum LaunchArguments {
    /// The Chromium switch that stops a covered window from being throttled.
    static let keepAwake = "--disable-backgrounding-occluded-windows"

    /// The Chromium switch that builds pages' accessibility trees from the start.
    static let pageTree = "--force-renderer-accessibility"

    /// The arguments that set the appearance, language and locale for this app only.
    static func presets(_ params: LaunchMethod.Params) throws -> [String] {
        var arguments: [String] = []
        if let appearance = params.appearance {
            switch appearance.lowercased() {
            case "dark": arguments += ["-AppleInterfaceStyle", "Dark", "-NSRequiresAquaSystemAppearance", "NO"]
            case "light": arguments += ["-NSRequiresAquaSystemAppearance", "YES"]
            default: throw RPCError(code: RPCErrorCode.invalidParams, message: "appearance is light or dark, not \(appearance).")
            }
        }
        if let language = try code(params.language, named: "language") {
            arguments += ["-AppleLanguages", "(\(language))"]
        }
        if let locale = try code(params.locale, named: "locale") {
            arguments += ["-AppleLocale", locale]
        }
        return arguments
    }

    /// Whether the running app `pid` was started with `argument`.
    static func wasStarted(_ pid: pid_t, with argument: String) -> Bool {
        ProcessInspector.arguments(of: pid)?.contains(argument) ?? false
    }

    /// Every argument for a fresh launch of an app built on `engine` (nil for other apps): the App
    /// Nap argument when `nap` is true, then the presets, then the caller's arguments, then the
    /// Chromium switches. Otto's own name-and-value pairs come before the caller's, since an
    /// argument of the caller's that starts with a dash would take the next one as its value.
    static func all(_ params: LaunchMethod.Params, engine: HiddenTrees.Engine?, nap: Bool = false) throws -> [String] {
        var arguments = (nap ? NapArgument.arguments : []) + (try presets(params)) + params.arguments
        if engine != nil, params.allowIdleWhenCovered != true, !arguments.contains(keepAwake) {
            arguments.append(keepAwake)
        }
        if engine == .chromium || engine == .cef, !arguments.contains(pageTree) {
            arguments.append(pageTree)
        }
        return arguments
    }

    /// Whether a fresh launch of the bundle `facts` describes, built on `engine`, gets the App Nap
    /// argument, `remembered` being the bundle IDs of apps that quit with it.
    static func napApplies(
        _ params: LaunchMethod.Params, engine: HiddenTrees.Engine?, facts: NapArgument.BundleFacts, remembered: Set<String>
    ) -> Bool {
        NapArgument.applies(
            to: facts, hasEngine: engine != nil, allowIdleWhenCovered: params.allowIdleWhenCovered == true,
            arguments: params.arguments, remembered: remembered
        )
    }

    /// What the bundle at `url` holds that decides whether it gets the App Nap argument, its main
    /// executable read with the debug library beside it when it's an Xcode Debug build.
    static func facts(of url: URL) -> NapArgument.BundleFacts {
        let bundle = Bundle(url: url)
        let executable = bundle?.executableURL
        let debugLibrary = executable.map { $0.deletingLastPathComponent().appendingPathComponent($0.lastPathComponent + ".debug.dylib") }
        let contents = url.appendingPathComponent("Contents")
        return NapArgument.BundleFacts(
            identifier: bundle?.bundleIdentifier,
            executableStart: executable.flatMap(start(of:)),
            contents: names(in: contents),
            plugIns: names(in: contents.appendingPathComponent("PlugIns")),
            frameworks: names(in: contents.appendingPathComponent("Frameworks")),
            debugLibraryStart: debugLibrary.flatMap { FileManager.default.fileExists(atPath: $0.path) ? start(of: $0) : nil }
        )
    }

    /// The first bytes of a file, as many as are read to see what an executable loads; nil when
    /// it can't be read.
    static func start(of file: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: NapArgument.bytesToRead)
    }

    /// The names directly inside a folder, none when it's missing.
    static func names(in folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    /// A language or locale code, checked to be letters, digits, `-` and `_` only.
    static func code(_ value: String?, named name: String) throws -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        guard value.range(of: "^[A-Za-z]{2,3}([-_][A-Za-z0-9]{2,8})*$", options: .regularExpression) != nil else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "\(name) is a code such as fr, pt-BR or fr_FR, not \(value).")
        }
        return value
    }
}

/// The bundle IDs of apps that quit when started with the App Nap argument, kept while the helper
/// runs so that they are started without it.
final class NapQuitters: @unchecked Sendable {
    /// The helper's one list.
    static let shared = NapQuitters()

    private let lock = NSLock()
    private var identifiers: Set<String> = []

    /// The bundle IDs remembered so far.
    var all: Set<String> { lock.withLock { identifiers } }

    /// Remembers `identifier` as an app that quit with the argument.
    func remember(_ identifier: String) {
        _ = lock.withLock { identifiers.insert(identifier) }
    }
}
