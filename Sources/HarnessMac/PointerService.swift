import AppKit
import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

extension PointerService {
    /// Runs a pointer action on a Mac window or simulator, or on an Android device. With
    /// `context.early`, a click, double-click, scroll or drag within its window on a Mac window
    /// answers after the first read of its settle and sends what the rest of the wait adds; the
    /// verdict on its effect, and the background route's notices, come with the result. The
    /// rest answer once, when they end (see `answersEarly`).
    public static func pointer(_ params: PointerMethod.Params, context: ActionContext) async throws -> ActionResult {
        if params.target.androidDevice != nil { return try await AndroidService.pointer(params, context: context) }
        var params = params
        params.hold = min(params.hold, longestGesture)
        params.duration = min(params.duration, longestGesture)
        let flags = try modifierFlags(params.modifiers)
        var located = try await Settle.lookingAgain(in: params.target, context: context) { try await locate(params, context: context) }
        if params.action == .click, let choosing = choosesFromMenu(params, target: located.target, window: located.window) {
            return try await ActionService.act(choosing, context: context)
        }
        let step = asked(params, node: located.target.node, app: located.app)
        if try await context.ask(before: step) {
            located = try await locate(params, context: context.answered)
            guard asked(params, node: located.target.node, app: located.app) == step else { throw ActionContext.outdated(step) }
        }
        let (app, window, drop, treeNotice, dropNotice) = (located.app, located.window, located.drop, located.treeNotice, located.dropNotice)
        var (before, dropBefore, target) = (located.before, located.dropBefore, located.target)
        let early = answersEarly(params.action, dropsElsewhere: drop != nil, onSimulator: window.isSimulator) ? context.early : nil
        if window.isSimulator, params.action == .scroll,
           let paged = await scrollSimulatorPages(params, target: target, window: window, app: app, before: before) {
            return paged
        }
        let dropWindow = drop?.window ?? window
        var destination: Placement?
        if params.action == .drag {
            destination = try await place(params.to, point: params.toPoint, window: dropWindow, app: drop?.app ?? app, role: "drag destination")
        }
        let what = describe(target, window: window)
        let elsewhere = drop.map { " in " + $0.window.info.name(besides: app) } ?? ""
        let performed: String
        switch params.action {
        case .click: performed = "clicked \(what)"
        case .doubleClick: performed = "double-clicked \(what)"
        case .rightClick: performed = "right-clicked \(what)"
        case .hover: performed = "hovered over \(what)"
        case .scroll: performed = "scrolled \(what) by \(Int(bounded: params.dx)),\(Int(bounded: params.dy))"
        case .drag: performed = "dragged \(what) to \(destination.map { describe($0, window: dropWindow) } ?? "?")\(elsewhere)"
        case .longPress: performed = "long-pressed \(what)"
        case .swipe: performed = "swiped \(what) by \(Int(bounded: params.dx)),\(Int(bounded: params.dy))"
        }

        var backgroundNotice: Notice?
        if drop == nil {
            backgroundNotice = BackgroundInput.turnedOffNotice(for: params, at: target.point, in: window)
            if let gesture = BackgroundInput.route(for: params, at: target.point, in: window), let point = target.point {
                backgroundNotice = BackgroundInput.skipNotice(gesture, element: target.element, at: point, app: app)
            }
        }
        if drop == nil, backgroundNotice == nil, let gesture = BackgroundInput.route(for: params, at: target.point, in: window),
           let point = target.point {
            var turn: (token: UUID, notice: Notice?)?
            if case .click(_, .right) = gesture {
                if await AppControl.frontmostPID() != app.pid { try await UserActivity.guardFocusChange(for: app.name) }
                turn = try await context.takeTurn()
            }
            var result = ActionResult(
                app: app, window: window.info, element: target.node, performed: performed, via: gesture.via,
                notices: [treeNotice, turn?.notice ?? nil].compactMap { $0 }, screenPoint: Point(x: point.x, y: point.y)
            )
            let outcome = await BackgroundInput.attempt(gesture, app: app, window: window, at: point, before: before, early: early, result: &result)
            if let turn { await context.endTurn(turn.token, holdingMenuOf: outcome == .effect ? app.pid : nil) }
            if BackgroundInput.stands(outcome) {
                ActionEffect.judge(&result, step: .pointer(params.action), checked: true)
                return result
            }
            backgroundNotice = BackgroundInput.fallbackNotice(gesture, outcome: outcome)
        }

        let frame = window.space.frame
        await RealInputHooks.shared.willAct?(target.point ?? CGPoint(x: frame.midX, y: frame.midY), performed, context.owner, context.ownerName)
        let session = try await RealInputSession.begin(app: app, window: window, context: context, keyboard: false, drop: drop)
        if session.waited {
            before = Settle.Capture.take(window: window, app: app)
            dropBefore = drop.map { Settle.Capture.take(window: $0.window, app: $0.app) }
        }
        let changes = await ActionService.watchChanges(for: early, window: window, app: app)
        let focusBefore: Settle.FocusBefore? = early == nil ? nil : Settle.FocusBefore(app: app)
        let point: CGPoint
        do {
            target = try await bringOnScreen(target, session: session, window: window)
            point = target.point ?? CGPoint(x: frame.midX, y: frame.midY)
            switch params.action {
            case .click: try await session.click(at: point, flags: flags)
            case .doubleClick: try await session.click(at: point, count: 2, flags: flags)
            case .rightClick: try await session.click(at: point, button: .right, flags: flags)
            case .hover: try await session.hover(at: point, dwell: max(params.hold, 0.3))
            case .scroll where window.isSimulator:
                let end = CGPoint(x: point.x + params.dx / window.space.scale, y: point.y + params.dy / window.space.scale)
                try await session.drag(from: point, to: end, hold: 0.05, duration: max(0.25, min(params.duration, 0.6)))
            case .scroll: try await session.scroll(at: point, dx: params.dx, dy: params.dy)
            case .longPress: try await session.press(at: point, hold: max(params.hold, 0.8), flags: flags)
            case .swipe:
                let end = CGPoint(x: point.x + params.dx / window.space.scale, y: point.y + params.dy / window.space.scale)
                try await session.drag(from: point, to: end, hold: 0.05, duration: max(0.15, min(params.duration, 1)), flags: flags)
            case .drag:
                guard let placed = destination else { throw RPCError(code: RPCErrorCode.invalidParams, message: "drag needs a destination") }
                let end = try await bringOnScreen(placed, session: session, window: dropWindow, drop: drop)
                try await session.drag(from: point, to: end.point ?? point, hold: params.hold, duration: params.duration, flags: flags, drop: drop)
            }
        } catch {
            await session.end()
            await session.finish()
            throw error
        }
        await session.end(restoreCursor: params.action != .hover)

        var result = ActionResult(
            app: app, window: window.info, element: target.node, performed: performed, via: "real input",
            notices: [treeNotice, dropNotice].compactMap { $0 } + session.notices, screenPoint: Point(x: point.x, y: point.y),
            destination: drop.map { ActionResult.Destination(window: $0.window.info) }
        )
        if let backgroundNotice { result.notices.insert(backgroundNotice, at: 0) }
        if params.action == .hover {
            result.notices.append(Notice(kind: "cursor", message: "The cursor stays over the target so tooltips and hover states remain visible."))
        }
        let isOnText = target.node.map { BackgroundInput.textInputRoles.contains($0.role) } ?? false
        let acted = early == nil ? nil : target.element.flatMap { element in target.node.map { Settle.Acted(element: element, before: $0) } }
        await Settle.finish(
            &result, before: before, window: window, app: app, changes: changes, early: early, focusBefore: focusBefore, acted: acted,
            focus: isOnText ? .effect : .mention
        )
        if let drop, let dropBefore {
            await settleDrop(&result, drop: drop, before: dropBefore)
        }
        if params.action == .rightClick {
            let seen = Set(result.changes.map(\.node.ref))
            result.changes += contextMenuItems(app: app, window: window).filter { !seen.contains($0.node.ref) }
        }
        ActionEffect.judge(&result, step: .pointer(params.action), checked: true)
        early?.conclude(result)
        if let notice = await session.finish(
            keepFront: params.action == .hover || params.action == .rightClick, holdOpenMenu: params.action == .rightClick,
            handingOn: early?.wait.isCutForRealInput == true
        ) {
            result.notices.append(notice)
        }
        return result
    }

