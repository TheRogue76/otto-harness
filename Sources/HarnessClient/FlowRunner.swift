import Foundation
import HarnessProtocol

/// How one flow run went.
public struct FlowResult: Codable, Sendable {
    public struct Step: Codable, Sendable, Equatable {
        public enum Status: String, Codable, Sendable {
            case passed, failed, skipped
        }

        public var phase: String
        public var index: Int
        public var summary: String
        public var status: Status
        public var message: String?
        public var milliseconds: Int
        /// For an action that was delivered, whether its effect was seen: `confirmed`, `noChange`
        /// or `unverifiable`; absent for steps that don't act.
        public var effect: String?

        public init(
            phase: String, index: Int, summary: String, status: Status, message: String? = nil, milliseconds: Int, effect: String? = nil
        ) {
            self.phase = phase
            self.index = index
            self.summary = summary
            self.status = status
            self.message = message
            self.milliseconds = milliseconds
            self.effect = effect
        }

        /// Whether the step passed without its effect being seen.
        public var isUnseen: Bool { status == .passed && effect.map { $0 != "confirmed" } ?? false }
    }

    public var name: String
    public var path: String?
    public var passed: Bool
    public var milliseconds: Int
    public var steps: [Step]
    /// The first failure, e.g. `steps 5 (expect id=count-value value “2”): found “1”`.
    public var failure: String?
    /// Where screenshots and failure details were saved.
    public var artifacts: String?
    /// Why the flow didn't run, when it's for another platform.
    public var skipped: String?

    public init(
        name: String, path: String?, passed: Bool, milliseconds: Int, steps: [Step], failure: String? = nil, artifacts: String? = nil
    ) {
        self.name = name
        self.path = path
        self.passed = passed
        self.milliseconds = milliseconds
        self.steps = steps
        self.failure = failure
        self.artifacts = artifacts
    }
}

/// Runs flows against the helper.
public final class FlowRunner {
    /// When to keep a movie of the flow's app.
    public enum Recording: String, Sendable, CaseIterable {
        case off, failures, always
    }

    let caller: HarnessCalling
    let artifactsRoot: String
    let recording: Recording
    let progress: (String) -> Void
    var artifactsDirectory: String?
    /// Apps this run launched (they weren't running before), lowercased as the flow named them.
    var launched: Set<String> = []
    /// Names given with `launch … as:`, mapped to the launched copy's pid.
    var aliases: [String: String] = [:]
    /// The session the flow's lines run in, one at a time.
    private var session: LineSession?
    /// What the session wrote for the line being run.
    private var pieces: [AnswerPiece] = []
    /// What the picture of the line being run is called.
    private var pictureName = "see"

    /// `artifactsRoot` is where each run's folder goes; private flows always use the user's Library.
    public init(
        caller: HarnessCalling, artifactsRoot: String, recording: Recording = .off, progress: @escaping (String) -> Void = { _ in }
    ) {
        self.caller = caller
        self.artifactsRoot = artifactsRoot
        self.recording = recording
        self.progress = progress
        (caller as? HarnessConnection)?.patience = MCPTools.patience
    }

    public static var privateArtifactsRoot: String {
        "\(HarnessPaths.logsDirectory())/flow-results"
    }

