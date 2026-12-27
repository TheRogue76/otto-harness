#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization

/// Otto's own interface, which agents may read but never operate: its buttons allow, resume and set
/// up agents, so they are the user's.
public enum OwnUI {
    /// The Otto this helper belongs to: the dev build or the release build, which each guard only
    /// their own windows.
    static let current = Build(variant: .ofHelper(), helper: LinuxProcesses().program(of: getpid()) ?? CommandLine.arguments.first ?? "")

    /// The gate agents' real mouse and keyboard go through, to be closed before a window of Otto's
    /// takes the user's keys and opened once the focus is back where it was.
    public static let keyboard = InputGate()

    /// The app ID of the talk bar, whose window has the user's keys while the gate is closed.
    public static let barAppID = "\(current.appID).Bar"

    /// The window to give the focus back to when a window that takes none has it: the one that had it, or
    /// the bar when that is to have the user's keys by now. Nil when it had been the bar's and isn't.
    static func keeper(of focused: CompositorWindow?, in windows: [CompositorWindow], isClosed: Bool = keyboard.isClosed) -> CompositorWindow? {
        guard isClosed else { return focused?.appID == barAppID ? nil : focused }
        return windows.first { $0.appID == barAppID } ?? focused
    }

    /// Throws when the app is this helper's Otto.
    public static func refuse(_ app: AppRef) throws {
        guard current.owns(app) else { return }
        throw refusal(of: app.name)
    }

    /// Throws when the place is in a window of this helper's Otto.
    static func refuse(_ place: LinuxDesktop.Place) throws {
        guard current.owns(appID: place.placed?.appID.flatMap { $0.isEmpty ? nil : $0 } ?? place.ref.bundleIdentifier, pid: place.ref.pid) else { return }
        throw refusal(of: place.ref.name)
    }

    /// Throws when a command starts Otto, whichever build, itself or through a program that is given its
    /// name, since that opens its window.
    static func refuse(starting command: LinuxApps.Command, arguments: [String] = []) throws {
        guard ([command.executable] + command.arguments + arguments).contains(where: isOtto) else { return }
        throw AgentClassifier.windowRefusal
    }

    /// The programs that show a desktop's app menu, dock and search, which start what is chosen there.
    static let shells: Set<String> = ["gnome-shell", "plasmashell", "krunner"]

    /// How long after a step in the desktop's own interface a window counts as opened by it.
    static let shellStepLasts: Duration = .seconds(5)

    private static let shellStep = Mutex<ContinuousClock.Instant?>(nil)

    /// Notes that an agent is about to act in an app, which matters for the desktop's own interface.
    static func noteStep(in program: String?, owner: String, at now: ContinuousClock.Instant = .now) {
        guard owner != CallerIdentity.personKey, let program, shells.contains((program as NSString).lastPathComponent) else { return }
        shellStep.withLock { $0 = now }
    }

    /// Throws while the app's window may be asked for by what an agent chose in the desktop's app menu.
    public static func refuseWindowAfterShellStep(at now: ContinuousClock.Instant = .now) throws {
        guard let last = shellStep.withLock({ $0 }), now - last < shellStepLasts else { return }
        throw AgentClassifier.windowRefusal
    }

    /// Whether a word of a command is one of Otto's programs or its desktop entry.
    private static func isOtto(_ word: String) -> Bool {
        let names = [word, LaunchTarget.resolved(word)].map { ($0 as NSString).lastPathComponent }
        let entries = HarnessVariant.allCases.map(\.linuxAppID)
        return names.contains { name in
            [HarnessProduct.helperName, HarnessProduct.towerName].contains(name) || entries.contains(name) || entries.contains { name == "\($0).desktop" }
        }
    }

    private static func refusal(of name: String) -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: "\(name) is \(HarnessProduct.displayName) itself; its controls are for the user, so agents can't press or click them."
        )
    }

    /// One build of Otto, and how its windows and processes are told from all others.
    struct Build: Sendable {
        let variant: HarnessVariant
        /// The app ID of the build; its parts, such as the panel, add to it after a dot.
        let appID: String
        /// The paths of its helper and of the panel app beside that.
        let programs: Set<String>
        /// The app IDs of the other builds.
        private let others: [String]

        init(variant: HarnessVariant, helper: String) {
            self.variant = variant
            appID = variant.linuxAppID
            others = HarnessVariant.allCases.filter { $0 != variant }.map(\.linuxAppID)
            let folder = (helper as NSString).deletingLastPathComponent
            programs = Set([helper, "\(folder)/\(HarnessProduct.towerName)"].map(LaunchTarget.resolved))
        }

        /// Whether an app is this build: by its app ID when that is one of Otto's, and otherwise by its
        /// program, and the variant it was started as, since a checkout's builds share their programs.
        func owns(appID: String?, pid: Int32?, processes: LinuxProcesses = LinuxProcesses()) -> Bool {
            if let appID {
                if Self.isPart(appID, of: self.appID) { return true }
                if others.contains(where: { Self.isPart(appID, of: $0) }) { return false }
            }
            guard let pid, let program = processes.program(of: pid), programs.contains(LaunchTarget.resolved(program)) else { return false }
            let environment = processes.environment(of: pid)
            return environment.isEmpty || HarnessVariant.ofHelper(environment: environment) == variant
        }

        func owns(_ app: AppRef) -> Bool { owns(appID: app.bundleIdentifier, pid: app.pid) }

        func owns(_ window: CompositorWindow) -> Bool { owns(appID: window.appID, pid: window.pid) }

        private static func isPart(_ id: String, of build: String) -> Bool {
            id == build || id.hasPrefix("\(build).")
        }

        /// This build's window that a click at `point` would land in, if one would: the topmost one
        /// there, leaving out those that window markers and rings are drawn in, which clicks go through. Where
        /// the compositor doesn't tell which window is on top, only the driving panel and the card with
        /// a question count, which are kept above the others.
        func cover(at point: CGPoint, in windows: [CompositorWindow]) -> CompositorWindow? {
            let there = windows.filter { window in
                window.isShown && (window.outer ?? window.frame).contains(point)
                    && !(TowerMarkMethod.seeThroughTitles.contains(window.title) && owns(window))
            }
            guard there.allSatisfy({ $0.stack != nil }) else {
                return there.first { [TowerMarkMethod.drivingTitle, TowerAnswerMethod.title].contains($0.title) && owns($0) }
            }
            return there.max { ($0.stack ?? 0) < ($1.stack ?? 0) }.flatMap { owns($0) ? $0 : nil }
        }

        /// This build's window that has the keyboard, if one does.
        func holder(ofKeyboardIn windows: [CompositorWindow]) -> CompositorWindow? {
            windows.first { $0.focused && owns($0) }
        }
    }
}
