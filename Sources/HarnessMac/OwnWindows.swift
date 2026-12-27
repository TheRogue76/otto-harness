import AppKit
import ApplicationServices
import HarnessProtocol

/// This process's own windows, which are the user's: agents neither click them nor read them off the
/// main thread.
enum OwnWindows {
    /// What of this process's is at a point of the screen.
    enum Cover: Equatable {
        /// Nothing, or something behind another app's window.
        case none
        /// Only drawings that clicks go through, such as the ring around a window.
        case drawing
        /// A window that would take a click.
        case window
    }

    /// Runs `body`, which reads or changes `element`, on the main thread when the element is this
    /// process's own: accessibility then runs the interface's code on the calling thread.
    static func reaching<T>(_ element: AXUIElement, _ body: () -> T) -> T {
        var pid: pid_t = 0
        guard !Thread.isMainThread, AXUIElementGetPid(element, &pid) == .success, pid == getpid() else { return body() }
        return DispatchQueue.main.sync(execute: body)
    }

    /// What of this process's is at `point`, in global coordinates from the top left.
    static func cover(at point: CGPoint) -> Cover {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let taking = onMain { Set(NSApplication.shared.windows.filter { $0.isVisible && !$0.ignoresMouseEvents }.map(\.windowNumber)) }
        let others = HarnessVariant.allCases.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleIdentifier) }
            .map(\.processIdentifier).filter { $0 != getpid() }
        return cover(at: point, in: list, own: getpid(), takingClicks: taking, others: Set(others))
    }

    /// The same from a front-to-back window list and the numbers of the own windows that take clicks;
    /// a panel of the other build, by its process in `others`, counts as one that does.
    static func cover(at point: CGPoint, in list: [[String: Any]], own: pid_t, takingClicks: Set<Int>, others: Set<pid_t> = []) -> Cover {
        var cover = Cover.none
        for window in list {
            guard let owner = window[kCGWindowOwnerPID as String] as? pid_t, let number = window[kCGWindowNumber as String] as? Int,
                  let bounds = window[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let frame = CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            guard frame.contains(point) else { continue }
            if owner == own {
                if takingClicks.contains(number) { return .window }
                cover = .drawing
            } else if (window[kCGWindowLayer as String] as? Int ?? 0) == 0 {
                return cover
            } else if others.contains(owner) {
                return .window
            }
        }
        return cover
    }

    private static func onMain<T: Sendable>(_ body: @MainActor () -> T) -> T {
        if Thread.isMainThread { return MainActor.assumeIsolated(body) }
        return DispatchQueue.main.sync { MainActor.assumeIsolated(body) }
    }
}