    /// Runs setup, then the steps (unless setup failed), then teardown, which always runs.
    public func run(_ flow: Flow) -> FlowResult {
        if let reason = Self.platformSkip(flow) ?? runningSkip(flow) {
            var result = FlowResult(name: flow.name, path: flow.path, passed: true, milliseconds: 0, steps: [])
            result.skipped = reason
            return result
        }
        let started = Date()
        artifactsDirectory = nil
        launched = []
        aliases = [:]
        session = lineSession(for: flow)
        var result = FlowResult(name: flow.name, path: flow.path, passed: true, milliseconds: 0, steps: [])
        if !flow.restrictions.isEmpty {
            do {
                _ = try caller.call(RestrictMethod.self, flow.restrictions, timeout: 10)
            } catch {
                result.passed = false
                result.failure = "couldn't apply the flow's policy: \(Self.message(error))"
                result.milliseconds = Int(Date().timeIntervalSince(started) * 1000)
                return result
            }
        }
        var failed = false
        var movie: String?
        for (phase, steps) in [("setup", flow.setup), ("steps", flow.steps)] {
            if phase == "steps", !failed { movie = startRecording(flow) }
            for (index, step) in steps.enumerated() {
                guard !failed else {
                    let skipped = FlowResult.Step(phase: phase, index: index + 1, summary: step.summary, status: .skipped, milliseconds: 0)
                    result.steps.append(skipped)
                    progress(Self.line(skipped))
                    continue
                }
                let outcome = perform(step, flow: flow, phase: phase, index: index + 1)
                result.steps.append(outcome)
                if outcome.status == .failed {
                    failed = true
                    result.failure = "\(phase) \(index + 1) (\(step.summary)): \(outcome.message ?? "failed")"
                    saveFailure(step, flow: flow)
                }
            }
        }
        if let movie { finishRecording(movie, flow: flow, keep: failed || recording == .always) }
        for (index, step) in flow.teardown.enumerated() {
            let outcome = perform(step, flow: flow, phase: "teardown", index: index + 1)
            result.steps.append(outcome)
            if outcome.status == .failed, result.failure == nil {
                result.failure = "teardown \(index + 1) (\(step.summary)): \(outcome.message ?? "failed")"
            }
        }
        result.passed = result.failure == nil
        result.milliseconds = Int(Date().timeIntervalSince(started) * 1000)
        result.artifacts = artifactsDirectory
        if let directory = artifactsDirectory {
            let log = result.steps.map(Self.line).joined(separator: "\n") + "\n"
            try? log.write(toFile: "\(directory)/steps.txt", atomically: true, encoding: .utf8)
        }
        return result
    }

    func perform(_ step: FlowStep, flow: Flow, phase: String, index: Int) -> FlowResult.Step {
        let started = Date()
        var outcome = FlowResult.Step(phase: phase, index: index, summary: step.summary, status: .passed, milliseconds: 0)
        do {
            if let reason = try skipReason(step, flow: flow) {
                outcome.status = .skipped
                outcome.message = reason
            } else if step.mustBeRefused {
                try expectRefusal(step, flow: flow, phase: phase, index: index)
            } else {
                outcome.effect = try execute(step, flow: flow, phase: phase, index: index).map(Self.effect)
            }
        } catch {
            outcome.status = .failed
            outcome.message = Self.message(error)
            if let error = error as? RPCError, MCPTools.isNotRunning(error) { outcome.message? += Self.launchAdvice }
        }
        outcome.milliseconds = Int(Date().timeIntervalSince(started) * 1000)
        progress(Self.line(outcome))
        return outcome
    }

    /// The pid for a name given with `launch … as:`, or the app as written.
    func resolve(_ app: String) -> String {
        aliases[app.lowercased()] ?? app
    }

    /// The platform flows run on here: `macos` or `linux`.
    public static var platform: String {
        #if os(Linux)
        "linux"
        #else
        "macos"
        #endif
    }

    /// Why a flow won't run on this platform or this macOS version (`macOS`, the running one's
    /// major version by default), or nil when it will.
    public static func platformSkip(_ flow: Flow, macOS: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion) -> String? {
        if let platforms = flow.platforms, !platforms.contains(platform) {
            return "runs only on \(platforms.sorted().joined(separator: " and "))"
        }
        if platform == "macos", let minimum = flow.minimumMacOS, macOS < minimum {
            return "runs only on macOS \(minimum) or later"
        }
        return nil
    }

