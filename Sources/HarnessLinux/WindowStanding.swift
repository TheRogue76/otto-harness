import Foundation

/// Where the compositor says a window is after an action on it.
enum WindowStanding: Equatable {
    case there(CompositorWindow)
    /// The compositor lists its windows and this one isn't among them.
    case gone
    /// The compositor didn't list its windows.
    case unknown

    var window: CompositorWindow? {
        if case .there(let window) = self { window } else { nil }
    }

    /// The window in a list the compositor gave, by the compositor's own ID and not by its place
    /// in the list; nil stands for a list it didn't give.
    init(of window: CompositorWindow, in listed: [CompositorWindow]?) {
        guard let listed else {
            self = .unknown
            return
        }
        self = listed.first { Self.isSame($0, window) }.map(WindowStanding.there) ?? .gone
    }

    static func isSame(_ one: CompositorWindow, _ other: CompositorWindow) -> Bool {
        one.id == other.id && one.key == other.key
    }

    /// The window as `list` shows it now, asked again up to twice while it isn't there but
    /// `isListed` says its app still has it, since KWin's list sometimes misses a window for a
    /// moment.
    static func look(
        for window: CompositorWindow, list: () async -> [CompositorWindow]?, isListed: () async -> Bool,
        sleep: (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) async -> WindowStanding {
        for _ in 0..<2 {
            let standing = WindowStanding(of: window, in: await list())
            guard standing == .gone, await isListed() else { return standing }
            await sleep(.milliseconds(200))
        }
        return WindowStanding(of: window, in: await list())
    }

    /// Which window has the focus after another was asked for.
    enum Front: Equatable {
        case asked
        /// Another window, or none.
        case other(CompositorWindow?)
        /// The compositor didn't list its windows.
        case unknown
    }

    /// Whether `window` is the focused one in what `list` gives, looked at every 50 ms for half a
    /// second.
    static func watchFront(
        _ window: CompositorWindow, looks: Int = 11, list: () async -> [CompositorWindow]?,
        sleep: (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) async -> Front {
        var front = Front.unknown
        for look in 0..<looks {
            if look > 0 { await sleep(.milliseconds(50)) }
            guard let listed = await list() else { continue }
            let focused = listed.first(where: \.focused)
            if let focused, isSame(focused, window) { return .asked }
            front = .other(focused)
        }
        return front
    }

    /// What to call the app's window that `front` is, `“Sheet”` or `dialog` without a title, when its tree in `items` says that's an alert,
    /// a dialog or modal; nil for any other window, and for one of another app than `window`,
    /// which is the one at `path`. The compositor's windows are `listed`.
    static func dialog(
        _ front: CompositorWindow, insteadOf window: CompositorWindow, at path: String, in items: [ATSPIItem], listed: [CompositorWindow]
    ) -> String? {
        guard front.pid != nil, front.pid == window.pid, !isSame(front, window) else { return nil }
        let showingKnown = items.contains { $0.states.contains(.showing) }
        let others = items.filter { AppWindows.isWindow($0) && $0.path != path && (!showingKnown || $0.states.contains(.showing)) }
        let titled = others.filter { !$0.name.isEmpty && $0.name == front.title }
        let isFront: (ATSPIItem) -> Bool = { item in
            Compositors.match(listed, pid: window.pid, title: item.name).map { isSame($0, front) } ?? false
        }
        let candidates = titled.isEmpty ? others.filter(isFront) : titled
        guard let found = candidates.first(where: { $0.states.contains(.active) }) ?? candidates.first, isDialog(found) else { return nil }
        let title = found.name.isEmpty ? front.title : found.name
        return title.isEmpty ? "dialog" : "“\(title)”"
    }

    /// Whether an app's tree says one of its windows is an alert, a dialog or modal.
    static func isDialog(_ item: ATSPIItem) -> Bool {
        item.states.contains(.modal) || ATSPIRoles.ax(item.role, states: item.states)?.subrole == "AXDialog"
    }

    /// What is in front, for a window that isn't: `its window “Sheet” is in front`, or
    /// `org.gnome.Nautilus is in front`.
    static func describe(front: CompositorWindow?, insteadOf window: CompositorWindow) -> String {
        guard let front else { return "no window has the focus" }
        if front.pid != nil, front.pid == window.pid { return "its window “\(front.title)” is in front" }
        return "\(front.appID.flatMap { $0.isEmpty ? nil : $0 } ?? "“\(front.title)”") is in front"
    }

    /// The effect of an action on a window the compositor says nothing about afterwards.
    static func unknownEffect(compositor: String) -> (effect: String, suggestion: String?) {
        ("unverifiable", "\(compositor) didn't list its windows afterwards, so the result can't be told; `windows` shows the app's windows.")
    }
}
