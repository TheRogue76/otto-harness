import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// Shows the user where an element is; the helper sets how it is drawn.
public final class Pointing: @unchecked Sendable {
    public static let shared = Pointing()
    /// Draws a ring around `frame`, in global coordinates from the top left, with a note beside it.
    public var draw: (@Sendable (_ frame: CGRect, _ note: String) async -> Void)?

    /// Rings `element`; an error when the user couldn't see it there.
    func show(_ element: AXUIElement, name: String, note: String?, in window: WindowService.Window) async throws {
        guard let frame = ElementResolver.visibleFrame(element, frame: AX.frame(element), clip: window.space.frame) else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(name) isn't visible in its window, so there is nothing to point at.")
        }
        let middle = CGPoint(x: frame.midX, y: frame.midY)
        guard let place = OnScreenWindow.current(of: window.info.id, ignoring: getpid()), !place.occluders.contains(where: { $0.contains(middle) }) else {
            throw RPCError(
                code: RPCErrorCode.failed, message: "\(name) is behind another window or not on the screen, so the user can't see it. Bring its window forward first (window activate)."
            )
        }
        await draw?(frame, note ?? "")
    }
}