    /// Why a flow won't run because an app it names in `skip_if_running` is already running, or nil.
    func runningSkip(_ flow: Flow) -> String? {
        guard !flow.skipIfRunning.isEmpty,
              let apps = try? caller.call(AppsMethod.self, .init(includeBackground: true), timeout: 10).apps else { return nil }
        let running = Set(apps.map { $0.name.lowercased() } + apps.compactMap { $0.bundleIdentifier?.lowercased() })
        guard let app = flow.skipIfRunning.first(where: { running.contains($0.lowercased()) }) else { return nil }
        return "\(app) is already running; this flow starts its own copy with launch arguments, so quit it first"
    }

    /// Why a step won't run: it's for another platform, its `only_if` element is missing, or it
    /// quits only an app this flow launched and this one was running before.
    func skipReason(_ step: FlowStep, flow: Flow) throws -> String? {
        if let platforms = step.platforms, !platforms.contains(Self.platform) {
            return "runs only on \(platforms.sorted().joined(separator: " and "))"
        }
        let app = step.app ?? flow.app ?? ""
        if step.onlyIfLaunched, !launched.contains(app.lowercased()) { return "\(app) was already running before this flow" }
        guard let condition = step.onlyIf else { return nil }
        let selector = condition.selector
        let found = try? caller.call(
            FindMethod.self,
            .init(
                target: try target(of: step, flow: flow), text: selector.text, role: selector.role, identifier: selector.identifier, exact: selector.exact, limit: 1, ocr: selector.ocr
            ),
            timeout: 30
        )
        return (found?.matches.isEmpty ?? true) ? "\(condition.written) isn't there" : nil
    }

    /// Runs a step that the policy must refuse; anything else fails the flow.
    func expectRefusal(_ step: FlowStep, flow: Flow, phase: String, index: Int) throws {
        do {
            _ = try execute(step, flow: flow, phase: phase, index: index)
        } catch let error as RPCError where error.code == RPCErrorCode.blockedByPolicy {
            return
        }
        throw FlowError("the policy didn't refuse it")
    }

    /// The folder a flow is in, where its shell commands run and its paths start.
    private static func folder(of flow: Flow) -> String {
        flow.path.map { URL(fileURLWithPath: $0).standardizedFileURL.deletingLastPathComponent().path } ?? FileManager.default.currentDirectoryPath
    }

    /// The session for the lines of `flow`: a point is one of the window's own, since a flow has
    /// seen no picture, a picture is saved among the artifacts, and a build is waited for.
    private func lineSession(for flow: Flow) -> LineSession {
        var options = LineSession.Options()
        options.pictureSize = 1_600
        options.savePicture = { [unowned self] picture in
            let name = "\(Self.fileName(pictureName)).png"
            try save(Data(base64Encoded: picture.pngBase64) ?? Data(), as: name, flow: flow)
            return "\(try artifacts(for: flow))/\(name)"
        }
        options.pointsAreWindows = true
        options.waitsForBuilds = true
        options.listPatience = 180
        options.listLimit = .max
        options.directory = Self.folder(of: flow)
        options.namedApp = { [unowned self] in aliases[$0.lowercased()] }
        return LineSession(connection: caller, target: Target(app: resolve(flow.app ?? "")), options: options) { [unowned self] in pieces.append($0) }
    }

    /// The app and window a step is for.
    private func target(of step: FlowStep, flow: Flow) throws -> Target {
        let app = resolve(step.app ?? flow.app ?? "")
        guard let window = step.window else { return Target(app: app) }
        if let id = UInt32(window) { return Target(app: app, window: id) }
        let windows = try caller.call(WindowsMethod.self, .init(app: app), timeout: 30).windows
        return Target(app: app, window: try WindowTitles.id(of: window, in: windows, app: app))
    }

