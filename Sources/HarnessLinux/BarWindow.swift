#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessProtocol

/// The talk bar's window as the compositor has it, and the window the user was in before it.
public struct BarWindow: Sendable {
    /// How far below the top of the work area the bar is, in points.
    static let gap = 12.0

    /// The window that was in front when the bar was asked for.
    public struct Front: Sendable {
        let window: CompositorWindow
        /// The process its app is known by.
        public let pid: Int32?
        /// What the user calls the app.
        public let name: String?
    }

    /// Who has the focus.
    public enum Holder: Sendable, Equatable { case bar, other, nobody }

    private let compositor: any Compositor
    private let appID: String

    /// The bar whose app ID is `appID`; nil when nothing can be told of this session's windows.
    public init?(appID: String) async {
        guard let compositor = await Compositors.current() else { return nil }
        (self.compositor, self.appID) = (compositor, appID)
    }

    init(appID: String, compositor: any Compositor) {
        (self.compositor, self.appID) = (compositor, appID)
    }

    /// Why this desktop can't show the bar; nil when it can.
    public static func problem() async -> String? {
        if await Compositors.current() != nil { return nil }
        if LinuxPermissions.Desktop.current() == .gnome { return "It needs the \(HarnessProduct.displayName) extension for GNOME, which isn't running." }
        return "It needs a desktop that tells \(HarnessProduct.displayName) which window is in front: GNOME, KDE Plasma or Sway."
    }

    /// Readies the compositor for the bar's first window.
    public func prepare() async { try? await compositor.prepareBar(appID: appID) }

    /// Who has the focus now.
    public func holder() async throws -> Holder {
        guard let focused = try await compositor.windows().first(where: \.focused) else { return .nobody }
        return focused.appID == appID ? .bar : .other
    }

    /// The window the user is in; nil when there is none, or when it is one of Otto's own.
    public func front() async throws -> Front? {
        let deadline = ContinuousClock.now + .milliseconds(300)
        var focused = try await compositor.windows().first(where: \.focused)
        while focused.map(FrontWindow.isMarker) == true, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
            focused = try await compositor.windows().first(where: \.focused)
        }
        guard let focused, !Self.isOwn(focused) else { return nil }
        return await Self.front(focused)
    }

    static func isOwn(_ window: CompositorWindow) -> Bool { window.appID?.hasPrefix(HarnessProduct.linuxAppID) ?? false }

    private static func front(_ window: CompositorWindow) async -> Front {
        let installed = InstalledApps.shared
        var pid = window.pid
        if let shown = pid, LinuxProcesses().sandbox(of: shown) != nil,
           let apps = try? await ATSPI.apps(on: ATSPIBus.shared.connection()), !apps.contains(where: { $0.pid == shown }) {
            let wanted = Set(installed.identities(of: shown).map(\.id) + [window.appID].compactMap(\.self))
            pid = apps.first { app in app.pid.map { installed.identities(of: $0).contains { wanted.contains($0.id) } } ?? false }?.pid ?? shown
        }
        return Front(window: window, pid: pid, name: name(of: window, pid: pid, installed: installed))
    }

    /// What the user calls the app a window is of: the name of its desktop entry, or the last part of
    /// its ID.
    static func name(of window: CompositorWindow, pid: Int32?, installed: InstalledApps) -> String? {
        if let id = window.appID, !id.isEmpty, let entry = installed.all.first(where: { $0.id == id || $0.windowClass == id }) { return entry.name }
        if let entry = pid.flatMap({ installed.identities(of: $0).first }) { return entry.name }
        return window.appID.flatMap { $0.split(separator: ".").last.map(String.init) } ?? (window.title.isEmpty ? nil : window.title)
    }

    /// Puts the bar's window in place over `front` once it is there, with the focus, and says whether it
    /// has it.
    public func show(over front: Front?, timeout: Duration = .seconds(2)) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        var placed: CGPoint?
        while ContinuousClock.now < deadline {
            if let window = try? await window(), window.frame.width > 0 {
                if window.focused, placed == window.frame.origin { return true }
                guard (try? await compositor.placeBar(window, over: front?.window)) != nil else { return false }
                placed = try? await self.window()?.frame.origin
                continue
            }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return false
    }

    private func window() async throws -> CompositorWindow? { try await compositor.windows().first { $0.appID == appID } }

    /// Gives the focus to the window the user was in, and says whether the bar has lost it. A window that
    /// is gone is left be.
    public func giveFocus(to front: Front, timeout: Duration = .seconds(1)) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        var asked = false
        while ContinuousClock.now < deadline {
            guard let windows = try? await compositor.windows() else { return false }
            let focused = windows.first(where: \.focused)
            if focused?.id == front.window.id, focused?.key == front.window.key { return true }
            guard windows.contains(where: { $0.id == front.window.id && $0.key == front.window.key && !$0.minimized }) else {
                return focused?.appID != appID
            }
            if !asked { asked = (try? await compositor.raise(front.window)) != nil }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return (try? await holder()) == .other
    }

    /// Waits until the bar's window is gone, and says whether it is.
    public func gone(timeout: Duration = .seconds(1)) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            guard let windows = try? await compositor.windows() else { return false }
            if !windows.contains(where: { $0.appID == appID }) { return true }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return false
    }
}

extension AppLookup {
    /// The apps the talk bar finds by name: those that menus show, and those with a window that have no
    /// desktop entry; by name, desktop ID and whether they run.
    public static func known() async -> [(name: String, id: String, isRunning: Bool)] {
        let installed = InstalledApps.shared
        let apps = await (try? ATSPI.apps(on: ATSPIBus.shared.connection())) ?? []
        let shown = await (try? Compositors.current()?.windows()) ?? []
        return known(installed: installed, running: apps, windows: shown)
    }

    static func known(installed: InstalledApps, running: [ATSPIApp], windows: [CompositorWindow]) -> [(name: String, id: String, isRunning: Bool)] {
        let ours = Set(windows.filter { $0.appID?.hasPrefix(HarnessProduct.linuxAppID) ?? false }.compactMap(\.pid))
        let inWindows = Set(windows.compactMap(\.pid)).subtracting(ours)
        var open = Set(windows.compactMap(\.appID))
        var others: [(name: String, id: String, isRunning: Bool)] = []
        for app in running {
            guard let pid = app.pid else { continue }
            let entries = installed.identities(of: pid)
            open.formUnion(entries.map(\.id))
            if entries.isEmpty, inWindows.contains(pid), LinuxDesktop.displayName(app) != app.bus {
                others.append((LinuxDesktop.displayName(app), app.name, true))
            }
        }
        for pid in inWindows { open.formUnion(installed.identities(of: pid).map(\.id)) }
        let entries = installed.all.filter { $0.isShown && !$0.id.hasPrefix(HarnessProduct.linuxAppID) }.map { entry in
            (name: entry.name, id: entry.id, isRunning: open.contains(entry.id) || (entry.windowClass.map(open.contains) ?? false))
        }
        return entries + others.filter { other in !entries.contains { $0.id == other.id } }
    }
}
