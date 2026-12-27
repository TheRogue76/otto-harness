import Foundation
import Glibc
import HarnessCore
import HarnessLinux
import HarnessProtocol

/// The app's window with its pages, in a process of its own that the helper starts and that ends when the
/// user closes the window.
@MainActor
final class AppWindow {
    private unowned let helper: LinuxHelper
    /// The process that shows the window, while there is one.
    private(set) var pid: Int32?
    /// The page the open window is yet to show.
    private var wanted: TowerPage?
    private var today: (steps: Int, counted: Date)?
    private var isCounting = false

    /// How long a count of today's steps is taken to be right.
    private static let countLasts: TimeInterval = 5

    init(helper: LinuxHelper) {
        self.helper = helper
    }

    /// Opens the window at `page`, or brings the open one forward, at the page it is on when `page` is nil.
    func open(_ page: TowerPage? = nil) {
        let tower = helper.tower
        guard tower.isInstalled else { return }
        if pid == nil {
            _ = try? TrayIcon.writeIcons()
            let environment = tower.environment.merging([HarnessProduct.environmentVariable("TOWER_WINDOW"): (page ?? .home).rawValue]) { $1 }
            pid = try? Tools.launch(tower.executable, environment: environment, onEnd: { [weak self] in Task { @MainActor in self?.pid = nil } })
        } else {
            wanted = page
        }
        Task { await Tools.bringForward(appID: tower.appID) }
    }

    /// What the window shows now.
    func state(_ tower: TowerState) -> TowerWindowState {
        count()
        defer { wanted = nil }
        let apps = switch helper.policy.current() {
        case .success(let policy): TowerWindowState.Apps(blocked: policy.blocked, readOnly: policy.readOnly)
        case .failure(let error): TowerWindowState.Apps(problem: error.message)
        }
        let settings = helper.settings
        return TowerWindowState(
            tower: tower, stepsToday: today?.steps,
            steps: helper.activity.recent.map { .init(time: $0.date, agent: $0.agentName, summary: $0.shortSummary, failed: $0.failed) },
            apps: apps, onScreen: .init(outline: settings.windowOutline, outlinesReads: settings.outlineReads, drivingPanel: settings.drivingPanel),
            page: wanted
        )
    }

    /// Counts today's steps again when the last count is old, away from the main actor.
    private func count() {
        guard !isCounting, today.map({ Date().timeIntervalSince($0.counted) > Self.countLasts }) ?? true else { return }
        isCounting = true
        let directory = helper.journal.directory
        Task {
            let steps = await Task.detached { Journal.steps(in: directory) }.value
            (today, isCounting) = ((steps, Date()), false)
        }
    }

    /// Changes what shows on screen while agents work.
    func change(_ onScreen: TowerWindowState.OnScreen) {
        let settings = helper.settings
        (settings.windowOutline, settings.outlineReads, settings.drivingPanel) = (onScreen.outline, onScreen.outlinesReads, onScreen.drivingPanel)
    }

    /// Opens the policy's file in the user's editor, made from a template when there is none.
    func editPolicy() {
        let url = URL(fileURLWithPath: helper.policy.path)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Policy.template.write(to: url, atomically: true, encoding: .utf8)
        }
        _ = try? Tools.launch("/usr/bin/xdg-open", arguments: [url.path])
    }
}