    /// Runs a step, throwing why it failed; for one that acts, what its action reported.
    func execute(_ step: FlowStep, flow: Flow, phase: String, index: Int) throws -> ActionResult? {
        switch step.action {
        case .shell(let command):
            try shell(command, flow: flow)
            return nil
        case .line(_, .launch(let line)):
            try launch(line, step, flow: flow)
            return nil
        case .line(let written, let command):
            guard let session else { return nil }
            session.target = command.needsApp ? try target(of: step, flow: flow) : Target(app: resolve(step.app ?? flow.app ?? ""))
            pieces = []
            pictureName = step.name ?? "see-\(phase)-\(index)"
            let performed = session.perform([written])
            if let failure = pieces.first(where: { $0.status == .failed }) {
                self.session = performed.lost == nil ? session : lineSession(for: flow)
                throw failure.error ?? RPCError(code: RPCErrorCode.failed, message: failure.text)
            }
            let result = pieces.last { $0.status == .ran }?.result
            if let built = result as? AppBuilder.Report { try note(built, as: step.name) }
            return result as? ActionResult
        }
    }

    /// Launches a step's app, or opens files with it, remembering whether this started it and what
    /// the copy is called.
    private func launch(_ line: LaunchLine, _ step: FlowStep, flow: Flow) throws {
        let app = step.app ?? flow.app ?? ""
        do {
            let came = try line.run(app: app, running: resolve(app), window: step.window, directory: Self.folder(of: flow), on: caller)
            if came.hasStarted { launched.insert(app.lowercased()) }
            guard let name = step.name?.lowercased(), let process = came.app else { return }
            aliases[name] = String(process.pid)
            if came.hasStarted { launched.insert(name) }
        } catch let problem as LineProblem {
            throw FlowError(problem.message)
        }
    }

    /// Remembers the Mac app a build launched, and what the copy is called.
    private func note(_ built: AppBuilder.Report, as name: String?) throws {
        guard let app = built.macLaunch?.app else {
            guard name == nil else { throw FlowError("`as` names a Mac app, and this build was for the iOS Simulator; its app is reached with app: sim:<device>") }
            return
        }
        launched.formUnion([app.name, app.bundleIdentifier].compactMap { $0?.lowercased() })
        guard let name = name?.lowercased() else { return }
        aliases[name] = String(app.pid)
        launched.insert(name)
    }

    func shell(_ command: String, flow: Flow) throws {
        do {
            try CommandRunner.run("/bin/bash", ["-c", "cd \"$0\" || exit; \(command)", Self.folder(of: flow)], timeout: 600)
        } catch let failure as CommandRunner.Failure {
            throw FlowError("failed: \(failure.description.suffix(400))")
        }
    }

    /// What a step that finds its app not running says after the helper's message.
    static let launchAdvice = " A flow doesn't start its app by itself: put launch under setup."

    /// Starts recording the flow's app into a temporary movie, or returns nil when that isn't wanted or possible.
    func startRecording(_ flow: Flow) -> String? {
        guard recording != .off, let app = flow.app else { return nil }
        let path = TemporaryScreenshots.directory.appendingPathComponent("flow-\(UUID().uuidString).mov").path
        do {
            try TemporaryScreenshots.prepare()
            _ = try caller.call(RecordStartMethod.self, .init(target: Target(app: resolve(app)), path: path, maxSeconds: 900), timeout: 30)
            return path
        } catch {
            progress("! not recording: \(Self.message(error))")
            return nil
        }
    }

    /// Stops the recording and moves the movie into the artifacts folder, or deletes it.
    func finishRecording(_ path: String, flow: Flow, keep: Bool) {
        _ = try? caller.call(RecordStopMethod.self, .init(), timeout: 30)
        defer { try? FileManager.default.removeItem(atPath: path) }
        guard keep, let directory = try? artifacts(for: flow) else { return }
        try? FileManager.default.moveItem(atPath: path, toPath: "\(directory)/recording.mov")
    }

    /// Saves a screenshot and the window's UI tree after the first failure, when the step names an app.
    func saveFailure(_ step: FlowStep, flow: Flow) {
        guard step.app ?? flow.app != nil else { return }
        let target = (try? self.target(of: step, flow: flow)) ?? Target(app: resolve(step.app ?? flow.app ?? ""))
        if let shot = try? caller.call(ScreenshotMethod.self, .init(target: target), timeout: 30),
           let data = Data(base64Encoded: shot.pngBase64) {
            try? save(data, as: "failure.png", flow: flow)
        }
        if let snapshot = try? caller.call(SnapshotMethod.self, .init(target: target, maxNodes: 600), timeout: 30) {
            try? save(Data(Render.snapshot(snapshot).utf8), as: "failure-tree.txt", flow: flow)
        }
    }