    /// What a pointer action found before it acts.
    struct Located {
        var app: AppRef
        var window: WindowService.Window
        /// The other window a drag ends in.
        var drop: DropTarget?
        /// The windows as they were before the action.
        var before: Settle.Capture
        var dropBefore: Settle.Capture?
        var target: Placement
        var treeNotice: Notice?
        var dropNotice: Notice?
    }

    /// Finds the app, the windows and the place a pointer action names, claims the windows and
    /// reads them before anything is done to them; an error when one isn't there.
    static func locate(_ params: PointerMethod.Params, context: ActionContext) async throws -> Located {
        let (app, window) = try await TargetResolver.resolve(TargetResolver.target(params.target, holding: params.element?.ref))
        try OwnUI.refuse(app)
        let drop = try await params.action == .drag ? dropTarget(params.toTarget, from: app, window: window) : nil
        try await context.claim(window, app: app)
        if let drop { try await context.claim(drop.window, app: drop.app) }
        let treeNotice = try await Snapshotter.prepare(window, app: app)
        var dropNotice: Notice?
        if let drop { dropNotice = try await Snapshotter.prepare(drop.window, app: drop.app) }
        let windowRead = ElementResolver.sharedRead(for: params.element, window: window)
        let before = Settle.Capture.take(window: window, app: app, from: windowRead)
        let dropBefore = drop.map { Settle.Capture.take(window: $0.window, app: $0.app) }
        var start = params.point
        if window.isSimulator, params.action == .scroll || params.action == .swipe, start == nil, params.element == nil {
            start = Point(x: (window.space.size.width / 2).rounded(), y: (window.space.size.height / 2).rounded())
        }
        var target = try await place(params.element, point: start, window: window, app: app, role: "target", read: windowRead)
        if params.action == .scroll, !window.isSimulator, let element = target.element, AX.role(element) == "AXWindow" {
            let isUpright = abs(params.dy) >= abs(params.dx)
            let raw: RawNode = windowRead ?? ElementResolver.read(window)
            if let point = ScrollPlace(raw, isUpright: isUpright).point { target.point = point }
        }
        return Located(
            app: app, window: window, drop: drop, before: before, dropBefore: dropBefore, target: target, treeNotice: treeNotice,
            dropNotice: dropNotice
        )
    }

