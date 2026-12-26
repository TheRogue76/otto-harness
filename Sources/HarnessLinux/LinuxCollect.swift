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
        var items: [RawNode] = []
        let read: () async throws -> RawNode = {
            current = try await place(params.target)
            let start = try params.within.map { try path(for: $0, in: current) }
            let tree = try await tree(of: current, from: start, limit: 8000, outOfView: true)
            items = Collector.items(in: tree, matching: params.item)
            return tree
        }
        let start = try await CollectService.start(
            params, with: collector, read: read, up: { await list.up(from: $0, to: items.last ?? $0, in: current) }, aborted: context.shouldAbort
        )
        let outcome = try await collector.run(read: read, scroll: { await list.down(from: $0, in: current) }, aborted: context.shouldAbort)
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

        /// Scrolls the list whose items in the tree go from `first` to `last` up to its top.
        func up(from first: RawNode, to last: RawNode, in place: Place) async -> Collector.Up {
            guard let path = (first.key?.base as? ATSPIKey)?.path, let end = (last.key?.base as? ATSPIKey)?.path else { return .cannot }
            switch mover(of: path, in: place) {
            case .whole: return .atTop
            case .unknown: return await LinuxDesktop.bringToTop(path, in: place) ? .asked : .cannot
            case .page(let page):
                return await climb(from: path, to: end, page: page, in: place)
            case .bar(let bar):
                guard let reading = await LinuxDesktop.reading(bar, in: place) else { return .cannot }
                if reading.isAtTop { return .atTop }
                return await move(bar, from: reading.position, to: reading.low, of: path, in: place) ? .asked : .cannot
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

        /// Sets a scroll bar and waits up to 1.5 s for the rows of the list the item at `path` is in
        /// to be where they then belong; false when they don't come there, as in a window that isn't
        /// drawn because it isn't showing, where GTK 4 swaps rows without placing them. The bar is
        /// then put back, so that the next try skips none.
        private func move(_ bar: ATSPIItem, from start: Double, to position: Double, of path: String, in place: Place) async -> Bool {
            guard place.placed?.visible != false, let list = LinuxLists.list(of: path, in: place.items),
                  case .pane(let pane, _) = LinuxLists.scroller(around: path, in: place.items) else { return false }
            let before = await ends(of: list.path, in: place)
            guard let top = await LinuxDesktop.extents(of: pane.path, in: place)?.minY, await set(bar, to: position, in: place) else { return false }
            for _ in 0..<30 {
                try? await Task.sleep(for: .milliseconds(50))
                let now = await ends(of: list.path, in: place)
                let isDrawn = now != before && LinuxLists.isPlaced(first: now.first?.frame, last: now.last?.frame, below: top)
                guard isDrawn || now.contains(where: { LinuxLists.isUntold($0.frame) }) else { continue }
                try? await Task.sleep(for: .milliseconds(100))
                return true
            }
            _ = await set(bar, to: start, in: place)
            return false
        }

        private func set(_ bar: ATSPIItem, to position: Double, in place: Place) async -> Bool {
            (try? await place.connection.call(
                place.app.bus, bar.path, "org.freedesktop.DBus.Properties", "Set",
                [.string(LinuxLists.value), .string("CurrentValue"), .variant(.double(position))], timeout: ATSPI.timeout
            )) != nil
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

        /// Scrolls a list in a web page up by bringing what holds its items to the top, or the
        /// topmost element of the page when that is the page itself. When that moves nothing and
        /// the first item is above the ones in view, it is brought down into view, which makes a
        /// list that drops items make the ones before it.
        private func climb(from first: String, to last: String, page: ATSPIItem, in place: Place) async -> Collector.Up {
            guard let holder = LinuxLists.holder(of: first, last, in: place.items) else { return .cannot }
            let start = holder.path == page.path ? await topmost(in: page, of: place) ?? first : holder.path
            let before = await LinuxDesktop.extents(of: first, in: place)
            let isAsked = await LinuxDesktop.bringToTop(start, in: place)
            guard await LinuxDesktop.extents(of: first, in: place) == before else { return .asked }
            if place.items.first(where: { $0.path == first })?.states.contains(.showing) == true { return isAsked ? .asked : .cannot }
            guard await LinuxDesktop.bringToTop(first, in: place) else { return .cannot }
            return await LinuxDesktop.extents(of: first, in: place) == before ? .cannot : .asked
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
