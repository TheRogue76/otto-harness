import Foundation
import HarnessDBus
import Synchronization

/// Tells whether the web page a window shows has its place yet. Firefox gives a page none the first
/// time anything asks, and all that is in the page would count as out of sight.
enum PagePlaces {
    /// How long a page's place is waited for.
    static let patience = Duration.seconds(1)

    /// The app's items read again once the page showing in the window at `path` has its place; nil
    /// when it had one, there is no page, or none came.
    static func settled(
        _ items: [ATSPIItem], in path: String, of app: ATSPIApp, on connection: DBusConnection
    ) async -> [ATSPIItem]? {
        guard let page = page(in: path, among: items), await isMissing(page, of: app, on: connection), isFirst(page, of: app) else { return nil }
        let deadline = ContinuousClock.now + patience
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(15))
            guard await !isMissing(page, of: app, on: connection) else { continue }
            return try? await ATSPI.items(of: app.bus, on: connection)
        }
        return nil
    }

    /// The path of the web page that shows in the window at `path`.
    static func page(in path: String, among items: [ATSPIItem]) -> String? {
        let pages = items.filter { $0.states.contains(.showing) && ATSPIRoles.ax($0.role, states: $0.states)?.role == "AXWebArea" }
        guard !pages.isEmpty else { return nil }
        let inside = Set(ATSPI.below(path, in: ATSPI.children(of: items)))
        return pages.first { inside.contains($0.path) }?.path
    }

    /// Whether `box`, as an app gives it, is none: Firefox writes that as -1 throughout.
    static func isNone(_ box: CGRect?) -> Bool {
        box.map { $0.size.width < 0 || $0.size.height < 0 } ?? false
    }

    private static func isMissing(_ page: String, of app: ATSPIApp, on connection: DBusConnection) async -> Bool {
        isNone(await LinuxDesktop.box(of: page, bus: app.bus, on: connection))
    }

    /// Whether `page` is found without a place for the first time, so that one that never gets any
    /// is waited for once.
    private static func isFirst(_ page: String, of app: ATSPIApp) -> Bool {
        waited.withLock { waited in
            if waited.count > 200 { waited = [] }
            return waited.insert(app.bus + page).inserted
        }
    }

    private static let waited = Mutex<Set<String>>([])
}
