#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol

/// `collect` on desktop apps: every item of a list that shows only part of itself, gathered by
/// reading the window's tree and scrolling the list on, from its top, until nothing new appears. A
/// GTK list is scrolled by its scroll bar, any other by asking AT-SPI to bring an item to the top.
/// It never uses the real mouse.
extension LinuxDesktop {
    public static func collect(_ params: CollectMethod.Params, context: ActionContext) async throws -> CollectMethod.Result {
        try CollectService.check(params)
        let first = try await place(params.target)
        if (first.placed?.appID ?? "").hasPrefix(HarnessProduct.linuxAppID) {
            throw RPCError(code: RPCErrorCode.failed, message: "That's one of the harness's own windows, which agents can't scroll through.")
        }
        try await context.claim(WindowClaims.key(window: first.info.id), place: "\(first.ref.name)'s window “\(first.info.title)”")
        let memory = CollectMemory.key(owner: context.owner, place: "\(first.ref.pid)|\(first.info.id)", params: params)
        var collector = try await CollectService.collector(params, memory: memory)
        collector.patience = 2
        collector.countsRows = false
        let list = ScrollingList(toolkit: await toolkit(of: first))
        if list.toolkit == "gtk" { collector.idleLimit = 2 }
        var current = first
        var latest = RawNode(role: "AXGroup")
        var items: [String] = []
        var mover = ScrollingList.Mover.unknown
        let read: () async throws -> RawNode = {
            current = try await place(params.target)
            let start = try params.within.map { try path(for: $0, in: current) }
            latest = try await tree(of: current, from: start, limit: 8000, outOfView: true)
            items = Collector.items(in: latest, matching: params.item).compactMap { ($0.key?.base as? ATSPIKey)?.path }
            if let path = items.last ?? (params.within == nil ? nil : start) { mover = list.mover(of: path, in: current) }
            return latest
        }
        let down: (RawNode) async throws -> Bool = { item in
            guard items.isEmpty else { return await list.down(from: item, in: current) }
            return await list.pageDown(by: mover, over: latest, isPart: params.within != nil, in: current)
        }
        if params.within != nil {
            _ = try await read()
            for _ in 0..<40 where items.isEmpty && Date() < collector.deadline {
                if await context.shouldAbort() { break }
                guard try await down(latest) else { break }
                _ = try await read()
            }
        }
        let start = try await CollectService.start(
            params, with: collector, read: read, up: { _ in await list.up(from: items, in: current) }, down: down, aborted: context.shouldAbort
        )
        let outcome = try await collector.run(read: read, scroll: down, aborted: context.shouldAbort)
        await CollectMemory.shared.remember(memory, seen: collector.seen)
        let shaper = TreeShaper(window: current.frame, maxNodes: 1, maxDepth: 0, ref: registrar(current))
        var notices = current.notices
        if outcome.stop == .stuck {
            notices.append(Notice(
                kind: "listStuck",
                message: "\(current.ref.name)'s list didn't scroll on through accessibility (its toolkit can't, or its window isn't showing), so only the items in its tree were collected. If there are more, scroll the list with `scroll` and call again with --continue (continue=true)."
            ))
        }
        return CollectService.result(outcome, app: current.ref, window: current.info, ref: shaper.ref, start: start, notices: notices)
    }

    /// How the lists of an app made with `toolkit` are scrolled.
    struct ScrollingList {
        var toolkit: String

        /// What moves the list an item is in.
        enum Mover {
            case bar(ATSPIItem)
            case page(ATSPIItem)
            /// The tree has all of its items, scrolled away or not, or it has nothing to scroll.
            case whole
            case unknown
        }

        /// What moves the list the item at `path` is in. A GTK scroll pane shows a scroll bar when
        /// its content doesn't fit, and Qt's lists and tables keep every row in the tree.
        func mover(of path: String, in place: Place) -> Mover {
            switch LinuxLists.scroller(around: path, in: place.items) {
            case .page(let page): return .page(page)
            case .pane(_, let bar?) where toolkit == "gtk": return .bar(bar)
            case .pane, .none:
                if toolkit == "gtk" { return .whole }
                let parent = place.items.first { $0.path == path }.flatMap { item in place.items.first { $0.path == item.parent } }
                return toolkit == "qt" && parent?.states.contains(.managesDescendants) == true ? .whole : .unknown
            }
        }

        /// Scrolls the list that the last of the items at `paths` is in, which is the one scrolled
        /// on from there, up to its top. It isn't known to be at its top while items in another
        /// scroll pane aren't at theirs.
        func up(from paths: [String], in place: Place) async -> Collector.Up {
            guard let first = paths.first, let last = paths.last else { return .cannot }
            switch mover(of: last, in: place) {
            case .whole: return await areAtTop(others(than: nil, among: paths, in: place), in: place) ? .atTop : .cannot
            case .unknown: return await LinuxDesktop.bringToTop(first, in: place) ? .asked : .cannot
            case .page(let page): return await climb(from: first, to: last, page: page, in: place)
            case .bar(let bar):
                guard let reading = await LinuxDesktop.reading(bar, in: place) else { return .cannot }
                if reading.isAtTop { return await areAtTop(others(than: bar, among: paths, in: place), in: place) ? .atTop : .cannot }
                return await move(bar, from: reading.position, to: reading.low, of: last, in: place) ? .asked : .cannot
            }
        }

