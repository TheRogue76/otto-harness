import ApplicationServices
import CoreGraphics
import Foundation
import HarnessCore
import HarnessProtocol

extension ReadService {
    public static func read(_ params: ReadMethod.Params) async throws -> ReadMethod.Result {
        if params.target.androidDevice != nil { return try await AndroidService.read(params) }
        if params.element?.ocr == true {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Text found by OCR has no element to read; find ocr <text> gives points to click.")
        }
        let (app, window) = try await TargetResolver.resolve(TargetResolver.target(params.target, holding: params.element?.ref))
        let treeNotice = try await Snapshotter.prepare(window, app: app)
        var element = window.content
        var visible: CGRect?
        if let selector = params.element, !selector.isEmpty {
            let resolved = if window.isSimulator, selector.ref == nil {
                try await SimulatorScrolling.reveal(selector, window: window, app: app, deadline: Date().addingTimeInterval(SimulatorScrolling.budget))
            } else {
                try await ElementResolver.resolve(selector, window: window, app: app, allowFocused: false, purpose: .reading)
            }
            element = resolved.element
            visible = resolved.visible
        }
        if params.page == true {
            guard params.element?.isEmpty ?? true else {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "Read a page or an element, not both; an element's ref already says where to read.")
            }
            let outline = AXReader(maxNodes: 8000, maxDepth: 80, timeBudget: 2).read(window.content)
            guard let page = ElementSearch.page(in: outline), let pageElement = page.element else {
                throw RPCError(code: RPCErrorCode.notFound, message: "\(app.name)'s window \(window.info.id) “\(window.info.title)” has no web page to read; read the window instead.")
            }
            element = pageElement
        }
        AX.setTimeout(element, seconds: window.isSimulator ? 8 : 2)
        let tableElement = TableHeaders.table(at: element)
        let rows: AXReader.RowsOutOfView = params.visible == true || tableElement != nil ? .skip : .last
        let raw = AXReader(maxNodes: 8000, maxDepth: 80, timeBudget: 5, valueLimit: limit, rowsOutOfView: rows).read(element)
        var shaper = TreeShaper(space: window.space, maxNodes: 1, maxDepth: 0, ref: Snapshotter.registrar(for: app))
        shaper.links = true
        var notices = await Notices.collect(for: window.info) + [treeNotice].compactMap { $0 }
        var table: ReadMethod.Table?
        if let tableElement {
            let pager = TableRows(table: tableElement)
            let read = params.visible == true
                ? (rows: await pager.next().children, total: AX.elements(tableElement, "AXRows").count)
                : await pager.all(until: Date().addingTimeInterval(20))
            let spans = TableHeaders.spans(of: tableElement)
            let content = TableText.content(of: read.rows, columns: TableHeaders.columns(of: tableElement), spans: spans, total: read.total)
            table = content
            let incomplete = read.rows.filter { !TableText.isComplete($0, columns: pager.columns) }.count
            notices += TableText.notices(for: content, visibleOnly: params.visible == true, incomplete: incomplete)
        } else {
            notices += [partialList(raw, element: element, window: window), params.visible == true ? TableText.rowsOutOfViewNotice(in: raw) : nil].compactMap { $0 }
        }
        var outcome = result(raw, node: shaper.makeNode(raw, visible: visible), app: app, window: window.info, ref: shaper.ref, notices: notices)
        if let table {
            outcome.table = table
            outcome.text = table.rows.map { $0.joined(separator: " | ") }.joined(separator: "\n")
        }
        return outcome
    }

    /// Whether `node` is what scrolls on a simulator's screen, where everything in a scroll view offers
    /// to page it: it holds several elements and isn't a control.
    static func isScrollerOnSimulator(_ node: RawNode) -> Bool {
        let containers: Set<String> = ["AXGroup", "AXScrollArea", "AXList", "AXTable", "AXOutline", "AXCollectionView"]
        return containers.contains(node.role) && node.children.count > 1
    }

    /// The notice that `raw`, read from `element`, is only part of a list. A scroll area of the
    /// Mac's own says how high its content is, its unmade items included; on a simulator, whose
    /// screen lists only what shows, one that can still page up or down has more.
    static func partialList(_ raw: RawNode, element: AXUIElement, window: WindowService.Window) -> Notice? {
        func scroller(_ node: RawNode) -> ListHint.Scroller? {
            if window.isSimulator {
                let pages = [SimulatorInput.Direction.up, .down].contains { node.actions.contains($0.action) }
                return pages && isScrollerOnSimulator(node) ? .hidesMore(true) : nil
            }
            guard node.role == "AXScrollArea", let area = node.element else { return nil }
            if let height = AX.contentHeight(area) { return .content(height: height) }
            guard AX.element(area, "AXVerticalScrollBar") != nil, let visible = AX.frame(area)?.height else { return nil }
            return .scrolls(visible: visible)
        }
        var around: RawNode?
        var current = AX.element(element, "AXParent")
        while around == nil, let node = current, !CFEqual(node, window.element) {
            let isScroller = window.isSimulator
                ? !AX.actions(node).filter { [SimulatorInput.Direction.up.action, SimulatorInput.Direction.down.action].contains($0) }.isEmpty
                : AX.role(node) == "AXScrollArea"
            if isScroller {
                around = AXReader(maxNodes: 1, maxDepth: 0, timeBudget: 0.5).read(node)
                around?.children = AX.children(node).map(AX.role).filter { $0 != "AXScrollBar" }.map { RawNode(role: $0) }
            }
            current = AX.element(node, "AXParent")
        }
        return ListHint.notice(for: raw, around: around, scroller: scroller)
    }
}
