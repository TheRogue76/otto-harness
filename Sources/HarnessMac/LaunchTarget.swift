import AppKit
import Foundation
import HarnessCore
import HarnessProtocol

/// What a launch is for: the running app its name, bundle ID, path or process ID means, or the
/// bundle to start.
struct LaunchTarget {
    /// The running app; nil when it has to be started.
    var running: AppRef?
    /// Where its bundle is, when that is known from a copy that runs or has just ended.
    var bundle: URL?

    /// Finds what `query` means, waiting for a copy that is closing to be gone and then looking
    /// again, since another may run. A process ID means that copy alone: when it has ended while
    /// another runs, that is an error rather than a launch in the other.
    @MainActor
    static func find(_ query: String, context: ActionContext) async throws -> LaunchTarget {
        var bundle: URL?
        let pid = pid_t(query)
        for _ in 0..<5 {
            guard let running = try? AppResolver.resolve(query) else { break }
            let its = NSRunningApplication(processIdentifier: running.pid)?.bundleURL
            guard try await Departures.shared.hasLeft(running.pid, context: context) else {
                return LaunchTarget(running: running, bundle: its)
            }
            bundle = its ?? bundle
            if pid != nil { break }
        }
        guard let pid else { return LaunchTarget(running: nil, bundle: bundle) }
        let known = AppHistory.shared.app(pid: pid)
        guard let identifier = known?.bundleIdentifier ?? bundle.flatMap({ Bundle(url: $0)?.bundleIdentifier }) else {
            return LaunchTarget(running: nil, bundle: bundle)
        }
        let others = copies(of: identifier).filter { $0 != pid }
        if let other = others.first {
            let name = known?.name ?? identifier
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(name) (pid \(pid)) has quit, and another copy of it runs as pid \(other), so nothing was started. Name the app to use that one, or start a copy of its own with --new-instance."
            )
        }
        return LaunchTarget(running: nil, bundle: bundle ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier))
    }

    /// The process IDs of the copies of an app that run.
    @MainActor
    static func copies(of identifier: String) -> [pid_t] {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier).map(\.processIdentifier).filter { !Departures.isGone($0) }
    }

    /// Whether `query` is the path of the app at `bundle`.
    static func isPath(_ query: String, of bundle: URL?) -> Bool {
        let path = (query as NSString).expandingTildeInPath
        guard path.hasPrefix("/"), let bundle else { return false }
        let asked = URL(fileURLWithPath: path)
        return asked.standardizedFileURL.path == bundle.standardizedFileURL.path
            || asked.resolvingSymlinksInPath().path == bundle.resolvingSymlinksInPath().path
    }
}