    func save(_ data: Data, as name: String, flow: Flow) throws {
        let directory = try artifacts(for: flow)
        try data.write(to: URL(fileURLWithPath: "\(directory)/\(name)"))
    }

    func artifacts(for flow: Flow) throws -> String {
        if let artifactsDirectory { return artifactsDirectory }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let root = flow.isPrivate ? Self.privateArtifactsRoot : artifactsRoot
        let directory = "\(root)/\(Self.fileName(flow.name))-\(formatter.string(from: Date()))"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        artifactsDirectory = directory
        return directory
    }

    static func fileName(_ text: String) -> String {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        return words.isEmpty ? "flow" : words.joined(separator: "-")
    }

    static func message(_ error: Error) -> String {
        switch error {
        case let error as RPCError: error.message
        case let error as FlowError: error.description
        case let error as HarnessClientError: error.description
        default: String(describing: error)
        }
    }

    /// The effect a step shows for its result: the result's own, or for a helper that judges none,
    /// `confirmed` when the result reports a change and `unverifiable` when it doesn't.
    package static func effect(of result: ActionResult) -> String {
        if let effect = result.effect { return effect }
        let changed = !result.changes.isEmpty || !(result.destination?.changes.isEmpty ?? true) || Render.showsOtherChange(result)
        return changed ? "confirmed" : "unverifiable"
    }

    /// `✓ steps 3  press id=One  (412 ms)`, with `→` and what is known for a step that was
    /// delivered without its effect being seen.
    public static func line(_ step: FlowResult.Step) -> String {
        let mark = switch step.status {
        case .passed: step.isUnseen ? "→" : "✓"
        case .failed: "✗"
        case .skipped: "-"
        }
        let time = step.status == .skipped && step.milliseconds == 0 ? "" : "  (\(step.milliseconds) ms)"
        let detail = step.message.map { "\n      \($0)" } ?? ""
        let unseen = !step.isUnseen ? "" : step.effect == "noChange" ? "  sent, but no change seen" : "  sent, no effect seen yet"
        return "\(mark) \(step.phase) \(step.index)  \(step.summary)\(time)\(unseen)\(detail)"
    }
}

/// JUnit XML for CI systems: one test case per flow.
public enum JUnitReport {
    public static func xml(_ results: [FlowResult]) -> String {
        let failures = results.filter { !$0.passed }.count
        let skipped = results.filter { $0.skipped != nil }.count
        let total = Double(results.reduce(0) { $0 + $1.milliseconds }) / 1000
        var lines = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<testsuites name="\#(HarnessProduct.commandName) flows" tests="\#(results.count)" failures="\#(failures)" skipped="\#(skipped)" time="\#(total)">"#,
            #"  <testsuite name="flows" tests="\#(results.count)" failures="\#(failures)" skipped="\#(skipped)" time="\#(total)">"#,
        ]
        for result in results {
            let time = Double(result.milliseconds) / 1000
            lines.append(#"    <testcase name="\#(escape(result.name))" classname="\#(escape(result.path ?? "flows"))" time="\#(time)">"#)
            let log = escape(result.steps.map(FlowRunner.line).joined(separator: "\n"))
            if let failure = result.failure {
                lines.append(#"      <failure message="\#(escape(failure))">\#(log)</failure>"#)
            } else if let skipped = result.skipped {
                lines.append(#"      <skipped message="\#(escape(skipped))"/>"#)
            }
            lines.append("      <system-out>\(log)</system-out>")
            lines.append("    </testcase>")
        }
        lines += ["  </testsuite>", "</testsuites>"]
        return lines.joined(separator: "\n") + "\n"
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
