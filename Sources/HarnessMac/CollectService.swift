import ApplicationServices
import CoreGraphics
import Foundation
import HarnessCore
import HarnessProtocol

extension CollectService {
    public static func collect(_ params: CollectMethod.Params, context: ActionContext = .unattended) async throws -> CollectMethod.Result {
        try check(params)
        if params.target.androidDevice != nil { return try await AndroidService.collect(params, context: context) }
        let (app, window) = try await TargetResolver.resolve(TargetResolver.target(params.target, holding: params.within))
        try OwnUI.refuse(app)
        try await context.claim(window, app: app)
        let treeNotice = try await Snapshotter.prepare(window, app: app)
        let container = try params.within.map { try Snapshotter.element(for: $0, app: app) } ?? window.content
        AX.setTimeout(container, seconds: window.isSimulator ? 8 : 2)
        let memory = CollectMemory.key(owner: context.owner, place: "\(app.pid)|\(window.info.id)", params: params)
        var collector = try await collector(params, memory: memory)
        collector.patience = window.isSimulator ? 6 : 2
        collector.keepsElements = !window.isSimulator
        if !window.isSimulator, params.item.role?.lowercased() == "row", let table = table(in: container) {
            let rows = TableRows(table: table)
            collector.idleLimit = 2
            let start: Start = params.continue == true ? .continued : await rows.toTop() ? .top : .stood
            let outcome = try await collector.run(read: { await rows.next() }, scroll: { await rows.moveOn(from: $0) }, aborted: context.shouldAbort)
            await CollectMemory.shared.remember(memory, seen: collector.seen)
            let shaper = TreeShaper(space: window.space, maxNodes: 1, maxDepth: 0, ref: Snapshotter.registrar(for: app))
            var result = result(outcome, app: app, window: window.info, ref: shaper.ref, start: start, notices: await Notices.collect(for: window.info) + [treeNotice].compactMap { $0 })
            result.columns = TableHeaders.columns(of: table)
            return result
        }
        collector.countsRows = false
        var shown: [RawNode] = []
        let read: () async throws -> RawNode = {
            let root = AXReader(maxNodes: 8000, maxDepth: 80, timeBudget: 4, valueLimit: 20_000).read(container)
            shown = Collector.items(in: root, matching: params.item)
            return root
        }
        let down: (RawNode) async throws -> Bool = { last in
            window.isSimulator
                ? await scrollSimulator(from: last, window: window)
                : await scrollMac(from: last, container: container, window: window, app: app)
        }
        let start = try await Self.start(params, with: collector, read: read, up: { first in
            window.isSimulator
                ? await scrollSimulatorUp(from: first, window: window)
                : await scrollMacUp(items: shown.isEmpty ? [first] : shown, container: container, window: window, app: app)
        }, down: down, aborted: context.shouldAbort)
        let outcome = try await collector.run(read: read, scroll: down, aborted: context.shouldAbort)
        await CollectMemory.shared.remember(memory, seen: collector.seen)
        let shaper = TreeShaper(space: window.space, maxNodes: 1, maxDepth: 0, ref: Snapshotter.registrar(for: app))
        var notices = await Notices.collect(for: window.info) + [treeNotice].compactMap { $0 }
        if !window.isSimulator, ["cell", "text"].contains(params.item.role?.lowercased() ?? ""), table(in: container) != nil {
            notices.append(Notice(
                kind: "tableItems",
                message: "These items are inside a table; `collect` with item row returns each row whole, its cells in order, and scrolls the table itself."
            ))
        }
        return result(outcome, app: app, window: window.info, ref: shaper.ref, start: start, notices: notices)
    }

    /// The scroll area nearest around `element`, and whether `element` is part of a web page inside
    /// it, whose lists may scroll by themselves.
    static func scrollArea(around element: AXUIElement) -> (area: AXUIElement, isInPage: Bool)? {
        var current = AX.element(element, "AXParent")
        var isInPage = false
        while let node = current, AX.role(node) != "AXWindow" {
            if AX.role(node) == "AXWebArea" { isInPage = true }
            if AX.role(node) == "AXScrollArea" { return (node, isInPage) }
            current = AX.element(node, "AXParent")
        }
        return nil
    }

    /// Which of the items at `holders`, what each is scrolled by in reading order, are scrolled by
    /// what scrolls the last one, which is what going on from the last item scrolls.
    static func scrolledWithLast<Holder>(_ holders: [Holder?], isSame: (Holder, Holder) -> Bool) -> [Int] {
        guard let last = holders.last, let last else { return Array(holders.indices) }
        return holders.indices.filter { index in holders[index].map { isSame($0, last) } ?? false }
    }

