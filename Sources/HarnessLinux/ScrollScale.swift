import Foundation
import HarnessCore

/// How far apps scroll for what a pointing device sends, which every toolkit reads in its own way.
enum ScrollScale {
    /// How many points an app made with `toolkit` (its accessible name) scrolls for each unit sent,
    /// where a view `extent` points long in that direction scrolls; `asWheel` where the desktop only
    /// takes the steps of a mouse wheel.
    static func points(toolkit: String, extent: Double, asWheel: Bool) -> Double {
        switch toolkit {
        case "GTK": 2.5
        case "gtk": pow(max(extent, 1), 2 / 3) / 10
        case "Chromium": 12
        case "Gecko": asWheel ? 13.8 : 4
        case "Qt": 6
        default: 5
        }
    }

    /// The distance split into parts of at most `longest` units, sent one after another as a hand on a
    /// touchpad would, and at most 500 of them.
    static func parts(dx: Double, dy: Double, longest: Double = 4) -> (count: Int, dx: Double, dy: Double) {
        let count = min(max(Int(bounded: (max(abs(dx), abs(dy)) / longest).rounded(.up)), 1), 500)
        return (count, dx / Double(count), dy / Double(count))
    }

    /// The parts with a tiny one before them, which an app in an X11 window loses: it only learns from the first after the
    /// mouse came to it where the wheel stands. Together they are the whole distance.
    static func primed(dx: Double, dy: Double) -> [(dx: Double, dy: Double)] {
        let share = primer / max(abs(dx), abs(dy), primer * 2)
        let rest = parts(dx: dx * (1 - share), dy: dy * (1 - share))
        return [(dx * share, dy * share)] + Array(repeating: (rest.dx, rest.dy), count: rest.count)
    }

    /// How large the tiny one is, less than a point in any app.
    static let primer = 0.04

    /// The same for a desktop that only takes whole units, at least one of them.
    static func steps(_ distance: Double, longest: Double = 4) -> [Int32] {
        let whole = distance.magnitude < 1 ? (distance < 0 ? -1 : 1) : distance.rounded()
        let count = parts(dx: 0, dy: whole, longest: longest).count
        return (0..<count).map { part in
            Int32(bounded: (whole * Double(part + 1) / Double(count)).rounded() - (whole * Double(part) / Double(count)).rounded())
        }
    }
}

extension LinuxDesktop {
    /// What to send for the app of `place` to scroll by `dx` and `dy` points over the element at `path`,
    /// or anywhere in the window when nil.
    static func scrollUnits(dx: Double, dy: Double, over path: String?, in place: Place) async -> (dx: Double, dy: Double) {
        let toolkit = await toolkit(on: place.app.bus, place.connection)
        var size = place.frame.size
        if toolkit == "gtk", let path {
            let pane = if place.items.first(where: { $0.path == path })?.role == LinuxLists.scrollPane { path } else { LinuxLists.holder(of: path, in: place.items) }
            if let pane, let box = await extents(of: pane, in: place), box.width > 0, box.height > 0 { size = box.size }
        }
        let asWheel = LinuxPermissions.Desktop.current() == .kde
        return (
            dx / ScrollScale.points(toolkit: toolkit, extent: size.width, asWheel: asWheel),
            dy / ScrollScale.points(toolkit: toolkit, extent: size.height, asWheel: asWheel)
        )
    }
}
