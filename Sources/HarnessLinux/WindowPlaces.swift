#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessDBus

/// How the places an app gives its elements become places in its window as the compositor shows
/// it, which is what screenshots show and clicks are measured from.
struct WindowPlaces: Sendable, Equatable {
    /// AT-SPI's coordinates that start at the window, and at the screen.
    static let window: UInt32 = 1
    static let screen: UInt32 = 0

    static let asGiven = WindowPlaces()

    /// Where the window's top-left corner is in the coordinates the app gives.
    var origin = CGPoint.zero
    /// The AT-SPI coordinates asked for.
    var coordinates = window
    /// Whether menus give places in surfaces of their own, which nothing says the place of.
    var menusAreApart = false

    /// A box as the app gives it, put in the window; one without a size or a place stays as it is.
    func place(_ box: CGRect, isApart: Bool = false) -> CGRect {
        guard !isApart, origin != .zero, box.size.width >= 0, box.size.height >= 0,
              box.minX > CGFloat(Int32.min), box.minY > CGFloat(Int32.min) else { return box }
        return box.offsetBy(dx: -origin.x, dy: -origin.y)
    }

    /// The elements among `paths` whose places are in a menu's surface, not the window's.
    func apart(_ paths: some Sequence<String>, in items: [ATSPIItem]) -> Set<String> {
        guard menusAreApart else { return [] }
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        return Set(paths.filter { Self.isInMenu($0, in: byPath) })
    }

    /// Whether the element at `path` is a menu that has opened from something else than a menu
    /// bar, or is inside a menu.
    static func isInMenu(_ path: String, in items: [String: ATSPIItem]) -> Bool {
        var current = items[path]
        var isElement = true
        for _ in 0..<500 {
            guard let item = current else { return false }
            let parent = items[item.parent]
            if menus.contains(item.role), !isElement || parent?.role != menuBar { return true }
            isElement = false
            current = parent
        }
        return false
    }

    /// AT-SPI roles of menus and pop-up menus.
    private static let menus: Set<UInt32> = [33, 41]
    private static let menuBar: UInt32 = 34

    /// Whether two sizes are the same but for rounding.
    static func isSame(_ first: CGSize, _ second: CGSize) -> Bool {
        abs(first.width - second.width) <= 1 && abs(first.height - second.height) <= 1
    }

    /// Where the window starts in its app's coordinates, from the app's `box` for it: the box's own
    /// corner when it is as large as the window's `frame`, or the frame's place in the window's
    /// whole `surface` when it is as large as that; nil when it is neither.
    static func origin(box: CGRect, frame: CGRect, surface: CGRect?) -> CGPoint? {
        if isSame(box.size, frame.size) { return box.origin }
        guard let surface, isSame(box.size, surface.size) else { return nil }
        return CGPoint(x: box.minX + (frame.minX - surface.minX).rounded(), y: box.minY + (frame.minY - surface.minY).rounded())
    }

    /// Where the window starts in its app's coordinates, from the `boxes` of elements with the same
    /// parent inside the window's own `box`: the corner of the one that is as large as the window,
    /// or of those that fill it from side to side and together are; nil when none are.
    static func origin(filling size: CGSize, boxes: [CGRect], in box: CGRect) -> CGPoint? {
        let wide = boxes.filter { !$0.isEmpty && box.contains($0) && abs($0.width - size.width) <= 1 }
        if let whole = wide.first(where: { isSame($0.size, size) }) { return whole.origin }
        guard let first = wide.first else { return nil }
        let all = wide.dropFirst().reduce(first) { $0.union($1) }
        return isSame(all.size, size) ? all.origin : nil
    }

    /// Where a Chromium window starts, from the `boxes` of elements with the same parent inside the
    /// window's own `box`: the corner of the one all it draws is in, which has the same border on
    /// both sides and, for the shadow, no less below than above. That is still right when Chrome
    /// has drawn itself smaller than the window, as it does after full screen in Sway.
    static func origin(insideBorderOf box: CGRect, boxes: [CGRect]) -> CGPoint? {
        boxes.first { inner in
            let side = inner.minX - box.minX, above = inner.minY - box.minY
            return !inner.isEmpty && side > 0 && box.maxX - inner.maxX == side && above > 0 && box.maxY - inner.maxY >= above
                && inner.width * 2 > box.width && inner.height * 2 > box.height
        }?.origin
    }

