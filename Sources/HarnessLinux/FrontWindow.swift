import Foundation
import HarnessProtocol

/// The window that was in front before a browser was handed an address, which gets the front back
/// when the browser takes it, as it does in KDE.
struct FrontWindow {
    private let window: CompositorWindow
    /// The browser's process.
    private let browser: pid_t
    private let compositor: any Compositor

    /// Nil when the window in front is the browser's own, or can't be told.
    init?(besides browser: pid_t) async {
        guard let compositor = await Compositors.current() else { return nil }
        let deadline = ContinuousClock.now + .milliseconds(300)
        var front = (try? await compositor.windows()).flatMap(Self.front)
        while front.map(Self.isMarker) == true, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
            front = (try? await compositor.windows()).flatMap(Self.front)
        }
        guard let front, let pid = front.pid, pid != browser, !Self.isMarker(front) else { return nil }
        (self.window, self.browser, self.compositor) = (front, browser, compositor)
    }

    /// How long KDE is given to put the browser in front, which it does up to a moment after the
    /// browser has the address.
    static let patience: Duration = .milliseconds(600)

    /// Brings the window forward again when the browser is in front, and says whether it was.
    @discardableResult
    func takeBack() async -> Bool {
        guard let windows = try? await compositor.windows(), Self.isTaken(windows, by: browser) else { return false }
        let back = OwnUI.keeper(of: window, in: windows)
        if let back, windows.contains(where: { $0.id == back.id && $0.key == back.key }) { try? await compositor.activate(back) }
        return true
    }

    /// The same once the browser is in front, which is waited for in KDE.
    func takeBackWhenTaken() async {
        let deadline = ContinuousClock.now + (compositor is KWinCompositor ? Self.patience : .zero)
        while await !takeBack(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    /// Whether a window is one of those Otto marks its work with, which KDE gives the focus for a
    /// moment when they come up.
    static func isMarker(_ window: CompositorWindow) -> Bool {
        window.appID.map { $0.hasPrefix(HarnessProduct.linuxAppID) && $0.hasSuffix(".Marker") } ?? false
    }

    private static func front(of windows: [CompositorWindow]) -> CompositorWindow? { windows.first(where: \.focused) }

    /// Whether one of the `windows` of the process `browser` is the one in front.
    static func isTaken(_ windows: [CompositorWindow], by browser: pid_t) -> Bool {
        front(of: windows)?.pid == browser
    }
}
