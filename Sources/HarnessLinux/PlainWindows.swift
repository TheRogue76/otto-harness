import Foundation
import HarnessDBus
import Synchronization

/// Tells which of the top-level "filler" elements of an app are its windows. Qt gives a window that is a plain widget that
/// role, and its tooltips and hidden helper windows too.
enum PlainWindows {
    /// The AT-SPI role "filler".
    static let filler: UInt32 = 20
    /// The AT-SPI role "frame", which such a window gets here.
    static let frame: UInt32 = 23

    /// The paths of the plain windows found so far, by their app's name on the accessibility bus.
    private static let known = Mutex<[String: Set<String>]>([:])

    /// The items of the app on `bus` with its plain windows as frames.
    static func marked(_ items: [ATSPIItem], bus: String, on connection: DBusConnection) async -> [ATSPIItem] {
        let found = candidates(in: items)
        guard !found.isEmpty else { return items }
        let before = known.withLock { $0[bus] ?? [] }
        var windows = before.intersection(found.map(\.path))
        if windows.count < found.count {
            windows = await windows.union(told(found, in: items, bus: bus, on: connection))
            known.withLock { $0[bus, default: []].formUnion(windows) }
        }
        return framed(items, windows: windows)
    }

    /// The top-level fillers that show and have a name.
    static func candidates(in items: [ATSPIItem]) -> [ATSPIItem] {
        items.filter { $0.role == filler && $0.parent == ATSPI.root && $0.states.contains(.showing) && !$0.name.isEmpty }
    }

    /// `items` with those at the paths `windows` as frames.
    static func framed(_ items: [ATSPIItem], windows: Set<String>) -> [ATSPIItem] {
        guard !windows.isEmpty else { return items }
        return items.map { item in
            guard windows.contains(item.path) else { return item }
            var item = item
            item.role = frame
            return item
        }
    }

    /// The paths of the `candidates` the compositor has a window for.
    private static func told(_ candidates: [ATSPIItem], in items: [ATSPIItem], bus: String, on connection: DBusConnection) async -> Set<String> {
        let pid = await ATSPI.pid(of: bus, on: connection)
        let placed = try? await Compositors.current()?.windows()
        return windows(among: candidates, items: items, placed: placed?.filter { pid != nil && $0.pid == pid })
    }

    /// The paths of the `candidates` that are windows: as many of each title as the compositor has windows `placed` for the
    /// app beyond its ordinary ones, the active first; all of them when it has none for the app or can't be asked.
    static func windows(among candidates: [ATSPIItem], items: [ATSPIItem], placed: [CompositorWindow]?) -> Set<String> {
        guard let placed, !placed.isEmpty else { return Set(candidates.map(\.path)) }
        var left = placed
        func take(_ item: ATSPIItem) -> Bool {
            guard let index = left.firstIndex(where: { $0.title == item.name }) ?? left.firstIndex(where: { Compositors.isTitle(item.name, of: $0) }) else { return false }
            left.remove(at: index)
            return true
        }
        for item in items where AppWindows.isWindow(item) && item.states.contains(.showing) { _ = take(item) }
        let active = candidates.filter { $0.states.contains(.active) }, others = candidates.filter { !$0.states.contains(.active) }
        return Set((active + others.sorted { $0.index < $1.index }).filter(take).map(\.path))
    }
}
