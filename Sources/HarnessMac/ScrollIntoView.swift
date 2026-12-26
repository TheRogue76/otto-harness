import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// Bringing an element into view with the wheel, for a scroll area that accessibility can't
/// scroll, as SwiftUI's forms are.
enum ScrollIntoView {
    /// How it was scrolled, and the real-input session to end when the mouse was used.
    struct Wheel {
        var via: String
        var notices: [Notice] = []
        var session: RealInputSession?
    }

    /// One scroll of a scroll area that keeps an element out of view: where to turn the wheel and
    /// how far, in global points.
    struct Turn {
        var point: CGPoint
        var dx: Double
        var dy: Double
    }

    /// Whether at least a point of `element` shows in its window and the scroll areas around it.
    static func isInView(_ element: AXUIElement, window: WindowService.Window) -> Bool {
        ElementResolver.visibleFrame(element, frame: AX.frame(element), clip: window.space.frame) != nil
    }

    /// The scroll that brings `element` nearer: of the innermost scroll area it is outside of,
    /// from the element outward. Nil when none keeps it out of view.
    static func turn(for element: AXUIElement, window: CGRect) -> Turn? {
        guard let target = AX.frame(element) else { return nil }
        var current = AX.element(element, "AXParent")
        while let node = current, AX.role(node) != "AXWindow" {
            if AX.role(node) == "AXScrollArea", let area = AX.frame(node) {
                let viewport = area.intersection(window)
                let outsideY = target.minY < viewport.minY || target.maxY > viewport.maxY
                let outsideX = target.minX < viewport.minX || target.maxX > viewport.maxX
                if outsideX || outsideY,
                   let shown = PointerService.onScreen(ElementResolver.visibleFrame(node, frame: area, clip: window)) {
                    return Turn(
                        point: CGPoint(x: shown.midX, y: shown.midY),
                        dx: outsideX ? -(target.midX - viewport.midX) : 0, dy: outsideY ? -(target.midY - viewport.midY) : 0
                    )
                }
            }
            current = AX.element(node, "AXParent")
        }
        return nil
    }

    /// Most scrolls tried before giving up.
    private static let tries = 4

    /// Scrolls `element` into view with the wheel: in the background where the window takes that,
    /// and otherwise with the real mouse when `mayUseMouse`. Nil when nothing brought it into
    /// view and `mayUseMouse` is off; an error when it is on.
    static func withWheel(
        _ element: AXUIElement, name: String, window: WindowService.Window, app: AppRef, context: ActionContext, mayUseMouse: Bool
    ) async throws -> Wheel? {
        var wheel = Wheel(via: "background scroll")
        let origin = CGPoint(x: window.space.frame.minX, y: window.space.frame.minY)
        for _ in 0..<tries {
            guard let turn = turn(for: element, window: window.space.frame) else { break }
            guard BackgroundInput.routes(at: turn.point, in: window) else {
                if let off = BackgroundInput.turnedOffNotice(.scroll(dx: turn.dx, dy: turn.dy), at: turn.point, in: window) { wheel.notices.append(off) }
                break
            }
            let before = AX.frame(element)
            guard await BackgroundClick.scroll(
                pid: app.pid, window: window.info.id, at: turn.point, windowOrigin: origin, dx: turn.dx, dy: turn.dy
            ) else { break }
            for _ in 0..<8 where AX.frame(element) == before { try await Task.sleep(for: .milliseconds(50)) }
            try await Task.sleep(for: .milliseconds(150))
            if isInView(element, window: window) { return wheel }
            if AX.frame(element) == before { break }
        }
        guard mayUseMouse else { return nil }
        guard turn(for: element, window: window.space.frame) != nil else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(name) can't be scrolled into view: nothing around it scrolls. Make the window larger or move it on screen.")
        }
        let session = try await RealInputSession.begin(app: app, window: window, context: context, keyboard: false)
        do {
            _ = try await PointerService.bringOnScreen(PointerService.Placement(element: element), session: session, window: window)
        } catch {
            await session.end()
            await session.finish()
            throw error
        }
        await session.end()
        return Wheel(via: "real input", notices: wheel.notices, session: session)
    }
}