        /// The scroll bars of the items at `paths`, once each, without `bar`.
        private func others(than bar: ATSPIItem?, among paths: [String], in place: Place) -> [ATSPIItem] {
            let parents = Dictionary(place.items.map { ($0.path, $0.parent) }, uniquingKeysWith: { first, _ in first })
            var seen: Set<String> = [], bars: [ATSPIItem] = []
            for path in paths where seen.insert(parents[path] ?? path).inserted {
                guard case .bar(let other) = mover(of: path, in: place), other.path != bar?.path, !bars.contains(where: { $0.path == other.path }) else { continue }
                bars.append(other)
            }
            return bars
        }

        private func areAtTop(_ bars: [ATSPIItem], in place: Place) async -> Bool {
            for bar in bars where await LinuxDesktop.reading(bar, in: place)?.isAtTop != true { return false }
            return true
        }

        /// Scrolls on by a page while no item shows, `raw` being what was read: a GTK pane by its
        /// bar, a web page to what is most of a page further down, and a list by itself, when
        /// `isPart` says that `raw` is one, to where it shows. False when nothing moved.
        func pageDown(by mover: Mover, over raw: RawNode, isPart: Bool, in place: Place) async -> Bool {
            switch mover {
            case .whole, .unknown: return false
            case .bar(let bar):
                guard place.placed?.visible != false, let reading = await LinuxDesktop.reading(bar, in: place), !reading.isAtBottom,
                      await LinuxDesktop.set(bar, to: reading.next, in: place) else { return false }
                try? await Task.sleep(for: .milliseconds(300))
                return true
            case .page(let page):
                let target = if isPart {
                    (raw.key?.base as? ATSPIKey)?.path
                } else {
                    await LinuxDesktop.extents(of: page.path, in: place).flatMap { LinuxLists.next(in: raw, view: $0) }
                }
                guard let target else { return false }
                let before = await LinuxDesktop.extents(of: target, in: place)
                guard await LinuxDesktop.bringToTop(target, in: place) else { return false }
                return await LinuxDesktop.extents(of: target, in: place) != before
            }
        }

        /// Scrolls the list on from its last item in the tree; false when it can't be. At the end
        /// of the list it is left as it is, and the collector stops once nothing new comes.
        func down(from last: RawNode, in place: Place) async -> Bool {
            guard let path = (last.key?.base as? ATSPIKey)?.path else { return false }
            switch mover(of: path, in: place) {
            case .whole: return true
            case .page, .unknown: return await LinuxDesktop.bringToTop(path, in: place)
            case .bar(let bar):
                guard let reading = await LinuxDesktop.reading(bar, in: place) else { return false }
                return reading.isAtBottom ? true : await move(bar, from: reading.position, to: reading.next, of: path, in: place)
            }
        }

        /// Sets a scroll bar and waits for the rows of the list the item at `path` is in to be where
        /// they then belong. GTK 4 swaps the rows of a window that isn't drawn without placing them.
        private func move(_ bar: ATSPIItem, from start: Double, to position: Double, of path: String, in place: Place) async -> Bool {
            guard let list = LinuxLists.list(of: path, in: place.items),
                  case .pane(let pane, _) = LinuxLists.scroller(around: path, in: place.items),
                  let top = await LinuxDesktop.extents(of: pane.path, in: place)?.minY else { return false }
            let before = await ends(of: list.path, in: place)
            return await LinuxDesktop.move(bar, from: start, to: position, in: place) {
                let now = await ends(of: list.path, in: place)
                if now.contains(where: { LinuxLists.isUntold($0.frame) }) { return true }
                let listTop = await LinuxDesktop.extents(of: list.path, in: place)?.minY ?? top
                return now != before && LinuxLists.isPlaced(first: now.first?.frame, last: now.last?.frame, below: max(top, listTop))
            }
        }

        /// The first and last row of a list and where they are, asked of the app itself.
        private func ends(of list: String, in place: Place) async -> [End] {
            let children = try? await place.connection.call(place.app.bus, list, ATSPI.accessible, "GetChildren", timeout: ATSPI.timeout).first?.elements
            let paths = (children ?? []).compactMap { $0.fields?.last?.string }
            var ends: [End] = []
            for path in [paths.first, paths.last].compactMap(\.self) {
                ends.append(End(path: path, frame: await LinuxDesktop.extents(of: path, in: place)))
            }
            return ends
        }

        /// A row at one end of a list.
        private struct End: Equatable {
            var path: String
            var frame: CGRect?
        }

