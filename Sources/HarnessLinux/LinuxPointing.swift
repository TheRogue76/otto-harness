#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessProtocol

/// Bringing elements into view, and pointing them out to the user.
extension LinuxDesktop {
    /// What came of bringing an element into view.
    enum View {
        case already
        case scrolled
        /// It was asked for, and the element wasn't seen in its window.
        case unseen
    }

    /// Scrolls the element into view unless all of it is, as the window's tree `before` shows it.
    static func bringIntoView(_ element: Element, before: RawNode, in place: Place) async throws -> View {
        if isInView(element.item.path, in: before, of: place) { return .already }
        try await element.scrollIntoView(in: place)
        return await comesIntoView(element, in: place) ? .scrolled : .unseen
    }

    /// Throws when nothing can be pointed out here, whatever is done first.
    static func checkPointing(at element: Element, in place: Place) async throws {
        let (compositor, _) = try await PointingWindow.shared.ready()
        guard place.placed != nil else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(compositor.name) doesn't show \(place.ref.name)'s window, so nothing in it can be pointed out. Tell the user in words where it is."
            )
        }
        guard place.places.apart([element.item.path], in: place.items).isEmpty else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(element.name) is in a menu, and the desktop doesn't tell where those are, so it can't be pointed out. Tell the user in words where it is."
            )
        }
        try await LinuxSession.checkUnlocked()
    }

    /// Scrolls the element into view and shows the user where it is, with `note` beside it; throws when
    /// they couldn't see it there.
    static func point(at element: Element, note: String, before: RawNode, in place: Place, context: ActionContext) async throws {
        guard let window = place.placed else { return }
        _ = try? await bringIntoView(element, before: before, in: place)
        try await context.throwIfStopped()
        guard let (part, popUps) = await visiblePart(of: element.item.path, in: place) else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(element.name) isn't visible in its window, so there is nothing to point at. Open or scroll to what holds it first."
            )
        }
        try await checkPopUps(popUps, at: CGPoint(x: part.midX, y: part.midY), of: element.name)
        let path = element.item.path, isStopped = context.shouldAbort
        try await context.throwIfStopped()
        try await PointingWindow.shared.show(PointingWindow.Target(window: window, part: part, name: element.name) {
            let area = await visibleArea(around: path, in: place)
            guard let now = await extents(of: path, in: place)?.visiblePart(in: area) else { return false }
            return isAbout(now, part)
        } isStopped: { await isStopped() }, note: note)
    }

    /// Throws when a menu or popover the app has open hides `spot`, or would hide the ring there.
    private static func checkPopUps(_ popUps: PopUps, at spot: CGPoint, of name: String) async throws {
        let (compositor, _) = try await PointingWindow.shared.ready()
        if popUps.holdElement {
            guard compositor.showsPopUpsAbovePointing else { return }
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(name) is in a menu or popover, which \(compositor.name) shows above the ring, so the user wouldn't see it. Point at what opens it, or tell the user in words where it is."
            )
        }
        guard popUps.frames.contains(where: { $0.contains(spot) }) else { return }
        throw RPCError(
            code: RPCErrorCode.failed,
            message: "\(name) is behind a menu or popover its app has open, so the user can't see it. Close that first (key escape)."
        )
    }

    /// The part of the element at `path` that shows in its window, once it holds still, and what the app has
    /// open there.
    private static func visiblePart(of path: String, in place: Place) async -> (CGRect, PopUps)? {
        var last: CGRect?
        for _ in 0..<12 {
            let now = await extents(of: path, in: place)
            if let now, let last, isAbout(now, last) { break }
            last = now
            try? await Task.sleep(for: .milliseconds(60))
        }
        var fresh = place
        guard let items = try? await ATSPI.items(of: place.app.bus, on: place.connection) else { return nil }
        fresh.items = items
        let key = AnyHashable(ATSPIKey(bus: place.app.bus, path: path))
        guard let tree = try? await tree(of: fresh, limit: 8000), let last, !LinuxLists.isUntold(last),
              let shown = visiblePart(of: key, in: tree, clip: place.frame) else { return nil }
        let showing = Set(items.filter { $0.states.contains(.showing) }.map { AnyHashable(ATSPIKey(bus: place.app.bus, path: $0.path)) })
        let popUps = PopUps(in: tree, around: key) { showing.contains($0) }
        return last.intersection(await visibleArea(around: path, in: fresh)).visiblePart(in: shown).map { ($0, popUps) }
    }

    private static func isAbout(_ one: CGRect, _ other: CGRect) -> Bool {
        [one.minX - other.minX, one.minY - other.minY, one.maxX - other.maxX, one.maxY - other.maxY].allSatisfy { abs($0) <= 2 }
    }
}