    /// Where a window starts in the coordinates of its contents, when Qt draws a title bar round
    /// them that isn't in their `box`: Qt draws the same border on both sides and below, and the
    /// title bar above; nil when the sizes don't fit that.
    static func origin(belowTitleBarOf size: CGSize, contents box: CGRect) -> CGPoint? {
        let side = ((size.width - box.width) / 2).rounded(.down)
        let title = size.height - box.height - side
        guard side >= 0, title > 2 * side else { return nil }
        return CGPoint(x: box.minX - side, y: box.minY - title)
    }
}

extension LinuxDesktop {
    /// How the places in a window are to be read, from the app's `box` for it and where the
    /// compositor shows it; as given when nothing says where the window starts in them.
    static func places(
        in window: ATSPIItem, box: CGRect?, placed: CompositorWindow?, items: [ATSPIItem], bus: String, on connection: DBusConnection
    ) async -> WindowPlaces {
        guard let box, !box.isEmpty else { return .asGiven }
        let frame = placed?.frame ?? box
        let known = WindowPlaces.origin(box: box, frame: frame, surface: placed?.surface)
        if known == .zero { return .asGiven }
        let toolkit = await toolkit(on: bus, connection)
        var found = known
        if found == nil {
            found = if toolkit == "Qt" {
                placed?.outer == nil ? WindowPlaces.origin(belowTitleBarOf: frame.size, contents: box) : nil
            } else {
                await origin(filling: frame.size, in: window, box: box, isChromium: toolkit == "Chromium", items: items, bus: bus, on: connection)
            }
        }
        guard let origin = found, origin != .zero else { return .asGiven }
        guard toolkit == "gtk", let onScreen = await Self.box(of: window.path, bus: bus, coordinates: WindowPlaces.screen, on: connection),
              onScreen.size == box.size else {
            return WindowPlaces(origin: origin)
        }
        return WindowPlaces(
            origin: CGPoint(x: origin.x - box.minX + onScreen.minX, y: origin.y - box.minY + onScreen.minY),
            coordinates: WindowPlaces.screen, menusAreApart: true
        )
    }

    /// Where the window starts among the elements near the top of its tree, looking through those
    /// as large as the window's own `box`; for Chromium also where the border it leaves ends.
    private static func origin(
        filling size: CGSize, in window: ATSPIItem, box: CGRect, isChromium: Bool, items: [ATSPIItem], bus: String, on connection: DBusConnection
    ) async -> CGPoint? {
        guard box.width >= size.width, box.height >= size.height else { return nil }
        let children = ATSPI.children(of: items)
        var parents = [window.path]
        var insideBorder: CGPoint?
        for _ in 0..<4 {
            var next: [String] = []
            for parent in parents.prefix(4) {
                let paths = Array((children[parent] ?? []).prefix(40))
                let boxes = await boxes(of: paths, bus: bus, on: connection)
                let listed = paths.compactMap { boxes[$0] }
                if let found = WindowPlaces.origin(filling: size, boxes: listed, in: box) { return found }
                if isChromium, insideBorder == nil { insideBorder = WindowPlaces.origin(insideBorderOf: box, boxes: listed) }
                next += paths.filter { boxes[$0] == box }
            }
            parents = next
        }
        return insideBorder
    }

    private static func boxes(of paths: [String], bus: String, on connection: DBusConnection) async -> [String: CGRect] {
        await withTaskGroup(of: (String, CGRect?).self) { group in
            for path in paths { group.addTask { (path, await box(of: path, bus: bus, on: connection)) } }
            var boxes: [String: CGRect] = [:]
            for await (path, box) in group { boxes[path] = box }
            return boxes
        }
    }

    /// An element's box in the coordinates its app gives; nil when it doesn't say.
    static func box(
        of path: String, bus: String, coordinates: UInt32 = WindowPlaces.window, on connection: DBusConnection
    ) async -> CGRect? {
        if let pid = UnlistedWindows.pid(of: bus) { return await UnlistedWindows.box(of: path, pid: pid) }
        let box = try? await connection.call(
            bus, path, "org.a11y.atspi.Component", "GetExtents", [.uint32(coordinates)], timeout: ATSPI.timeout
        ).first?.fields?.compactMap(\.int)
        return box.flatMap { $0.count == 4 ? CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) : nil }
    }

    /// The toolkit the app on `bus` says it is made with; GTK 4 writes it in capitals and GTK 3
    /// doesn't.
    static func toolkit(on bus: String, _ connection: DBusConnection) async -> String {
        let name = try? await connection.property(bus, ATSPI.root, "org.a11y.atspi.Application", "ToolkitName", timeout: ATSPI.timeout)
        return name?.string ?? ""
    }
}
