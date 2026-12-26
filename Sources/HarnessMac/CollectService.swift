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
        let read: () async throws -> RawNode = { AXReader(maxNodes: 8000, maxDepth: 80, timeBudget: 4, valueLimit: 20_000).read(container) }
        let start = try await Self.start(params, with: collector, read: read, up: { first in
            window.isSimulator
                ? await scrollSimulatorUp(from: first, window: window)
                : await scrollMacUp(from: first, container: container, window: window, app: app)
        }, aborted: context.shouldAbort)
        let outcome = try await collector.run(
            read: read,
            scroll: { last in
                window.isSimulator
                    ? await scrollSimulator(from: last, window: window)
                    : await scrollMac(from: last, container: container, window: window, app: app)
            },
            aborted: context.shouldAbort
        )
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

    /// Scrolls a Mac window's list up from its first item: to its top through its scroll bar, or
    /// in a web page by bringing the item into view, or, when that moves nothing, by a background
    /// wheel scroll of many times the list's height.
    static func scrollMacUp(from first: RawNode, container: AXUIElement, window: WindowService.Window, app: AppRef) async -> Collector.Up {
        if let element = first.element, let (area, isInPage) = scrollArea(around: element), !isInPage {
            guard let bar = AX.element(area, "AXVerticalScrollBar"), let position = AX.attribute(bar, "AXValue") as? Double else {
                let fits = AX.contentHeight(area).flatMap { height in AX.frame(area).map { height <= $0.height + 1 } }
                if fits == true { return .atTop }
                return await wheelUp(container: container, window: window, app: app) ? .asked : .cannot
            }
            if position <= 0.0005 { return .atTop }
            if AX.set(bar, "AXValue", NSNumber(value: 0)) == .success {
                try? await Task.sleep(for: .milliseconds(300))
                if let now = AX.attribute(bar, "AXValue") as? Double, now <= 0.0005 { return .atTop }
            }
            return await wheelUp(container: container, window: window, app: app) ? .asked : .cannot
        }
        if let element = first.element, let before = AX.frame(element), AX.scrollIntoView(element) == .success {
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(50))
                guard let after = AX.frame(element) else { return .asked }
                if abs(after.minY - before.minY) > 1 {
                    try? await Task.sleep(for: .milliseconds(200))
                    return .asked
                }
            }
        }
        return await wheelUp(container: container, window: window, app: app) ? .asked : .cannot
    }

    /// Turns the wheel up over the list in the background, far enough for hundreds of items; false
    /// when the window doesn't take that.
    private static func wheelUp(container: AXUIElement, window: WindowService.Window, app: AppRef) async -> Bool {
        guard let area = AX.frame(container)?.intersection(window.space.frame), !area.isNull, area.height > 1 else { return false }
        let center = CGPoint(x: area.midX, y: area.midY)
        guard BackgroundInput.routes(at: center, in: window) else { return false }
        let origin = CGPoint(x: window.space.frame.minX, y: window.space.frame.minY)
        guard await BackgroundClick.scroll(
            pid: app.pid, window: window.info.id, at: center, windowOrigin: origin, dx: 0, dy: max(area.height, 400) * 20, events: 12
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
        guard let area = AX.frame(container)?.intersection(window.space.frame), !area.isNull, area.height > 40 else { return false }
        let center = CGPoint(x: area.midX, y: area.midY)
        guard BackgroundInput.routes(at: center, in: window) else { return false }
        let origin = CGPoint(x: window.space.frame.minX, y: window.space.frame.minY)
        guard await BackgroundClick.scroll(pid: app.pid, window: window.info.id, at: center, windowOrigin: origin, dx: 0, dy: -area.height * 0.8) else {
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
