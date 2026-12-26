import AppKit
import HarnessClient
import Synchronization

/// The apps on this Mac, read from the folders they are kept in and kept for the talk bar.
final class InstalledApps: Sendable {
    static let shared = InstalledApps()

    private let found = Mutex<[KnownApp]>([])
    private let reading = Mutex<Task<Void, Never>?>(nil)

    /// The apps, once they have been read for the first time.
    func known() async -> [KnownApp] {
        if all.isEmpty { await reading.withLock { $0 }?.value }
        return all
    }

    /// The apps as of the last refresh.
    var all: [KnownApp] { found.withLock { $0 } }

    /// Reads them again, in the background.
    @MainActor func refresh() {
        let running = NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy != .prohibited && app.bundleURL?.deletingLastPathComponent().path.contains(".app/") != true
        }.compactMap { app in
            app.bundleIdentifier.map { KnownApp(name: app.localizedName ?? $0, id: $0, isRunning: true) }
        }
        let read = Task.detached(priority: .userInitiated) {
            let installed = Self.read()
            let ids = Set(running.map(\.id))
            let known = installed.map { KnownApp(name: $0.name, id: $0.id, isRunning: ids.contains($0.id)) }
            let others = running.filter { app in app.id.hasPrefix("com.apple.") ? app.id == "com.apple.finder" : !installed.contains { $0.id == app.id } }
            self.found.withLock { $0 = known + others }
        }
        reading.withLock { $0 = read }
    }

    private static func read() -> [KnownApp] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var apps: [String: KnownApp] = [:]
        for folder in ["/Applications", "\(home)/Applications", "/System/Applications"] { collect(folder, depth: 1, into: &apps) }
        return apps.values.sorted { $0.name < $1.name }
    }

    /// Adds the apps in a folder and in the folders right inside it, leaving out those that have no
    /// face to open.
    private static func collect(_ folder: String, depth: Int, into apps: inout [String: KnownApp]) {
        for entry in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where !entry.hasPrefix(".") {
            let path = "\(folder)/\(entry)"
            guard entry.hasSuffix(".app") else {
                if depth > 0, !entry.contains(".") || entry.hasSuffix(".localized") { collect(path, depth: depth - 1, into: &apps) }
                continue
            }
            guard let bundle = Bundle(path: path), let id = bundle.bundleIdentifier, apps[id] == nil, !isFaceless(bundle) else { continue }
            let shown = FileManager.default.displayName(atPath: path)
            apps[id] = KnownApp(name: shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown, id: id)
        }
    }

    private static func isFaceless(_ bundle: Bundle) -> Bool {
        let value = bundle.object(forInfoDictionaryKey: "LSBackgroundOnly")
        return (value as? Bool) == true || (value as? String) == "1"
    }
}
