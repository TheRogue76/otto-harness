#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol
import Synchronization

extension LinuxDesktop {
    /// A scroll that names no element: what of the window it is meant for, where the mouse goes for it, and what shows
    /// whether it moved.
    struct WindowScroll {
        /// What came of it.
        enum Outcome: Equatable {
            case moved
            /// Nothing moved, since nothing more comes that way.
            case atEnd
            /// Nothing moved, though there is more.
            case taken
            /// It can't be told.
            case unknown
        }

        /// An element of the area that isn't in a box of its own.
        struct Part: Equatable {
            var path: String
            var frame: CGRect
            var words: String
        }

        var way: ScrollArea.Way
        var area: ScrollArea
        var boxes: [CGRect]
        /// Where the mouse goes, and where it goes when nothing moved.
        var points: [CGPoint]
        /// The scroll bar that says how far a pane is scrolled.
        var bar: ATSPIItem?
        var parts: [Part]
        /// Elements from all over the area, in view or not, whose places tell whether there is more of it.
        var samples: [String] = []
        var place: Place

        /// Where a page was last asked to have its content. For up to a second Chrome says of a page that has scrolled where it was
        /// before.
        struct Asked {
            var target: CGPoint
            var way: ScrollArea.Way
            var at: ContinuousClock.Instant

            static let lasts: Duration = .milliseconds(1500)

            /// Where to have the content go that is said to be at `origin`: on from where `last` asked for it when that was
            /// just now, the same way, and further along.
            static func target(from origin: CGPoint, by way: ScrollArea.Way, after last: Asked?, now: ContinuousClock.Instant) -> CGPoint {
                var from = origin
                if let last, now - last.at < lasts, last.way.isUpright == way.isUpright, (last.way.distance > 0) == (way.distance > 0) {
                    let ahead = way.isUpright ? last.target.y - origin.y : last.target.x - origin.x
                    if ahead != 0, (ahead > 0) == (way.distance > 0) { from = last.target }
                }
                return CGPoint(x: from.x + way.dx, y: from.y + way.dy)
            }
        }

        private static let asked = Mutex<[String: Asked]>([:])

        /// How many parts are looked at, over and over.
        private static let probes = 6
        /// How long what is scrolled gets to begin to move.
        static let patience: Duration = .milliseconds(400)

        /// The parts looked at, from all over the area.
        var probed: [Part] {
            guard bar == nil, area.isInPage else { return [] }
            let step = max(1, parts.count / Self.probes)
            return Array(stride(from: 0, to: parts.count, by: step).map { parts[$0] }.prefix(Self.probes))
        }

        func standing() async -> ScrollArea.Standing {
            if let bar { return .init(position: way.isUpright ? await reading(bar, in: place)?.position : nil) }
            return .init(frames: await frames(of: probed.map(\.path), in: place))
        }