    /// Scrolls a Mac window's list up from the items in view: the list that the last of them is
    /// in, which is the one scrolled on from there, to its top through its scroll bar, or in a web
    /// page by bringing its first item into view, or, when that moves nothing, by a background
    /// wheel scroll of many times the list's height. It isn't known to be at its top while items
    /// in another scroll area than the last one's aren't at theirs.
    static func scrollMacUp(items: [RawNode], container: AXUIElement, window: WindowService.Window, app: AppRef) async -> Collector.Up {
        let elements = items.compactMap(\.element)
        guard let last = elements.last else { return .cannot }
        if let (area, isInPage) = scrollArea(around: last), !isInPage {
            var others: [AXUIElement] = []
            for other in elements.compactMap({ scrollArea(around: $0)?.area }) where !CFEqual(other, area) && !others.contains(where: { CFEqual($0, other) }) {
                others.append(other)
            }
            let areOthersAtTop = others.allSatisfy { other in
                AX.element(other, "AXVerticalScrollBar").flatMap { AX.attribute($0, "AXValue") as? Double }.map { $0 <= 0.0005 } ?? true
            }
            guard let bar = AX.element(area, "AXVerticalScrollBar"), let position = AX.attribute(bar, "AXValue") as? Double else {
                let fits = AX.contentHeight(area).flatMap { height in AX.frame(area).map { height <= $0.height + 1 } }
                if fits == true { return areOthersAtTop ? .atTop : .cannot }
                return await wheelUp(over: area, container: container, window: window, app: app) ? .asked : .cannot
            }
            if position <= 0.0005 { return areOthersAtTop ? .atTop : .cannot }
            if AX.set(bar, "AXValue", NSNumber(value: 0)) == .success {
                try? await Task.sleep(for: .milliseconds(300))
                if let now = AX.attribute(bar, "AXValue") as? Double, now <= 0.0005 { return areOthersAtTop ? .atTop : .cannot }
            }
            return await wheelUp(over: area, container: container, window: window, app: app) ? .asked : .cannot
        }
        let holders = elements.map { AX.element($0, "AXParent") }
        let own = scrolledWithLast(holders, isSame: { CFEqual($0, $1) })
        let first = elements[own.count > 1 ? own[0] : 0]
        if let before = AX.frame(first), AX.scrollIntoView(first) == .success {
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(50))
                guard let after = AX.frame(first) else { return .asked }
                if abs(after.minY - before.minY) > 1 {
                    try? await Task.sleep(for: .milliseconds(200))
                    return .asked
                }
            }
        }
        return await wheelUp(over: holders[elements.count - 1], container: container, window: window, app: app) ? .asked : .cannot
    }

    /// The point to turn the wheel over a list: in the middle of what shows of `list`, or of
    /// `container` when less than 40 points of that do.
    private static func wheelPoint(over list: AXUIElement?, container: AXUIElement, window: WindowService.Window) -> (point: CGPoint, height: CGFloat)? {
        let frames = [list, container].compactMap { $0.flatMap(AX.frame)?.intersection(window.space.frame) }.filter { !$0.isNull && $0.height > 40 }
        guard let shown = frames.first else { return nil }
        let point = CGPoint(x: shown.midX, y: shown.midY)
        return BackgroundInput.routes(at: point, in: window) ? (point, shown.height) : nil
    }

    /// Turns the wheel up over the list in the background, far enough for hundreds of items; false
    /// when the window doesn't take that.
    private static func wheelUp(over list: AXUIElement?, container: AXUIElement, window: WindowService.Window, app: AppRef) async -> Bool {
        guard let (point, height) = wheelPoint(over: list, container: container, window: window) else { return false }
        let origin = CGPoint(x: window.space.frame.minX, y: window.space.frame.minY)
        let distance = 20 * Double(max(height, 400))
        guard await BackgroundClick.scroll(
            pid: app.pid, window: window.info.id, at: point, windowOrigin: origin, dx: 0, dy: distance, events: 12
        ) else { return false }
        try? await Task.sleep(for: .milliseconds(500))
        return true
    }

    /// Pages a simulator's list up from its first item; it is at its top once it has no page above.
    static func scrollSimulatorUp(from first: RawNode, window: WindowService.Window) async -> Collector.Up {
        let scroller = first.element.flatMap { SimulatorInput.scroller(from: $0, direction: .up, screen: window.content) }
            ?? SimulatorInput.mainScroller(in: window.content, direction: .up)
        guard scroller != nil else { return .atTop }
        guard await SimulatorInput.scrollPages(from: first.element, direction: .up, pages: 1, window: window) > 0 else { return .cannot }
        try? await Task.sleep(for: .milliseconds(600))
        return .asked
    }

    /// Scrolls a Mac window's list on from its last item: brings the item into view through
    /// accessibility, or, when that moves nothing, a background wheel scroll of most of the list's
    /// height. False when neither could move it.
    static func scrollMac(from last: RawNode, container: AXUIElement, window: WindowService.Window, app: AppRef) async -> Bool {
        if let element = last.element, let before = AX.frame(element), AX.scrollIntoView(element) == .success {
            try? await Task.sleep(for: .milliseconds(500))
            guard let after = AX.frame(element) else { return true }
            if abs(after.minY - before.minY) > 1 { return true }
        }
        let own = last.element.flatMap { element in scrollArea(around: element).flatMap { $0.isInPage ? AX.element(element, "AXParent") : $0.area } }
        guard let (point, height) = wheelPoint(over: own, container: container, window: window) else { return false }
        let origin = CGPoint(x: window.space.frame.minX, y: window.space.frame.minY)
        guard await BackgroundClick.scroll(pid: app.pid, window: window.info.id, at: point, windowOrigin: origin, dx: 0, dy: -height * 0.8) else {
            return false
        }
        try? await Task.sleep(for: .milliseconds(500))
        return true
    }

    /// The table or outline `container` is or holds, the one with the most rows when there are several.
    static func table(in container: AXUIElement) -> AXUIElement? {
        if let table = TableHeaders.table(at: container) { return table }
        let outline = AXReader(maxNodes: 3000, maxDepth: 40, timeBudget: 2, rowsOutOfView: .skip).read(container)
        return TableText.table(in: outline)?.element
    }

    /// Pages a simulator's list down from its last item.
    static func scrollSimulator(from last: RawNode, window: WindowService.Window) async -> Bool {
        let moved = await SimulatorInput.scrollPages(from: last.element, direction: .down, pages: 1, window: window)
        try? await Task.sleep(for: .milliseconds(600))
        return moved > 0
    }
}
