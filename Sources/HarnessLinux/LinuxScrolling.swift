#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol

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
        var place: Place

        /// How many parts are looked at, over and over.
        private static let probes = 6
        /// How long what is scrolled gets to begin to move.
        static let patience: Duration = .milliseconds(400)

        /// Where things are, to compare with where they are later.
        struct Standing {
            var position: Double?
            var frames: [String: CGRect] = [:]
        }

        /// The parts looked at, from all over the area.
        var probed: [Part] {
            guard bar == nil, area.isInPage else { return [] }
            let step = max(1, parts.count / Self.probes)
            return Array(stride(from: 0, to: parts.count, by: step).map { parts[$0] }.prefix(Self.probes))
        }

        func standing() async -> Standing {
            if let bar, way.isUpright { return Standing(position: await reading(bar, in: place)?.position) }
            return Standing(frames: await frames(of: probed.map(\.path), in: place))
        }

        /// Whether what is there `now` has moved the way that was asked since `start`; nil when something else changed or
        /// nothing says.
        func hasMoved(from start: Standing, to now: Standing) -> Bool? {
            if bar != nil {
                guard way.isUpright, let before = start.position, let after = now.position else { return nil }
                return (before - after).magnitude < 0.5 ? false : (before - after > 0) == (way.distance > 0) ? true : nil
            }
            guard !start.frames.isEmpty, now.frames.count == start.frames.count else { return nil }
            let shifts = start.frames.compactMap { path, frame in now.frames[path].map { way.limits($0).low - way.limits(frame).low } }
            if shifts.contains(where: { $0.magnitude >= 1 && ($0 > 0) == (way.distance > 0) }) { return true }
            return shifts.allSatisfy { $0.magnitude < 1 } ? false : nil
        }

        /// What came of a scroll that was sent when things stood as in `start`.
        func outcome(from start: Standing) async -> Outcome {
            let deadline = ContinuousClock.now + Self.patience
            while true {
                let moved = hasMoved(from: start, to: await standing())
                if moved == true { return .moved }
                guard ContinuousClock.now < deadline else {
                    guard moved == false, await isAsItWas() else { return .unknown }
                    return area.scrolls(way) == false || area.isAtEnd(way) == true ? .atEnd : area.scrolls(way) == true ? .taken : .unknown
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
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
        var needsNoMouse: Bool { bar != nil ? way.isUpright : !probed.isEmpty }

        /// Has the app do it itself: a pane through its scroll bar, a page by where one of its elements is to be. Nil when it
        /// didn't.
        func sendWithoutMouse() async -> Outcome? {
            let start = await standing()
            if let bar {
                guard let now = await reading(bar, in: place),
                      await set(bar, to: min(now.high, max(now.low, now.position - way.dy)), in: place) else { return nil }
            } else {
                guard let part = probed.min(by: { distanceToMiddle($0) < distanceToMiddle($1) }),
                      let box = await box(of: part.path, bus: place.app.bus, coordinates: WindowPlaces.window, on: place.connection) else { return nil }
                let to = [DBusValue.uint32(WindowPlaces.window), .int32(Int32(bounded: box.minX + way.dx)), .int32(Int32(bounded: box.minY + way.dy))]
                let done = try? await place.connection.call(
                    place.app.bus, part.path, "org.a11y.atspi.Component", "ScrollToPoint", to, timeout: ATSPI.timeout
                ).first?.bool
                guard done == true else { return nil }
            }
            let outcome = await outcome(from: start)
            return outcome == .taken ? nil : outcome
        }

        private func distanceToMiddle(_ part: Part) -> Double { hypot(part.frame.midX - area.visible.midX, part.frame.midY - area.visible.midY) }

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
    static func windowScroll(_ params: PointerMethod.Params, on node: RawNode?, in place: Place, tree: RawNode) async -> WindowScroll? {
        guard params.action == .scroll, params.modifiers.isEmpty, params.dx != 0 || params.dy != 0,
              let key = node?.key?.base as? ATSPIKey, key.path == place.window.path else { return nil }
        let way = ScrollArea.Way(dx: params.dx, dy: params.dy)
        let map = await scrollMap(of: tree, in: place)
        guard let area = map.main(along: way) else { return nil }
        let boxes = map.boxes(in: area, along: way)
        return WindowScroll(
            way: way, area: area, boxes: boxes, points: ScrollArea.points(in: area.visible, avoiding: boxes),
            bar: area.isInPage ? nil : LinuxLists.verticalBar(of: area.path, in: place.items),
            parts: WindowScroll.parts(of: area, outside: boxes, in: tree), place: place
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
        beginWait(context.early?.wait, in: place)
        guard let outcome = await scroll.sendWithoutMouse() else { return nil }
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
