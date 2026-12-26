import Foundation
import HarnessProtocol

/// An app's windows and keyboard focus as its accessibility items show them at one moment.
struct AppWindows: Equatable {
    /// One window a user would name.
    struct Window: Equatable {
        /// The id `otto windows` shows for it.
        var id: UInt32
        var path: String
        var title: String
    }

    /// The windows that are showing or minimized and have a title, in the items' order. GTK's
    /// tooltips are untitled windows, and GTK names a dialog's window only once it shows.
    var windows: [Window]
    /// The path of the element that has the keyboard focus; nil when none has it or it can't be
    /// told which of several does.
    var focus: String?
    /// The path of the window `focus` is in.
    var focusWindow: String?

    init(windows: [Window], focus: String? = nil, focusWindow: String? = nil) {
        self.windows = windows
        self.focus = focus
        self.focusWindow = focusWindow
    }

    /// The windows and focus the items of the app on `bus` show. A focused element in the active
    /// window wins over others; without one, a focused element counts only when it's the only one.
    init(items: [ATSPIItem], bus: String) {
        let shown = Self.shown(items)
        windows = shown.filter { !$0.name.isEmpty }.map { Window(id: LinuxDesktop.windowID(bus: bus, path: $0.path), path: $0.path, title: $0.name) }
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let shownPaths = Set(shown.map(\.path))
        let focused = items.filter { $0.states.contains(.focused) && !Self.isWindow($0) }.compactMap { item -> (String, ATSPIItem)? in
            guard let window = Self.window(of: item, byPath: byPath), shownPaths.contains(window.path) else { return nil }
            return (item.path, window)
        }
        let chosen = focused.first { $0.1.states.contains(.active) } ?? (focused.count == 1 ? focused[0] : nil)
        focus = chosen?.0
        focusWindow = chosen?.1.path
    }

    /// The windows that are showing or minimized, titled or not.
    private static func shown(_ items: [ATSPIItem]) -> [ATSPIItem] {
        let showingKnown = items.contains { $0.states.contains(.showing) }
        return items.filter { item in
            isWindow(item) && (!showingKnown || item.states.contains(.showing) || item.states.contains(.iconified))
        }
    }

    /// The ids of the windows of the app on `bus` that are showing or minimized, titled or not.
    static func shown(_ items: [ATSPIItem], bus: String) -> Set<UInt32> {
        Set(shown(items).map { LinuxDesktop.windowID(bus: bus, path: $0.path) })
    }

    /// Whether an item is one of its app's windows.
    static func isWindow(_ item: ATSPIItem) -> Bool {
        item.parent == ATSPI.root && LinuxDesktop.windowRoles.contains(item.role)
    }

    /// The window an item is in, found through its parents.
    static func window(of item: ATSPIItem, byPath: [String: ATSPIItem]) -> ATSPIItem? {
        var current = item
        for _ in 0..<500 {
            if isWindow(current) { return current }
            guard let parent = byPath[current.parent] else { return nil }
            current = parent
        }
        return nil
    }

    /// The elements around `item` up to its window, the nearest first; nil when a web page is among
    /// them or none of them is a window.
    static func holdersOutsidePages(of item: ATSPIItem, byPath: [String: ATSPIItem]) -> [ATSPIItem]? {
        var holders: [ATSPIItem] = []
        while holders.count < 500, let holder = byPath[holders.last?.parent ?? item.parent] {
            holders.append(holder)
            if isWindow(holder) { return holders }
            if ATSPIRoles.ax(holder.role, states: holder.states)?.role == "AXWebArea" { return nil }
        }
        return nil
    }

    /// Notices for the windows that opened or closed between `before` and `after`, as the Mac
    /// gives them: a window of the app that opened or closed, or the acted-on window `acted`
    /// closing.
    static func notices(before: AppWindows, after: AppWindows, acted: UInt32) -> [Notice] {
        let had = Set(before.windows.map(\.id))
        let has = Set(after.windows.map(\.id))
        var notices = after.windows.filter { !had.contains($0.id) }.map { window in
            Notice(kind: "windowOpened", message: "Opened window \(window.id) “\(window.title)”.")
        }
        for window in before.windows where !has.contains(window.id) {
            notices.append(window.id == acted
                ? Notice(kind: "windowClosed", message: "The window closed.")
                : Notice(kind: "windowClosed", message: "Closed window \(window.id) “\(window.title)”."))
        }
        return notices
    }

    /// The focused element in `after` when it's in a window other than the acted-on one at
    /// `acted` and isn't the element focused in `before`.
    static func movedFocus(before: AppWindows, after: AppWindows, acted: String) -> String? {
        guard let focus = after.focus, let window = after.focusWindow, window != acted, focus != before.focus else { return nil }
        return focus
    }
}