        /// Scrolls a list in a web page up by bringing to the top what stands right before its first
        /// item in what holds its items, so that the first shows below it, else what holds them, or
        /// the topmost element of the page when that is the page itself. When that moves nothing and
        /// the first item is above the ones in view, it is brought down into view, which makes a
        /// list that drops items make the ones before it.
        private func climb(from first: String, to last: String, page: ATSPIItem, in place: Place) async -> Collector.Up {
            guard let holder = LinuxLists.holder(of: first, last, in: place.items) else { return .cannot }
            let before = await LinuxDesktop.extents(of: first, in: place)
            var start = holder.path
            if let previous = await previous(to: first, at: before, in: holder, of: place) {
                start = previous
            } else if holder.path == page.path {
                start = await topmost(in: page, of: place) ?? first
            }
            let isAsked = await LinuxDesktop.bringToTop(start, in: place)
            guard await LinuxDesktop.extents(of: first, in: place) == before else { return .asked }
            if place.items.first(where: { $0.path == first })?.states.contains(.showing) == true { return isAsked ? .asked : .cannot }
            guard await LinuxDesktop.bringToTop(first, in: place) else { return .cannot }
            return await LinuxDesktop.extents(of: first, in: place) == before ? .cannot : .asked
        }

        /// The element nearest before the one at `path` in `holder` that has a place above `frame`,
        /// which one that stays put as the page scrolls doesn't once the list is scrolled.
        private func previous(to path: String, at frame: CGRect?, in holder: ATSPIItem, of place: Place) async -> String? {
            guard let frame else { return nil }
            for candidate in LinuxLists.leaves(before: path, in: holder.path, of: place.items).prefix(8) {
                guard let other = await LinuxDesktop.extents(of: candidate, in: place), !other.isEmpty else { continue }
                if other.maxY <= frame.minY + 1 { return candidate }
            }
            return nil
        }

        /// The highest of the first children of a page, so not one that stays put as it scrolls.
        private func topmost(in page: ATSPIItem, of place: Place) async -> String? {
            var highest: (path: String, top: CGFloat)?
            for path in (ATSPI.children(of: place.items)[page.path] ?? []).prefix(10) {
                guard let frame = await LinuxDesktop.extents(of: path, in: place), !frame.isEmpty else { continue }
                if highest.map({ frame.minY < $0.top }) ?? true { highest = (path, frame.minY) }
            }
            return highest?.path
        }
    }

    /// Sets a scroll bar and waits up to 1.5 s until `isDone`; false when that doesn't come, as in a
    /// window that isn't drawn because it isn't showing. The bar is then put back, so that the next
    /// try skips nothing.
    static func move(_ bar: ATSPIItem, from start: Double, to position: Double, in place: Place, until isDone: () async -> Bool) async -> Bool {
        guard place.placed?.visible != false, await set(bar, to: position, in: place) else { return false }
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(50))
            guard await isDone() else { continue }
            try? await Task.sleep(for: .milliseconds(100))
            return true
        }
        _ = await set(bar, to: start, in: place)
        return false
    }

    static func set(_ bar: ATSPIItem, to position: Double, in place: Place) async -> Bool {
        (try? await place.connection.call(
            place.app.bus, bar.path, "org.freedesktop.DBus.Properties", "Set",
            [.string(LinuxLists.value), .string("CurrentValue"), .variant(.double(position))], timeout: ATSPI.timeout
        )) != nil
    }

    /// Scrolls the GTK panes around the element at `path` by their vertical bars until it shows, the
    /// inner pane first; false when it doesn't then show, or the app doesn't say where it is, as GTK
    /// 3 doesn't of an element out of view.
    static func scrollPanes(toShow path: String, in place: Place) async -> Bool {
        guard await toolkit(of: place) == "gtk" else { return false }
        var current = path
        while case .pane(let pane, let bar) = LinuxLists.scroller(around: current, in: place.items) {
            current = pane.path
            guard let bar, let reading = await reading(bar, in: place), let view = await extents(of: bar.path, in: place) else { continue }
            guard let frame = await extents(of: path, in: place), !frame.isEmpty, !LinuxLists.isUntold(frame) else { return false }
            let position = reading.showing(frame, in: view)
            guard abs(position - reading.position) >= 1 else { continue }
            let isMoved = await move(bar, from: reading.position, to: position, in: place) {
                guard let now = await extents(of: path, in: place) else { return false }
                return abs(now.minY - (frame.minY - (position - reading.position))) <= 2
            }
            guard isMoved else { return false }
        }
        let area = await visibleArea(around: path, in: place)
        return await extents(of: path, in: place)?.visiblePart(in: area) != nil
    }

    /// The part of the window that the scroll panes around the element at `path` leave it.
    static func visibleArea(around path: String, in place: Place) async -> CGRect {
        var area = place.frame
        var current = path
        while case .pane(let pane, _) = LinuxLists.scroller(around: current, in: place.items) {
            current = pane.path
            if let view = await extents(of: pane.path, in: place), !LinuxLists.isUntold(view) { area = area.intersection(view) }
        }
        return area
    }

    /// Asks AT-SPI to scroll the element at `path` to the top of what shows it; false when it can't.
    static func bringToTop(_ path: String, in place: Place) async -> Bool {
        let done = try? await place.connection.call(
            place.app.bus, path, "org.a11y.atspi.Component", "ScrollTo", [.uint32(0)], timeout: ATSPI.timeout
        ).first?.bool
        guard done == true else { return false }
        try? await Task.sleep(for: .milliseconds(400))
        return true
    }
}