        /// What came of a scroll that was sent when things stood as in `start`.
        func outcome(from start: ScrollArea.Standing) async -> Outcome {
            let deadline = ContinuousClock.now + Self.patience
            while true {
                let moved = await standing().hasMoved(since: start, along: way)
                if moved == true { return .moved }
                guard ContinuousClock.now < deadline else {
                    guard moved == false, await isAsItWas() else { return .unknown }
                    guard area.scrolls(way) == false || area.isAtEnd(way) == true else { return area.scrolls(way) == true ? .taken : .unknown }
                    return await hasMore() ? .taken : .atEnd
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }

        /// Whether elements of the area lie further along the way than what shows of it.
        private func hasMore() async -> Bool {
            guard !samples.isEmpty else { return false }
            return area.isPassed(by: Array(await frames(of: samples, in: place).values), along: way)
        }

        /// Whether the area shows what it showed outside its boxes; one that changed by itself says nothing of the scroll.
        private func isAsItWas() async -> Bool {
            guard bar == nil else { return true }
            var now = place
            guard let items = try? await ATSPI.items(of: place.app.bus, on: place.connection) else { return false }
            now.items = items
            guard let tree = try? await tree(of: now, limit: 4000) else { return false }
            return Self.parts(of: area, outside: boxes, in: tree) == parts
        }

        /// The elements without children in `area` that show in none of `boxes`.
        static func parts(of area: ScrollArea, outside boxes: [CGRect], in tree: RawNode) -> [Part] {
            var parts: [Part] = []
            func visit(_ node: RawNode, isInside: Bool) {
                let path = (node.key?.base as? ATSPIKey)?.path
                let isInside = isInside || path == area.path
                if isInside, node.children.isEmpty, let path, let frame = node.frame, let part = frame.visiblePart(in: area.visible),
                   !boxes.contains(where: { $0.contains(CGPoint(x: part.midX, y: part.midY)) }) {
                    parts.append(Part(path: path, frame: frame, words: "\(node.role) \(node.label ?? "") \(node.value ?? "")"))
                }
                node.children.forEach { visit($0, isInside: isInside) }
            }
            visit(tree, isInside: false)
            return parts
        }

        /// Sends it with `input`, whose units `units` are, to one point and then to another when nothing moved there.
        func send(with input: AgentInput, units: (dx: Double, dy: Double), screen: (CGPoint) -> CGPoint) async throws -> (outcome: Outcome, point: CGPoint) {
            var last = (outcome: Outcome.unknown, point: points[0])
            for point in points {
                try await input.move(to: screen(point))
                let start = await standing()
                try await input.scroll(dx: units.dx, dy: units.dy)
                last = (await outcome(from: start), point)
                if last.outcome != .taken { break }
            }
            return last
        }

        /// Whether the app can do it without the mouse.
        var needsNoMouse: Bool { bar != nil ? way.isUpright : !area.movers(way).isEmpty && !probed.isEmpty }

        /// Has the app do it itself: a pane through its scroll bar, a page by where its longest part is to be. Calls
        /// `willSend` once it is known how. Nil when it didn't.
        func sendWithoutMouse(willSend: () -> Void) async -> Outcome? {
            let start = await standing()
            if let bar {
                guard let now = await reading(bar, in: place) else { return nil }
                willSend()
                guard await set(bar, to: min(now.high, max(now.low, now.position - way.dy)), in: place) else { return nil }
            } else {
                guard let mover = await mover(),
                      let box = await box(of: mover, bus: place.app.bus, coordinates: WindowPlaces.window, on: place.connection) else { return nil }
                willSend()
                let key = "\(place.app.bus) \(mover)", now = ContinuousClock.now
                let target = Asked.target(from: box.origin, by: way, after: Self.asked.withLock { $0[key] }, now: now)
                let to = [DBusValue.uint32(WindowPlaces.window), .int32(Int32(bounded: target.x)), .int32(Int32(bounded: target.y))]
                let done = try? await place.connection.call(
                    place.app.bus, mover, "org.a11y.atspi.Component", "ScrollToPoint", to, timeout: ATSPI.timeout
                ).first?.bool
                guard done == true else { return nil }
                Self.asked.withLock { asked in
                    asked = asked.filter { now - $0.value.at < Asked.lasts }
                    asked[key] = Asked(target: target, way: way, at: now)
                }
            }
            let outcome = await outcome(from: start)
            return outcome == .taken ? nil : outcome
        }

        /// The child to move a page by: not a box that scrolls by itself, which an app takes for the thing to scroll.
        private func mover() async -> String? {
            let children = ATSPI.children(of: place.items), items = Dictionary(place.items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
            let sizes = ScrollArea.sizes(children)
            for mover in area.movers(way) {
                if mover.isWhole { return mover.path }
                guard let outer = await extents(of: mover.path, in: place) else { continue }
                let inner = await frames(of: ScrollArea.ends(of: (children[mover.path] ?? []).compactMap { items[$0] }, sizes: sizes), in: place)
                if ScrollArea(path: mover.path, isInPage: true, frame: outer, visible: outer, content: inner.values.reduce(outer) { $0.union($1) }).scrolls(way) != true { return mover.path }
            }
            return nil
        }

        /// What the user is told when nothing moved; nil otherwise.
        func notice(_ outcome: Outcome) -> Notice? {
            switch outcome {
            case .moved, .unknown: nil
            case .atEnd where area.scrolls(way) == false: Notice(kind: ScrollNotice.atEnd, message: "Nothing moved: all of it shows already.")
            case .atEnd: Notice(kind: ScrollNotice.atEnd, message: "Nothing moved: it is \(edge) already.")
            case .taken: Notice(kind: ScrollNotice.nothingMoved, message: "Nothing moved: something under the mouse may have kept the scroll to itself.")
            }
        }

        private var edge: String {
            switch (way.isUpright, way.distance > 0) {
            case (true, true): "at the top"
            case (true, false): "at the end"
            case (false, true): "all the way left"
            case (false, false): "all the way right"
            }
        }
    }

    /// The scroll of a window that `params` asks for, when `node` is the window and its tree shows what scrolls; nil otherwise.
    /// The mouse goes to a part that is on a screen of `compositor`'s.
    static func windowScroll(_ params: PointerMethod.Params, on node: RawNode?, in place: Place, tree: RawNode, on compositor: (any Compositor)? = nil) async -> WindowScroll? {
        guard params.action == .scroll, params.modifiers.isEmpty, params.dx != 0 || params.dy != 0,
              let key = node?.key?.base as? ATSPIKey, key.path == place.window.path else { return nil }
        let way = ScrollArea.Way(dx: params.dx, dy: params.dy)
        let map = await scrollMap(of: tree, in: place)
        guard let area = map.main(along: way) else { return nil }
        let boxes = map.boxes(in: area, along: way)
        var reach = area.visible
        if let origin = place.placed?.frame.origin, let scene = try? await compositor?.scene(),
           let part = scene.part(onScreen: reach.offsetBy(dx: origin.x, dy: origin.y)) { reach = part.offsetBy(dx: -origin.x, dy: -origin.y) }
        return WindowScroll(
            way: way, area: area, boxes: boxes, points: ScrollArea.points(in: reach, avoiding: boxes),
            bar: area.isInPage ? nil : LinuxLists.verticalBar(of: area.path, in: place.items),
            parts: WindowScroll.parts(of: area, outside: boxes, in: tree),
            samples: area.isInPage ? ScrollArea.samples(of: area.path, outside: map.inner(than: area, along: way), in: place.items) : [], place: place
        )
    }

    /// What scrolls in a window, asking its app only for the places that `tree` doesn't have.
    private static func scrollMap(of tree: RawNode, in place: Place) async -> ScrollArea.Map {
        let (containers, controls) = ScrollArea.candidates(in: tree, items: place.items)
        var frames: [String: CGRect] = [:]
        func note(_ node: RawNode) {
            if let path = (node.key?.base as? ATSPIKey)?.path { frames[path] = node.frame }
            node.children.forEach(note)
        }
        note(tree)
        let unknown = Set(containers.flatMap(\.ends)).filter { frames[$0] == nil }
        frames.merge(await self.frames(of: Array(unknown), in: place)) { first, _ in first }
        var areas: [ScrollArea] = []
        for container in containers {
            let bar = container.isInPage ? nil : LinuxLists.verticalBar(of: container.path, in: place.items)
            let reading: LinuxLists.Bar? = if let bar { await reading(bar, in: place) } else { nil }
            if let area = container.area(frames, bar: reading) { areas.append(area) }
        }
        return ScrollArea.Map(areas: areas, controls: controls)
    }

    /// Where the elements at `paths` are now, without those that are gone.
    static func frames(of paths: [String], in place: Place) async -> [String: CGRect] {
        await withTaskGroup(of: (String, CGRect?).self) { group in
            for path in paths { group.addTask { (path, await extents(of: path, in: place)) } }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    /// Scrolls the window without the mouse while the user holds keys that would get into what it sends; nil when they hold
    /// none, or its app can't do it.
    static func scrollPastHeldKeys(_ params: PointerMethod.Params, context: ActionContext) async throws -> ActionResult? {
        guard params.action == .scroll, params.modifiers.isEmpty, let selector = params.element, !selector.isEmpty, !context.isDryRun,
              let compositor = await Compositors.current(), await compositor.holdsModifiers() else { return nil }
        let place = try await place(params.target)
        let before = try await tree(of: place, limit: 4000)
        guard let node = try? await resolve(selector, in: place, tree: before),
              let scroll = await windowScroll(params, on: node, in: place, tree: before), scroll.needsNoMouse else { return nil }
        try await claim(place, context: context)
        try await context.ask(before: asked(params, on: node, in: place))
        let changes = await watch(place)
        guard let outcome = await scroll.sendWithoutMouse(willSend: { beginWait(context.early?.wait, in: place) }) else { return nil }
        let shaper = TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place))
        let name = ActionService.describe(shaper.makeNode(node, visible: node.frame))
        var result = ActionResult(
            app: place.ref, window: place.info, element: shaper.makeNode(node, visible: node.frame),
            performed: "scrolled \(name) by \(Int(bounded: params.dx)),\(Int(bounded: params.dy))", via: "at-spi", notices: place.notices
        )
        note(outcome, of: scroll, in: &result)
        let isCompared = await settle(
            &result, before: before, place: place, changes: changes, context: context, early: context.early, acted: node.key?.base as? ATSPIKey
        ) != nil
        judge(&result, step: .pointer(.scroll), compared: isCompared)
        note(outcome, of: scroll, in: &result)
        return result
    }

    /// Puts what came of a scroll in its result, once before it settles, for the first reply, and once after it is judged.
    static func note(_ outcome: WindowScroll.Outcome, of scroll: WindowScroll, in result: inout ActionResult) {
        if outcome == .moved { (result.effect, result.suggestion) = ("confirmed", nil) }
        guard let notice = scroll.notice(outcome) else { return }
        (result.effect, result.suggestion) = ("noChange", nil)
        if !result.notices.contains(notice) { result.notices.append(notice) }
    }
}