    /// The step a pointer action is, for asking the user before it.
    static func asked(_ params: PointerMethod.Params, node: UINode?, app: AppRef) -> AskedStep {
        let label = node?.label ?? ""
        let action: AskedStep.Action = switch params.action {
        case .click, .doubleClick, .longPress: .press
        case .drag: .other("Drag \(label.isEmpty ? "something" : "“\(label)”") in \(app.name)?")
        case .hover, .scroll, .rightClick, .swipe: .look
        }
        return AskedStep(action, label: label, name: node.map(ActionService.describe) ?? "", app: app)
    }

    /// The press that a plain click on an item of an open menu is done as: a click in the window the
    /// menu is over would only close it. Nil for a click with the real mouse or with modifiers, on
    /// an item of a menu a web page draws, `isInPage`, and on anything else.
    static func choosesFromMenu(
        _ params: PointerMethod.Params, target: Placement, window: WindowService.Window, isInPage: (AXUIElement) -> Bool = isInPage
    ) -> ActMethod.Params? {
        guard !window.isSimulator, params.real != true, params.modifiers.isEmpty, target.node?.role == "AXMenuItem",
              let item = target.node?.ref, let element = target.element, !isInPage(element) else { return nil }
        return ActMethod.Params(target: params.target, element: ElementSelector(ref: item), action: .press)
    }

