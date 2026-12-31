import Foundation
import HarnessDBus

/// Whether an element an app still lists is in something the app shows.
enum ElementStanding: Equatable {
    /// Its parents lead up to the app; `window` is the open window they pass, for the caller to
    /// check it still has a size, and nil for a minimized one or a popup of the app's own.
    case shown(window: ATSPIItem?)
    /// They end below the app, or lead to a closed window or a web page that isn't showing.
    case gone
    /// They lead to `parent`, which the app's items don't have.
    case unlisted(parent: String)

    /// The standing of the element at `path`, from the app's items. The outermost web page an
    /// element is in must be showing: Firefox keeps the pages of its other tabs in the window,
    /// and pages keep what is scrolled out of view, without either showing.
    init(of path: String, in items: [ATSPIItem]) {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let showingKnown = items.contains { $0.states.contains(.showing) }
        guard var current = byPath[path] else {
            self = .gone
            return
        }
        if current.states.contains(.defunct) {
            self = .gone
            return
        }
        var page: ATSPIItem?
        for _ in 0..<500 {
            if ATSPIRoles.ax(current.role, states: current.states)?.role == "AXWebArea" { page = current }
            if current.path == ATSPI.root || current.parent == ATSPI.root {
                let isMinimized = current.states.contains(.iconified)
                let isClosed = (AppWindows.isWindow(current) || current.role == PlainWindows.filler) && !current.states.contains(.showing) && !isMinimized
                let isCovered = page.map { !$0.states.contains(.showing) } ?? false
                self = showingKnown && (isClosed || isCovered)
                    ? .gone : .shown(window: AppWindows.isWindow(current) && !isMinimized ? current : nil)
                return
            }
            guard !Self.isNowhere(current.parent) else {
                self = .gone
                return
            }
            guard let parent = byPath[current.parent] else {
                self = .unlisted(parent: current.parent)
                return
            }
            current = parent
        }
        self = .shown(window: nil)
    }

    /// Whether a parent's path says there's no parent.
    static func isNowhere(_ path: String) -> Bool {
        path.isEmpty || path == "/org/a11y/atspi/null"
    }

    /// What an app answers when asked for an element's parent.
    enum Above: Equatable {
        case parent(String)
        /// The element has none, or no longer exists.
        case none
        /// The app didn't answer.
        case unknown
    }

    /// Whether the parents of an element the app's items don't have lead up to the app; also
    /// true when the app doesn't answer or there are more than 100.
    static func leadsToApp(_ path: String, above: (String) async -> Above) async -> Bool {
        var current = path
        for _ in 0..<100 {
            if current == ATSPI.root { return true }
            switch await above(current) {
            case .parent(let parent):
                if isNowhere(parent) { return false }
                current = parent
            case .none: return false
            case .unknown: return true
            }
        }
        return true
    }
}

extension LinuxDesktop {
    /// Whether the element at `path` is still in something its app shows, asking the app about
    /// parents its items don't have. A GTK window that was hidden still claims to show, at 0×0.
    static func isAttached(_ path: String, in place: Place) async -> Bool {
        switch ElementStanding(of: path, in: place.items) {
        case .shown(let window?): return await hasArea(window, bus: place.app.bus, on: place.connection)
        case .shown(nil): return true
        case .gone: return false
        case .unlisted(let parent):
            return await ElementStanding.leadsToApp(parent) { path in
                do {
                    let value = try await place.connection.property(place.app.bus, path, ATSPI.accessible, "Parent", timeout: ATSPI.timeout)
                    return value.fields?.last?.string.map(ElementStanding.Above.parent) ?? .unknown
                } catch DBusError.failed {
                    return .none
                } catch {
                    return .unknown
                }
            }
        }
    }
}
