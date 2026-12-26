#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Whether windows in front of another leave any of it showing.
package enum WindowCover {
    /// Whether `covers` together hide all of `frame`, but for slivers up to `sliver` points wide,
    /// such as what rounded corners leave.
    package static func hides(_ frame: CGRect, under covers: [CGRect], sliver: CGFloat = 2) -> Bool {
        var left: [CGRect] = [frame]
        for cover in covers {
            left = left.flatMap { rest(of: $0, without: cover) }
            left.removeAll { $0.width <= sliver || $0.height <= sliver }
            if left.isEmpty { return true }
        }
        return false
    }

    /// What is left of `rect` when `cover` is cut out of it, as up to four rectangles.
    static func rest(of rect: CGRect, without cover: CGRect) -> [CGRect] {
        let cut = rect.intersection(cover)
        guard !cut.isNull, !cut.isEmpty else { return [rect] }
        let above = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: cut.minY - rect.minY)
        let below = CGRect(x: rect.minX, y: cut.maxY, width: rect.width, height: rect.maxY - cut.maxY)
        let before = CGRect(x: rect.minX, y: cut.minY, width: cut.minX - rect.minX, height: cut.height)
        let after = CGRect(x: cut.maxX, y: cut.minY, width: rect.maxX - cut.maxX, height: cut.height)
        return [above, below, before, after].filter { $0.width > 0 && $0.height > 0 }
    }
}