    /// Whether `element` is in a web page.
    static func isInPage(_ element: AXUIElement) -> Bool {
        var current: AXUIElement? = element
        for _ in 0..<100 {
            guard let node = current else { return false }
            let role = AX.role(node)
            if role == "AXWebArea" { return true }
            if role == "AXWindow" || role == "AXApplication" { return false }
            current = AX.element(node, "AXParent")
        }
        return false
    }

    /// Most seconds a gesture holds or moves.
    static let longestGesture: Double = 600

    /// Whether a pointer action answers before its window has settled: a click, double-click or
    /// scroll, or a drag that ends in the window it starts in, on a Mac window. A right-click
    /// answers once, with its context menu's items; so do a drag into another window, a hover, a
    /// long-press, a swipe, and anything on a simulator.
    static func answersEarly(_ action: PointerAction, dropsElsewhere: Bool, onSimulator: Bool) -> Bool {
        guard !onSimulator else { return false }
        switch action {
        case .click, .doubleClick, .scroll: return true
        case .drag: return !dropsElsewhere
        case .rightClick, .hover, .longPress, .swipe: return false
        }
    }

    /// The window a drag ends in when `target` names one other than the window it starts in, or
    /// nil when it ends where it starts. Refuses a drag between a Mac window and a simulator or
    /// Android device, or from one device to another.
    static func dropTarget(_ target: Target?, from app: AppRef, window: WindowService.Window) async throws -> DropTarget? {
        guard let target else { return nil }
        if target.androidDevice != nil {
            throw RPCError(code: RPCErrorCode.invalidParams, message: androidCrossing)
        }
        let (dropApp, dropWindow) = try await TargetResolver.resolve(target)
        if let refusal = crossingRefusal(from: window.info, to: dropWindow.info) {
            throw RPCError(code: RPCErrorCode.invalidParams, message: refusal)
        }
        guard !window.isSimulator, dropApp.pid != app.pid || dropWindow.info.id != window.info.id else { return nil }
        return DropTarget(app: dropApp, window: dropWindow)
    }

    /// Waits for the window a drag ended in to settle and adds what changed there to `result`.
    static func settleDrop(_ result: inout ActionResult, drop: DropTarget, before: Settle.Capture) async {
        var there = ActionResult(app: drop.app, window: drop.window.info, element: nil, performed: result.performed, via: result.via)
        await Settle.finish(&there, before: before, window: drop.window, app: drop.app, subject: "The window the drag ended in")
        result.destination = ActionResult.Destination(window: drop.window.info, changes: there.changes, moreChanges: there.moreChanges)
        result.settledMilliseconds += there.settledMilliseconds
        let seen = result.notices
        result.notices += there.notices.filter { !seen.contains($0) }
    }

    /// Scrolls a simulator screen by whole pages through accessibility, when the target or the
    /// screen's main list can. Returns nil when it can't, so the caller swipes instead.
    static func scrollSimulatorPages(
        _ params: PointerMethod.Params, target: Placement, window: WindowService.Window, app: AppRef, before: Settle.Capture
    ) async -> ActionResult? {
        let vertical = abs(params.dy) >= abs(params.dx)
        let amount = vertical ? params.dy : params.dx
        guard amount != 0 else { return nil }
        let direction: SimulatorInput.Direction = vertical ? (amount < 0 ? .down : .up) : (amount < 0 ? .right : .left)
        let page = max(1, (vertical ? window.space.size.height : window.space.size.width) * 0.8)
        let pages = max(1, Int(bounded: (abs(amount) / page).rounded()))
        let moved = await SimulatorInput.scrollPages(from: target.element, direction: direction, pages: pages, window: window)
        guard moved > 0 else { return nil }
        var result = ActionResult(
            app: app, window: window.info, element: target.node,
            performed: "scrolled \(direction.rawValue) \(moved) page\(moved == 1 ? "" : "s")", via: "AX"
        )
        await Settle.finish(&result, before: before, window: window, app: app)
        return result
    }

