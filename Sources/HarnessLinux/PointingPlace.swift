#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessProtocol

/// Where the ring round something the user is shown goes, and the note beside it.
struct PointingPlace: Equatable, Sendable {
    /// How far the ring is from what it goes round, and the note from the ring.
    static let gap = 6.0, apart = 8.0
    /// How far the note keeps from the edges of the work area.
    static let edge = 8.0
    /// The room the ring's glow takes on each side.
    static let glow = 12.0

    /// The window with both, on the screen.
    var window: CGRect
    /// The ring and the note, in the window.
    var ring: CGRect
    var note: CGRect?

    /// The ring goes round `element` wherever that is; a note of `size` goes below it, or above it without
    /// room there, and stays inside `area`, the part of `screen` that windows go in.
    init(around element: CGRect, note size: CGSize?, in area: CGRect, of screen: CGRect) {
        let ring = CGRect(
            x: element.minX.rounded() - Self.gap, y: element.minY.rounded() - Self.gap,
            width: element.width.rounded() + 2 * Self.gap, height: element.height.rounded() + 2 * Self.gap
        )
        let note = size.map { CGRect(origin: Self.origin(of: $0, beside: ring, in: area), size: $0) }
        let glowing = ring.insetBy(dx: -Self.glow, dy: -Self.glow)
        let all = (note.map { glowing.union($0) } ?? glowing).integral
        let window = all.intersection(screen.integral)
        self.window = window.isNull || window.isEmpty ? all : window
        self.ring = ring.offsetBy(dx: -self.window.minX, dy: -self.window.minY)
        self.note = note?.offsetBy(dx: -self.window.minX, dy: -self.window.minY)
    }

    private static func origin(of size: CGSize, beside ring: CGRect, in area: CGRect) -> CGPoint {
        let inside = area.insetBy(dx: edge, dy: edge)
        let below = ring.maxY + apart, above = ring.minY - apart - size.height
        let x = max(min((ring.midX - size.width / 2).rounded(), inside.maxX - size.width), inside.minX)
        if below + size.height <= inside.maxY { return CGPoint(x: x, y: max(below, inside.minY)) }
        if above >= inside.minY { return CGPoint(x: x, y: min(above, inside.maxY - size.height)) }
        return CGPoint(x: x, y: max(inside.maxY - size.height, inside.minY))
    }

    /// How long a note shows, in seconds: as long as it takes to read.
    static func seconds(for note: String) -> Double { min(12, 4 + 0.06 * Double(note.count)) }

    /// The size a window has to have for GNOME's extension to put its top-left corner at `origin`: put at
    /// the bottom right of `area`, it ends this far from its edges.
    static func size(reaching origin: CGPoint, in area: CGRect) -> CGSize {
        CGSize(width: max(area.maxX - gnomeSide - origin.x, 1), height: max(area.maxY - gnomeEnd - origin.y, 1))
    }

    /// The work area, from where GNOME's extension put a window at its top left and at its bottom right.
    static func area(from topLeft: CGRect, to bottomRight: CGRect) -> CGRect {
        let origin = CGPoint(x: topLeft.minX - gnomeSide, y: topLeft.minY - gnomeEnd)
        return CGRect(x: origin.x, y: origin.y, width: bottomRight.maxX + gnomeSide - origin.x, height: bottomRight.maxY + gnomeEnd - origin.y)
    }

    /// How far from the sides, and from the top or the bottom, of the work area GNOME's extension puts
    /// windows.
    private static let gnomeSide = 8.0, gnomeEnd = 6.0
}

/// Why the user can't see a place in a window.
enum PointingObstacle: Equatable {
    /// The window isn't there any more.
    case gone
    /// It is minimized or on a desktop that isn't showing.
    case notShowing
    /// The place is off the screen.
    case offScreen
    case behind(CompositorWindow)

    /// What keeps the user from seeing `spot`, which is in `target`; nil when nothing does. Of Otto's own
    /// windows, those that clicks go through hide nothing.
    static func at(_ spot: CGPoint, of target: CompositorWindow, in scene: Scene, own: OwnUI.Build = OwnUI.current) -> PointingObstacle? {
        guard let now = WindowStanding(of: target, in: scene.windows).window else { return .gone }
        guard now.isShown else { return .notShowing }
        guard scene.screens.contains(where: { $0.contains(spot) }) else { return .offScreen }
        let above = scene.windows.filter { other in
            guard !WindowStanding.isSame(other, now), other.isShown, (other.outer ?? other.frame).contains(spot) else { return false }
            if own.owns(other), TowerMarkMethod.seeThroughTitles.contains(other.title) { return false }
            guard let stack = other.stack, let mine = now.stack else { return true }
            return stack > mine
        }
        return above.max { ($0.stack ?? .max) < ($1.stack ?? .max) }.map(PointingObstacle.behind)
    }

    /// Why `name` isn't pointed at, and what to do about it.
    func refusal(of name: String, own: OwnUI.Build = OwnUI.current) -> RPCError {
        let otto = HarnessProduct.displayName
        let message = switch self {
        case .gone: "\(name)'s window has closed, so there is nothing to point at."
        case .notShowing: "\(name)'s window is minimized or on another workspace, so the user can't see it. Bring its window forward first (window activate)."
        case .offScreen: "\(name) is past the edge of the screen, so the user can't see it. Move its window first (window move <x>,<y>)."
        case .behind(let cover) where cover.title == TowerMarkMethod.drivingTitle && own.owns(cover):
            "\(name) is behind \(otto)'s “\(cover.title)”, so the user can't see it. That goes 8 s after an agent's last step; try again then."
        case .behind(let cover) where own.owns(cover):
            "\(name) is behind a window of \(otto)'s own, so the user can't see it. Tell them in words where it is, or try again once that window is gone."
        case .behind(let cover):
            "\(name) is behind \(cover.title.isEmpty ? "another window" : "“\(cover.title)”"), so the user can't see it. Bring its window forward first (window activate)."
        }
        return RPCError(code: RPCErrorCode.failed, message: message)
    }
}
