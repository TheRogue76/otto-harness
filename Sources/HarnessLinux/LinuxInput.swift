#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessProtocol
import HarnessWayland

/// Real input on Linux desktop apps: the pointer actions, keys and typed text, through the
/// compositor's virtual devices. They move the user's real pointer and type into the focused
/// window, so they take a turn with the input, bring the window forward, and are refused to
/// agents working in the background only.
extension LinuxDesktop {
    public static func pointer(_ params: PointerMethod.Params, context: ActionContext) async throws -> ActionResult {
        let mayChoose = mayChooseFromMenu(params)
        let refusal = PolicyEnforcer.backgroundOnly("step needs the real mouse, which it doesn't use")
        if context.backgroundOnly, !mayChoose { throw refusal }
        if params.action == .drag, params.toTarget != nil {
            throw RPCError(code: RPCErrorCode.failed, message: "Dragging into another window isn't supported on Linux yet.")
        }
        if let done = try await scrollPastHeldKeys(params, context: context) { return done }
        func locate() async throws -> PointerTarget {
            var known: (place: Place, tree: RawNode, node: RawNode)?
            if mayChoose, let selector = params.element {
                let place = try await self.place(params.target)
                if !context.backgroundOnly { try await claim(place, context: context) }
                let tree = try await tree(of: place, limit: 4000)
                let node = try await resolve(selector, in: place, tree: tree)
                if await isChoice(node, in: place) { return PointerTarget.choice(registrar(place)(node)) }
                if context.backgroundOnly { throw refusal }
                known = (place, tree, node)
            }
            let (compositor, place) = try await placedWindow(params.target, needs: params.action.rawValue, known: known?.place)
            if known == nil { try await claim(place, context: context) }
            let before = if let known { known.tree } else { try await tree(of: place, limit: 4000) }
            if context.isDryRun, params.element?.ocr == true, !(await LinuxPermissions.canCaptureUnasked(compositor)) {
                try await context.ask(before: asked(params, on: nil, in: place))
            }
            let aim = if let known { try self.aim(at: known.node) } else { try await self.aim(params.element, or: params.point, in: place, tree: before) }
            let drop = params.action == .drag ? try await self.aim(params.to, or: params.toPoint, in: place, tree: before) : nil
            return PointerTarget.mouse((compositor, place, before, aim, drop))
        }
        let located = try await onceKeysAreUp(context: context, needsInput: { if case .mouse = $0 { true } else { false } }) {
            try await lookingAgain(in: params.target, context: context, locate)
        }
        let mouse: MouseTarget
        switch located {
        case .choice(let ref):
            return try await act(ActMethod.Params(target: params.target, element: ElementSelector(ref: ref), action: .press), context: context)
        case .mouse(let found):
            mouse = found
        }
        let (compositor, place, before, aim, drop) = mouse
        let isOnto = switch aim {
        case .element(let node): node
        case .point(let point): control(at: point, in: before)
        }
        try await context.ask(before: asked(params, on: isOnto, in: place))
        var (start, node) = try await point(aim, in: place)
        let scroll = await windowScroll(params, on: node, in: place, tree: before, on: compositor)
        var outcome = WindowScroll.Outcome.unknown
        if let scroll { start = scroll.points[0] }
        let shaper = TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place))
        let name = node.map { ActionService.describe(shaper.makeNode($0, visible: $0.frame)) } ?? "the point \(Int(bounded: start.x)),\(Int(bounded: start.y))"
        var end: CGPoint?
        if let drop {
            end = try await point(drop, in: place).point
            if let node, params.to != nil {
                guard let moved = await pointInView(of: node, in: place) else {
                    throw RPCError(code: RPCErrorCode.failed, message: "\(name) went out of view when what to drag it to was scrolled into view, so nothing was dragged. They have to show at the same time.")
                }
                start = moved
            }
        }
        let modifiers = try xkbModifiers(KeyChord.modifiers(named: params.modifiers))
        let (token, waited) = try await context.takeTurn()
        let changes = await watch(place)
        let early = answersEarly(params.action) ? context.early : nil
        beginWait(early?.wait, in: place, usingRealInput: true)
        let performed: String
        do {
            try await bringForward(place.placed!, of: place.ref.name, with: compositor)
            let input = try await compositor.input()
            defer { Task { await input.release() } }
            let origin = place.placed!.frame.origin
            func screen(_ point: CGPoint) -> CGPoint { CGPoint(x: origin.x + point.x, y: origin.y + point.y) }
            let target = end ?? CGPoint(x: start.x + params.dx, y: start.y + params.dy)
            if [.drag, .swipe].contains(params.action) { try await input.checkDrag(from: screen(start), to: screen(target)) }
            if modifiers != 0 { try await input.hold(modifiers) }
            defer { if modifiers != 0 { try? await input.hold(0) } }
            try await input.move(to: screen(start))
            switch params.action {
            case .click, .doubleClick, .rightClick:
                let button = params.action == .rightClick ? WaylandPointer.right : WaylandPointer.left
                for _ in 0..<(params.action == .doubleClick ? 2 : 1) {
                    try await input.button(button, pressed: true)
                    try await input.button(button, pressed: false)
                }
                performed = "\(params.action == .rightClick ? "right-clicked" : params.action == .doubleClick ? "double-clicked" : "clicked") \(name)"
            case .hover:
                try await Task.sleep(for: .seconds(max(params.hold, 0.3)))
                performed = "hovered over \(name)"
            case .longPress:
                try await input.button(WaylandPointer.left, pressed: true)
                try await Task.sleep(for: .seconds(params.hold > 0 ? params.hold : 0.8))
                try await input.button(WaylandPointer.left, pressed: false)
                performed = "long-pressed \(name)"
            case .scroll:
                let units = await scrollUnits(dx: params.dx, dy: params.dy, over: scroll?.area.path ?? (node?.key?.base as? ATSPIKey)?.path, in: place)
                if let scroll {
                    (outcome, start) = try await scroll.send(with: input, units: units, screen: screen)
                } else {
                    try await input.scroll(dx: units.dx, dy: units.dy)
                }
                performed = "scrolled \(name) by \(Int(bounded: params.dx)),\(Int(bounded: params.dy))"
            case .drag, .swipe:
                try await input.button(WaylandPointer.left, pressed: true)
                if params.hold > 0 { try await Task.sleep(for: .seconds(params.hold)) }
                let steps = 20
                let duration = params.duration > 0 ? params.duration : 0.3
                for step in 1...steps {
                    let fraction = Double(step) / Double(steps)
                    try await input.move(to: screen(CGPoint(x: start.x + (target.x - start.x) * fraction, y: start.y + (target.y - start.y) * fraction)))
                    try await Task.sleep(for: .seconds(duration / Double(steps)))
                }
                try await input.button(WaylandPointer.left, pressed: false)
                performed = "\(params.action == .swipe ? "swiped" : "dragged") from \(name) to \(Int(bounded: target.x)),\(Int(bounded: target.y))"
            }
            if modifiers != 0 { try await input.hold(0) }
            try await input.flush()
            await LinuxSession.shared.noteOwnInput()
        } catch {
            await context.endTurn(token, holdingMenuWhile: nil)
            throw error
        }
        await context.endTurn(token, holdingMenuWhile: nil)
        let point = Point(x: place.placed!.frame.minX + start.x, y: place.placed!.frame.minY + start.y)
        var result = ActionResult(
            app: place.ref, window: place.info, element: node.map { shaper.makeNode($0, visible: $0.frame) }, performed: performed,
            via: "virtual-pointer", notices: place.notices + [waited].compactMap { $0 }
        )
        result.screenPoint = point
        if let scroll { note(outcome, of: scroll, in: &result) }
        let isCompared = await settle(
            &result, before: before, place: place, changes: changes, context: context, early: early, acted: node?.key?.base as? ATSPIKey,
            focus: node.map { textRoles.contains($0.role) } == true ? .effect : .mention
        ) != nil
        judge(&result, step: .pointer(params.action), compared: isCompared)
        if let scroll { note(outcome, of: scroll, in: &result) }
        return result
    }

    /// What a pointer action is done to.
    private enum PointerTarget {
        /// An item of an open menu, by its ref, which is pressed.
        case choice(String)
        /// What the real mouse goes to, and where a drag of it ends.
        case mouse(MouseTarget)
    }

    private typealias MouseTarget = (compositor: any Compositor, place: Place, before: RawNode, aim: Aim, drop: Aim?)

    /// Whether a pointer action is a plain click on an element, which on an item of an open menu is
    /// done as a press.
    static func mayChooseFromMenu(_ params: PointerMethod.Params) -> Bool {
        guard params.action == .click, params.real != true, params.modifiers.isEmpty, let selector = params.element else { return false }
        return !selector.isEmpty && selector.ocr != true
    }

    /// Whether `node` is an item of an open menu that a press chooses. In Qt a press leaves the menu
    /// open, or only highlights the item.
    static func isChoice(_ node: RawNode, in place: Place) async -> Bool {
        guard isMenuChoice(node, in: place.items) else { return false }
        return await toolkit(of: place) != "qt"
    }

    /// Whether `node` is an item with a press of its own, or a disabled one, in a menu that no web
    /// page draws; an item of a menu bar is in none.
    static func isMenuChoice(_ node: RawNode, in items: [ATSPIItem]) -> Bool {
        guard node.role == "AXMenuItem", node.actions.contains("AXPress") || node.enabled == false,
              let key = node.key?.base as? ATSPIKey else { return false }
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        guard let item = byPath[key.path], let holders = AppWindows.holdersOutsidePages(of: item, byPath: byPath) else { return false }
        let holder = holders.lazy.compactMap { ATSPIRoles.ax($0.role, states: $0.states)?.role }.first { ["AXMenu", "AXMenuBar"].contains($0) }
        return holder == "AXMenu"
    }

    /// The roles of elements a click gives the focus to, to type into.
    static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox"]

    /// Whether a pointer action answers before its window has settled. A right-click answers once,
    /// with its menu's items, and so do those whose effect shows later: a hover, a long press and a
    /// swipe.
    static func answersEarly(_ action: PointerAction) -> Bool {
        switch action {
        case .click, .doubleClick, .scroll, .drag: true
        case .rightClick, .hover, .longPress, .swipe: false
        }
    }

    /// `key`, and `type` with real input: keys through the virtual keyboard into the window,
    /// which is brought forward first.
    static func realKeys(_ params: ActMethod.Params, context: ActionContext) async throws -> ActionResult {
        if context.backgroundOnly {
            throw PolicyEnforcer.backgroundOnly("step needs the real keyboard, which it doesn't use")
        }
        func locate() async throws -> (compositor: any Compositor, place: Place, before: RawNode, node: RawNode?) {
            let (compositor, place) = try await placedWindow(params.target, needs: params.action.rawValue)
            try await claim(place, context: context)
            let before = try await tree(of: place, limit: 4000)
            guard let selector = params.element, !selector.isEmpty else { return (compositor, place, before, nil) }
            return (compositor, place, before, try await resolve(selector, in: place, tree: before))
        }
        let (compositor, place, before, node) = try await onceKeysAreUp(context: context) {
            try await lookingAgain(in: params.target, context: context, locate)
        }
        let value = try ActionService.required(
            params.value, params.action == .key ? "key needs a combination, e.g. enter" : "\(params.action.rawValue) needs text"
        )
        try await context.ask(before: asked(params, keys: value, into: node, tree: before, in: place))
        let (token, waited) = try await context.takeTurn()
        let changes = await watch(place)
        beginWait(context.early?.wait, in: place, usingRealInput: true)
        let performed: String
        var receiver = TextReceiver.unknown
        var field = (node?.key?.base as? ATSPIKey)?.path
        var notices = place.notices + [waited].compactMap { $0 }
        do {
            try await bringForward(place.placed!, of: place.ref.name, with: compositor)
            if let node, let key = node.key?.base as? ATSPIKey, let item = place.items.first(where: { $0.path == key.path }) {
                try? await Element(bus: place.app.bus, item: item, connection: place.connection, name: "").focus()
            }
            if params.action != .key {
                let items = (try? await ATSPI.items(of: place.app.bus, on: place.connection)) ?? []
                receiver = TextReceiver(items: items, bus: place.app.bus, window: place.window.path, named: field)
                field = field ?? AppWindows(items: items, bus: place.app.bus).focus
            }
            let input = try await compositor.input()
            defer { Task { await input.release() } }
            if params.action == .key {
                let chord = try KeyChord.parse(value)
                try await input.tap(keysym(chord.key), modifiers: try xkbModifiers(chord.modifiers))
                performed = "pressed \(value) in \(place.ref.name)"
            } else if params.action == .paste {
                if !(compositor is SwayCompositor) {
                    try await input.type(value)
                    let reason = compositor is KWinCompositor
                        ? "KWin garbles what tools put on the clipboard before apps see it"
                        : "GNOME keeps what the harness puts on the clipboard only while its remote desktop session lasts, so the user's copy couldn't be put back"
                    notices.append(Notice(kind: "pasteTyped", message: "\(reason), so the text was typed instead; the clipboard wasn't touched."))
                    performed = receiver.performed("typed", value)
                } else {
                    let putBack = try await LinuxClipboard.shared.borrow(for: value) {
                        try await input.tap("v", modifiers: XKBKeymap.control)
                        try await input.flush()
                        await LinuxSession.shared.noteOwnInput()
                    }
                    if !putBack {
                        notices.append(Notice(kind: "clipboardChanged", message: "The clipboard changed while pasting, so it wasn't put back."))
                    }
                    performed = receiver.performed("pasted", value)
                }
            } else {
                try await input.type(value)
                performed = receiver.performed("typed", value)
            }
            try await input.flush()
            await LinuxSession.shared.noteOwnInput()
        } catch {
            await context.endTurn(token, holdingMenuWhile: nil)
            throw error
        }
        await context.endTurn(token, holdingMenuWhile: nil)
        if params.action != .key, receiver.showsText, let field {
            await arrives(value, before: node?.value) { try? await tree(of: place, from: field, limit: 1).value }
        }
        let shaper = TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place))
        var result = ActionResult(
            app: place.ref, window: place.info, element: node.map { shaper.makeNode($0, visible: $0.frame) }, performed: performed,
            via: "virtual-keyboard", notices: notices
        )
        let name = node.map { ActionService.describe(shaper.makeNode($0, visible: $0.frame)) } ?? "the field"
        let isPaste = params.action == .paste
        let typed = params.action != .key && receiver.showsText ? value : nil
        let after = await settle(
            &result, before: before, place: place, changes: changes, context: context, early: context.early,
            acted: field.map { ATSPIKey(bus: place.app.bus, path: $0) }, focus: params.action == .key ? .effect : .nothing
        ) { early, tree in
            if let notice = typedTextNotice(typed, pasted: isPaste, into: node, name: name, after: tree, changedOnly: true) { early.notices.append(notice) }
        }
        let isCompared = after != nil
        if let notice = typedTextNotice(typed, pasted: isPaste, into: node, name: name, after: after) {
            result.notices.append(notice)
        }
        judge(&result, step: .element(params.action), compared: isCompared)
        return result
    }

    /// Waits for a field to hold `text`, sent to it as keys, reading its value while it goes on
    /// changing, for up to 1 s: until it has stayed the same for 150 ms, or for 120 ms when it never
    /// changed from `before`. At once when it held the text already or its value can't be read.
    static func arrives(_ text: String, before: String?, value: () async -> String?) async {
        guard before?.contains(text) != true else { return }
        let started = ContinuousClock.now
        var last = before
        var changed = started
        while ContinuousClock.now - started < .seconds(1) {
            guard let now = await value(), !now.contains(text) else { return }
            if now != last { (last, changed) = (now, .now) }
            if ContinuousClock.now - changed > .milliseconds(last == before ? 120 : 150) { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Clicks a window-relative point with the real pointer, to give what's there focus.
    static func clickToFocus(at point: CGPoint, in place: Place, context: ActionContext) async throws {
        guard let compositor = await Compositors.current(), let placed = place.placed else { return }
        let (token, _) = try await context.takeTurn()
        do {
            try await bringForward(placed, of: place.ref.name, with: compositor)
            let input = try await compositor.input()
            defer { Task { await input.release() } }
            try await input.move(to: CGPoint(x: placed.frame.minX + point.x, y: placed.frame.minY + point.y))
            try await input.button(WaylandPointer.left, pressed: true)
            try await input.button(WaylandPointer.left, pressed: false)
            try await input.flush()
            await LinuxSession.shared.noteOwnInput()
        } catch {
            await context.endTurn(token, holdingMenuWhile: nil)
            throw error
        }
        await context.endTurn(token, holdingMenuWhile: nil)
    }

    /// Brings a window forward for real input: refused while the screen is locked, and when it
    /// isn't in front already, only once the user has paused. Refused too while the user's keys go to a
    /// window of Otto's, which it would take them from.
    static func bringForward(_ placed: CompositorWindow, of appName: String, with compositor: any Compositor) async throws {
        try await LinuxSession.checkUnlocked()
        if OwnUI.keyboard.isClosed { throw InputGate.nothingDone }
        if !placed.focused { try await LinuxSession.shared.guardFocusChange(for: appName) }
        try await OwnUI.keyboard.pass {
            await LinuxSession.shared.noteOwnInput()
            try await compositor.activate(placed)
        }
    }

    /// The compositor and a window it places, or why real input can't reach it; `known` is the
    /// window when it has been looked at already.
    static func placedWindow(_ target: Target, needs command: String, known: Place? = nil) async throws -> (any Compositor, Place) {
        let compositor = try await Compositors.required(for: command)
        let place = if let known { known } else { try await place(target) }
        guard place.placed != nil else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(compositor.name) doesn't show \(place.ref.name)'s window, so input can't reach it.")
        }
        return (compositor, place)
    }

    /// What the pointer is to go to, before anything is done to bring it into view.
    enum Aim {
        case element(RawNode)
        case point(CGPoint)
    }

    /// The element or the window-relative point a pointer action names.
    static func aim(_ selector: ElementSelector?, or point: Point?, in place: Place, tree: RawNode) async throws -> Aim {
        if let selector, selector.ocr == true { return .point(try await recognizedPoint(selector, in: place)) }
        if let selector, !selector.isEmpty { return try self.aim(at: try await resolve(selector, in: place, tree: tree)) }
        guard let point else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Say where: an element (a ref, a label in double quotes or an identifier) or a point x,y.")
        }
        return .point(CGPoint(x: point.x, y: point.y))
    }

    /// The aim at an element; an error for one without a size.
    private static func aim(at node: RawNode) throws -> Aim {
        guard let frame = node.frame, frame.width > 0, frame.height > 0 else {
            throw RPCError(code: RPCErrorCode.failed, message: "That element has no size on screen, so there's nowhere to point at.")
        }
        return .element(node)
    }

    /// Where to put the pointer in the window: the middle of the part of an element that shows,
    /// which is scrolled into view first when none does, or the point given.
    static func point(_ aim: Aim, in place: Place) async throws -> (point: CGPoint, node: RawNode?) {
        switch aim {
        case .point(let point): return (point, nil)
        case .element(let node):
            if let shown = await pointInView(of: node, in: place) { return (shown, node) }
            if let key = node.key?.base as? ATSPIKey, let item = place.items.first(where: { $0.path == key.path }) {
                try? await Element(bus: place.app.bus, item: item, connection: place.connection, name: "").scrollIntoView(in: place)
                if let shown = await settledPoint(of: node, in: place) { return (shown, node) }
            }
            let shaper = TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place))
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(ActionService.describe(shaper.makeNode(node, visible: nil))) is scrolled out of view and couldn't be brought into it, so the mouse wasn't used. Scroll what holds it first."
            )
        }
    }

    /// The middle of the part of an element that shows now, in its window; nil when none does.
    static func pointInView(of node: RawNode, in place: Place) async -> CGPoint? {
        guard let key = node.key?.base as? ATSPIKey else { return node.frame.map { CGPoint(x: $0.midX, y: $0.midY) } }
        var fresh = place
        if let items = try? await ATSPI.items(of: place.app.bus, on: place.connection) { fresh.items = items }
        guard let frame = await extents(of: key.path, in: place) ?? node.frame, !LinuxLists.isUntold(frame) else { return nil }
        var view: CGRect?
        if let holder = LinuxLists.holder(of: key.path, in: fresh.items) { view = await extents(of: holder, in: place) }
        return LinuxLists.middle(of: frame, isShowing: LinuxLists.isShowing(key.path, in: fresh.items), in: view)
    }

    /// Where an element shows once it has stopped moving, within a second; nil when it doesn't.
    private static func settledPoint(of node: RawNode, in place: Place) async -> CGPoint? {
        var last: CGPoint?
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(100))
            let now = await pointInView(of: node, in: place)
            if let now, now == last { return now }
            last = now
        }
        return last
    }

    /// XKB's modifier masks for a chord's modifiers; ⌘ is Control, as Linux apps expect.
    static func xkbModifiers(_ modifiers: KeyModifiers) throws -> UInt32 {
        var mask: UInt32 = 0
        if modifiers.contains(.shift) { mask |= XKBKeymap.shift }
        if modifiers.contains(.control) || modifiers.contains(.command) { mask |= XKBKeymap.control }
        if modifiers.contains(.option) { mask |= XKBKeymap.alt }
        return mask
    }

    /// The XKB keysym name a chord's key types.
    static func keysym(_ key: KeyChord.Key) -> String {
        switch key {
        case .character(let character): return XKBKeymap.keysym(for: character)
        case .named(let named):
            switch named {
            case .return: return "Return"
            case .tab: return "Tab"
            case .space: return "space"
            case .delete: return "BackSpace"
            case .escape: return "Escape"
            case .forwardDelete: return "Delete"
            case .home: return "Home"
            case .end: return "End"
            case .pageUp: return "Prior"
            case .pageDown: return "Next"
            case .left: return "Left"
            case .right: return "Right"
            case .down: return "Down"
            case .up: return "Up"
            default: return named.rawValue.uppercased()
            }
        }
    }
}