    /// Where a pointer action lands: a global point, or the element still to bring on screen.
    struct Placement {
        var point: CGPoint?
        var node: UINode?
        var element: AXUIElement?
    }

    /// An element's on-screen center (scrolling it into view through AX if it can), or a
    /// window-relative point, as a global point; `read`, a read of the window from
    /// `ElementResolver.sharedRead`, is searched in place of a new one.
    static func place(
        _ selector: ElementSelector?, point: Point?, window: WindowService.Window, app: AppRef, role: String, read: RawNode? = nil
    ) async throws -> Placement {
        if let selector, selector.ocr == true {
            return try await placeByText(selector, window: window, app: app)
        }
        if let selector, !selector.isEmpty {
            let deadline = Date().addingTimeInterval(SimulatorScrolling.budget)
            var target = window.isSimulator && selector.ref == nil
                ? try await SimulatorScrolling.reveal(selector, window: window, app: app, deadline: deadline)
                : try await ElementResolver.resolve(selector, window: window, app: app, allowFocused: false, read: read)
            if window.isSimulator, !SimulatorInput.inReach(target.visible, window: window),
               await SimulatorInput.scrollIntoView(target.element, window: window, deadline: deadline) {
                target = ElementResolver.single(target.element, clip: window.space.frame)
            } else if onScreen(target.visible) == nil, AX.scrollIntoView(target.element) == .success {
                target = ElementResolver.single(target.element, clip: window.space.frame)
            }
            let shaper = TreeShaper(space: window.space, maxNodes: 1, maxDepth: 0, ref: Snapshotter.registrar(for: app))
            let node = shaper.makeNode(target.raw, visible: target.visible)
            let visible = onScreen(target.visible)
            return Placement(point: visible.map { CGPoint(x: $0.midX, y: $0.midY) }, node: node, element: target.element)
        }
        if let point {
            let size = window.space.size
            guard window.space.contains(point) else {
                let area = window.isSimulator ? "the simulator's screen" : "the window"
                let hint = role == "drag destination" && !window.isSimulator
                    ? " To end the drag in another window or app, write in <window or app> after the second element." : ""
                throw RPCError(code: RPCErrorCode.invalidParams, message: "(\(Int(bounded: point.x)), \(Int(bounded: point.y))) is outside \(area) (\(Int(bounded: size.width))x\(Int(bounded: size.height))).\(hint)")
            }
            return Placement(point: window.space.global(point))
        }
        throw RPCError(code: RPCErrorCode.invalidParams, message: "Give the \(role) as a ref, a label in double quotes, an identifier, or a point x,y.")
    }

    /// Where text recognition finds the selector's text, preferring a line that is exactly that text.
    static func placeByText(_ selector: ElementSelector, window: WindowService.Window, app: AppRef) async throws -> Placement {
        guard let text = selector.text, !text.isEmpty else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "OCR needs the text to look for.")
        }
        let found = try await OCRService.find(text, exact: selector.exact, in: window, app: app)
        let exact = found.filter { $0.line.compare(text, options: .caseInsensitive) == .orderedSame }
        let candidates = exact.isEmpty ? found : exact
        guard let first = candidates.first else {
            throw RPCError(code: RPCErrorCode.notFound, message: "Text recognition didn't find “\(text)” in the window.")
        }
        guard candidates.count == 1 else {
            let places = candidates.prefix(8).map { "“\($0.line)” @\(Int(bounded: $0.frame.midX)),\(Int(bounded: $0.frame.midY))" }.joined(separator: "; ")
            throw RPCError(code: RPCErrorCode.failed, message: "“\(text)” appears \(candidates.count) times: \(places). Click one by its point, or be more specific.")
        }
        return Placement(
            point: window.space.global(Point(x: first.frame.midX, y: first.frame.midY)),
            node: OCRService.node(first, index: 1)
        )
    }

    /// The placement with its element scrolled on screen by the real wheel, for apps whose scroll
    /// areas can't be scrolled through AX (SwiftUI forms). `drop` is set when `window` is the
    /// other window a drag ends in.
    static func bringOnScreen(
        _ placement: Placement, session: RealInputSession, window: WindowService.Window, drop: DropTarget? = nil
    ) async throws -> Placement {
        guard let element = placement.element else { return placement }
        var updated = placement
        if window.isSimulator {
            let refreshed = ElementResolver.single(element, clip: window.space.frame)
            guard let visible = refreshed.visible else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(placement.node.map(ActionService.describe) ?? "The element") isn't on the simulator's screen; use scroll-to first.")
            }
            updated.point = CGPoint(x: visible.midX, y: visible.midY)
            return updated
        }
        for attempt in 0...3 {
            let refreshed = ElementResolver.single(element, clip: window.space.frame)
            if let visible = onScreen(refreshed.visible) {
                updated.point = CGPoint(x: visible.midX, y: visible.midY)
                return updated
            }
            guard attempt < 3, try await wheelScroll(element, session: session, window: window, drop: drop) else { break }
            try await Task.sleep(for: .milliseconds(300))
        }
        let name = placement.node.map(ActionService.describe) ?? "The element"
        throw RPCError(
            code: RPCErrorCode.failed,
            message: "\(name) isn't on screen (scrolled out of view, or past the edge of the display), and scrolling didn't bring it into view; move the window or scroll first."
        )
    }

    /// Scrolls the innermost scroll area whose viewport the element is outside of, starting from
    /// the element and working outward. Returns false when no scroll area keeps it out of view.
    static func wheelScroll(
        _ element: AXUIElement, session: RealInputSession, window: WindowService.Window, drop: DropTarget? = nil
    ) async throws -> Bool {
        guard let turn = ScrollIntoView.turn(for: element, window: window.space.frame) else { return false }
        try await session.scroll(at: turn.point, dx: turn.dx, dy: turn.dy, drop: drop)
        return true
    }

    static func describe(_ placement: Placement, window: WindowService.Window) -> String {
        if let node = placement.node { return ActionService.describe(node) }
        guard let point = placement.point else { return "?" }
        let local = window.space.local(point)
        return "point (\(Int(bounded: local.x)), \(Int(bounded: local.y)))"
    }

    /// The part of `rect` on a display, or nil when none of it is.
    static func onScreen(_ rect: CGRect?) -> CGRect? {
        guard let rect else { return nil }
        return NSScreen.screens.lazy
            .map { rect.intersection(RealInputSession.cgFrame(of: $0)) }
            .first { !$0.isNull && $0.width >= 1 && $0.height >= 1 }
    }

    static func modifierFlags(_ names: [String]) throws -> CGEventFlags {
        KeyCombo.flags(for: try KeyChord.modifiers(named: names))
    }

    /// The open context menu's items, as added changes with refs.
    /// A context menu an app shows inside its window instead of as its own element, as Chrome does
    /// beside the page: the first `AXMenu` within the window's first 400 elements, not looking
    /// inside web pages.
    static func menuInside(_ window: AXUIElement) -> AXUIElement? {
        var queue = AX.children(window)
        var looked = 0
        while !queue.isEmpty, looked < 400 {
            let element = queue.removeFirst()
            looked += 1
            let role = AX.role(element)
            if role == "AXMenu" { return element }
            if role != "AXWebArea" { queue += AX.children(element) }
        }
        return nil
    }

    static func contextMenuItems(app: AppRef, window: WindowService.Window) -> [UIChange] {
        let appElement = AX.application(app.pid)
        let menus = AX.children(appElement).filter { AX.role($0) == "AXMenu" }
        guard let menu = menus.last ?? menuInside(window.element) else { return [] }
        let raw = AXReader(maxNodes: 200, maxDepth: 3, timeBudget: 1).read(menu)
        let shaper = TreeShaper(space: window.space, maxNodes: 1, maxDepth: 0, ref: Snapshotter.registrar(for: app))
        return TreeShaper.visibleMenuItems(raw.children).filter { $0.role == "AXMenuItem" }.map { item in
            UIChange(kind: "added", node: shaper.makeNode(item, visible: nil))
        }
    }
}
