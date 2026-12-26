#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol

/// Actions on Linux desktop apps' elements through AT-SPI, without the mouse or keyboard.
extension LinuxDesktop {
    public static func act(_ params: ActMethod.Params, context: ActionContext) async throws -> ActionResult {
        if params.element?.ocr == true {
            throw RPCError(
                code: RPCErrorCode.invalidParams,
                message: "Text found by OCR isn't an accessibility element, so it can't be pressed or edited; click it with the pointer instead."
            )
        }
        if params.action == .chooseFile { return try await chooseFile(params, context: context) }
        if params.action == .key || params.action == .paste || (params.action == .type && params.real) {
            return try await realKeys(params, context: context)
        }
        let (place, before, target) = try await waitForElement(params.element, target: params.target, allowFocused: params.action == .type)
        try await context.claim(WindowClaims.key(window: place.info.id), place: "\(place.ref.name)'s window “\(place.info.title)”")
        guard let key = target.key?.base as? ATSPIKey, let item = place.items.first(where: { $0.path == key.path }) else {
            throw RPCError(code: RPCErrorCode.failed, message: "That element is no longer in \(place.ref.name); take a new snapshot.")
        }
        let shaper = TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place))
        let node = shaper.makeNode(target, visible: target.frame?.intersection(place.frame))
        let name = ActionService.describe(node)
        let needsEnabled: Set<ElementAction> = [.press, .setValue, .select, .type, .increment, .decrement]
        if needsEnabled.contains(params.action), target.enabled == false {
            throw RPCError(code: RPCErrorCode.disabled, message: "\(name) is disabled, so nothing happened.")
        }
        let element = Element(bus: place.app.bus, item: item, connection: place.connection, name: name)
        let changes = await watch(place, quick: params.quick, live: context.live != nil)
        let isSecure = isSecure(item.path, in: place.items)
        let performed: String
        var readBack: ReadBack?
        var setOutcome: SetValue.Outcome?
        switch params.action {
        case .press:
            try await press(element, node: target, in: place)
            performed = "pressed \(name)"
        case .focus where await element.isFocused():
            setOutcome = .took
            performed = "focused \(name), which had the focus already"
        case .focus:
            let asked = (try? await element.focus()) != nil
            if await element.isFocused(within: asked ? .milliseconds(300) : .zero) {
                setOutcome = .took
                performed = "focused \(name)"
            } else if !context.backgroundOnly, await Compositors.current() != nil, place.placed != nil, let frame = target.frame {
                try await clickToFocus(at: CGPoint(x: frame.midX, y: frame.midY), in: place, context: context)
                if await element.isFocused(within: .milliseconds(300)) { setOutcome = .took }
                performed = "focused \(name) by clicking it"
            } else if asked {
                performed = "asked \(name) to take focus"
            } else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s app doesn't let it take focus on request.")
            }
        case .select where params.option != nil:
            guard opens(target, item: item, in: place.items) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) isn't a pop-up button, menu button or combo box, so it has no option to choose; select the row or item itself.")
            }
            let done = try await choose(params.option ?? "", in: element, node: target, place: place, context: context)
            if case .refused(let held)? = done.outcome { throw SetValue.failure(name: name, role: target.role, held: held) }
            (readBack, setOutcome) = (done.readBack, done.outcome)
            performed = "chose “\(done.option ?? "")” in \(name)" + (done.wasSo ? ", as it was already" : "")
        case .select:
            let done = try await select(element, node: target, in: place) { item in
                item.path == element.item.path ? name : describe(item, in: before, place: place, shaper: shaper)
            }
            performed = done.performed
            if done.isSelected { setOutcome = .took }
        case .setValue:
            let value = try ActionService.required(params.value, "set-value needs a value")
            let done = try await set(value, on: element, node: target, isSecure: isSecure, in: place, context: context)
            if case .refused(let held)? = done.outcome { throw SetValue.failure(name: name, role: target.role, held: held) }
            (readBack, setOutcome) = (done.readBack, done.outcome)
            performed = SetValue.performed(name: name, value: value, isSecure: isSecure, outcome: setOutcome) + (done.wasSo ? ", as it was already" : "")
        case .increment, .decrement:
            let steps = max(params.count, 1) * (params.action == .increment ? 1 : -1)
            performed = try await element.step(by: steps)
        case .scrollTo:
            if isInView(item.path, in: before, of: place) {
                setOutcome = .took
                performed = "\(name) was already in view"
            } else {
                try await element.scrollIntoView(in: place)
                if await comesIntoView(element, in: place) { setOutcome = .took }
                performed = "scrolled \(name) into view"
            }
        case .type:
            let text = try ActionService.required(params.value, "type needs text")
            try await element.insert(text)
            performed = TypedText.performed(text, into: name, isSecure: isSecure)
        case .key, .paste:
            return try await realKeys(params, context: context)
        case .chooseFile:
            return try await chooseFile(params, context: context)
        }
        var notices = place.notices
        if params.action == .setValue || params.action == .type, isSecure {
            notices.append(Notice(kind: "secure", message: "That's a password field; what was typed isn't shown."))
        }
        var result = ActionResult(app: place.ref, window: place.info, element: node, performed: performed, via: "at-spi", notices: notices)
        if let setOutcome, setOutcome != .unread { ActionEffect.judge(&result, step: .element(params.action), checked: false, outcome: setOutcome) }
        let typed = params.action == .type && !isSecure ? params.value : nil
        if [.press, .select].contains(params.action), let placed = place.placed, let frame = target.frame, frame.width > 0, frame.height > 0 {
            result.screenPoint = Point(x: placed.frame.minX + frame.midX, y: placed.frame.minY + frame.midY)
        }
        var isCompared = false
        if params.diff {
            let after = await settle(
                &result, before: before, place: place, changes: changes, live: context.live, patient: params.action == .press
            )
            isCompared = after != nil
            if let readBack, let first = setOutcome, first != .unread, let now = await readBack.value() {
                let last = readBack.check.outcome(held: now)
                if case .refused(let held) = last { result.notices.append(SetValue.reverted(to: held, role: target.role)) }
                if last != first, let value = params.option ?? params.value {
                    result.performed = SetValue.performed(name: name, value: value, isSecure: isSecure, outcome: last)
                }
                setOutcome = last
            }
            if let notice = typedTextNotice(typed, pasted: false, into: target, name: name, after: after) { result.notices.append(notice) }
        }
        judge(&result, step: .element(params.action), compared: isCompared, outcome: setOutcome)
        return result
    }

    /// Sets a result's effect and suggestion once its wait has ended. `compared` says whether the
    /// window was read again and compared; without that, only a window that opened or closed or a
    /// focus that moved to another window can confirm it.
    static func judge(_ result: inout ActionResult, step: ActionEffect.Step, compared: Bool, outcome: SetValue.Outcome? = nil) {
        let sawWindows = result.focus != nil || result.notices.contains { ["windowOpened", "windowClosed"].contains($0.kind) }
        ActionEffect.judge(&result, step: step, checked: compared || sawWindows, outcome: outcome)
    }

    /// Whether the element at `path` is a password field or inside one.
    static func isSecure(_ path: String, in items: [ATSPIItem]) -> Bool {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var current = byPath[path]
        for _ in 0..<500 {
            guard let item = current, !AppWindows.isWindow(item) else { return false }
            if item.role == ATSPIRoles.password { return true }
            current = byPath[item.parent]
        }
        return false
    }

    /// Presses an element, or the one pressable element inside it when it has no actions of its own.
    static func press(_ element: Element, node: RawNode, in place: Place) async throws {
        try await pacedPress(pressed(element, node: node, in: place))
    }

    /// What a press of an element goes to: itself, or when it has no actions of its own, what
    /// `standIn` finds inside it.
    static func pressed(_ element: Element, node: RawNode, in place: Place) -> Element {
        if element.item.interfaces.contains(Element.action), node.actions.contains("AXPress") { return element }
        guard let key = standIn(for: node)?.key?.base as? ATSPIKey, let item = place.items.first(where: { $0.path == key.path }) else { return element }
        return Element(bus: element.bus, item: item, connection: element.connection, name: element.name)
    }

    /// The one pressable element inside `node` that a press of it means: GTK 4's menu buttons and
    /// drop-downs are pressed through the toggle they hold. Nil when what is inside goes by a name
    /// of its own, as the Close button in a browser's tab does, since that does something else.
    static func standIn(for node: RawNode) -> RawNode? {
        var pressable: [RawNode] = []
        func visit(_ child: RawNode, depth: Int) {
            guard depth < 3 else { return }
            if child.actions.contains("AXPress") { pressable.append(child) } else { child.children.forEach { visit($0, depth: depth + 1) } }
        }
        node.children.forEach { visit($0, depth: 0) }
        guard pressable.count == 1, let only = pressable.first else { return nil }
        return only.subrole == "AXToggle" || only.label == nil || only.label == node.label ? only : nil
    }

    /// Where `select` selects `item`: the item itself when its parent has the `Selection`
    /// interface, else the nearest of up to 6 ancestors whose parent has it, short of the window;
    /// with that parent and the element's position in it. Nil when there's none.
    static func selectionTarget(for item: ATSPIItem, in items: [ATSPIItem]) -> (item: ATSPIItem, container: ATSPIItem, index: Int)? {
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var current = item
        for _ in 0...6 {
            guard !AppWindows.isWindow(current), let parent = byPath[current.parent] else { return nil }
            if parent.interfaces.contains(Element.selection),
               let index = current.index >= 0 ? current.index : parent.children?.firstIndex(of: current.path) {
                return (current, parent, index)
            }
            current = parent
        }
        return nil
    }

    /// Selects an element, or the one around it that its list can select, unless it is selected
    /// already; without such a list, and for a tab whose list doesn't select it, it is pressed. Says
    /// whether it was seen to be selected.
    static func select(
        _ element: Element, node: RawNode, in place: Place, naming: (ATSPIItem) -> String
    ) async throws -> (performed: String, isSelected: Bool) {
        let found = selectionTarget(for: element.item, in: place.items)
        let selected = Element(bus: element.bus, item: found?.item ?? element.item, connection: element.connection, name: element.name)
        let name = found.map { naming($0.item) } ?? element.name
        if await selected.isSelected() { return ("selected \(name), as it was already", true) }
        if let found {
            let done = try await select(found.item.path, at: found.index, in: found.container.path, of: element)
            if done != .selected, ["AXRadioButton", "AXCheckBox"].contains(node.role), node.actions.contains("AXPress") {
                try await element.doAction("AXPress")
            } else if done == .refused {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) couldn't be selected.")
            }
        } else {
            try await element.doAction("AXPress")
        }
        for _ in 0..<15 {
            if await selected.isSelected() { return ("selected \(name)", true) }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return ("selected \(name)", false)
    }

    /// What became of asking a list to select an item.
    enum Selecting {
        case selected
        /// The list said it did, and the item doesn't say so.
        case unseen
        case refused
    }

    /// Selects the item at `path`, whose place among the children of the list at `list` is `index`.
    /// GTK 4 takes an item's position in the whole list in most of them and that place in others,
    /// so one is tried after the other until the item says it is selected.
    static func select(_ path: String, at index: Int, in list: String, of element: Element) async throws -> Selecting {
        let position = await listPositions(of: [path], bus: element.bus, on: element.connection)[path]?.position
        var result = Selecting.refused
        for place in Set([position ?? index, index]).sorted(by: >) where result != .selected {
            do {
                let done = try await element.connection.call(
                    element.bus, list, Element.selection, "SelectChild", [.int32(Int32(clamping: place))], timeout: ATSPI.timeout
                ).first?.bool
                guard done == true else { continue }
            } catch DBusError.failed {
                continue
            }
            result = .unseen
            for _ in 0..<10 where result != .selected {
                if await isSelected(path, in: list, of: element) { result = .selected } else { try? await Task.sleep(for: .milliseconds(20)) }
            }
        }
        return result
    }

    /// Whether the item at `path` says it is selected, or its list does: GTK 4's rows don't all say
    /// so once the list was scrolled.
    private static func isSelected(_ path: String, in list: String, of element: Element) async -> Bool {
        let call: (String, String, String, [DBusValue]) async -> DBusValue? = { path, interface, member, arguments in
            try? await element.connection.call(element.bus, path, interface, member, arguments, timeout: ATSPI.timeout).first
        }
        if let words = await call(path, ATSPI.accessible, "GetState", [])?.elements, ATSPIStates(words: words.compactMap(\.int)).contains(.selected) { return true }
        return await call(list, Element.selection, "GetSelectedChild", [.int32(0)])?.fields?.last?.string == path
    }

    /// How an action names `item`, from its node in `tree` when it's there.
    static func describe(_ item: ATSPIItem, in tree: RawNode, place: Place, shaper: TreeShaper) -> String {
        let key = AnyHashable(ATSPIKey(bus: place.app.bus, path: item.path))
        guard let raw = node(withKey: key, in: tree) ?? ATSPITree.makeNode(item, bus: place.app.bus, extras: ATSPITree.Extras()) else {
            return "the element around it"
        }
        return ActionService.describe(shaper.makeNode(raw, visible: raw.frame?.intersection(place.frame)))
    }

    /// Spaces out presses of one element, which GTK ignores while it still holds the last one.
    static let pressPacer = PressPacer()

    /// Presses `element` through accessibility once the pacer lets it.
    static func pacedPress(_ element: Element) async throws {
        try await pressPacer.press(element.bus + " " + element.item.path) { try await element.doAction("AXPress") }
    }

    /// The window and the element a selector names, read again for up to 3 s while it isn't
    /// there yet: a popover or dialog the last step opened takes GTK a moment to show.
    static func waitForElement(
        _ selector: ElementSelector?, target: Target, allowFocused: Bool
    ) async throws -> (Place, RawNode, RawNode) {
        let deadline = Date().addingTimeInterval(3)
        while true {
            let place = try await place(target)
            let tree = try await tree(of: place, limit: 4000)
            do {
                return (place, tree, try await element(selector, in: place, tree: tree, allowFocused: allowFocused))
            } catch let error as RPCError where error.code == RPCErrorCode.notFound && Date() < deadline {
                try await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// The element a selector names, or the focused one when there's no selector and that's allowed.
    static func element(_ selector: ElementSelector?, in place: Place, tree: RawNode, allowFocused: Bool) async throws -> RawNode {
        if let selector, !selector.isEmpty { return try await resolve(selector, in: place, tree: tree) }
        guard allowFocused else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Say which element: a ref, or --text, --role or --id.")
        }
        func first(_ node: RawNode, _ matches: (RawNode) -> Bool) -> RawNode? {
            if matches(node) { return node }
            for child in node.children {
                if let found = first(child, matches) { return found }
            }
            return nil
        }
        guard let focused = first(tree, { $0.focused == true && ($0.role == "AXTextField" || $0.role == "AXTextArea") })
            ?? first(tree, { $0.focused == true }) else {
            throw RPCError(code: RPCErrorCode.failed, message: "Nothing in \(place.ref.name)'s window has focus; name the field with a ref or --text.")
        }
        return focused
    }

    /// How long an action waits before reading the window again when the app's changes can't be
    /// listened for, or it reports none.
    static let fixedSettle = Duration.milliseconds(300)
    static let settlePacer = SettlePacer(quiet: .milliseconds(50), silent: fixedSettle)
    /// When a `live` action that doesn't press reads the window for its early reply: once the
    /// app's changes pause, or after the same time with none. A press is patient and uses
    /// `settlePacer` instead.
    static let earlyPacer = SettlePacer(quiet: .milliseconds(50), silent: .milliseconds(50))
    /// How much later than the usual wait's read a live action's last read comes, so that waking
    /// sooner never makes it report less.
    static let liveMargin = Duration.milliseconds(10)

    /// A watch on the changes the place's app reports from now, for `settle`; nil unless the
    /// call asked for `quick` or is `live`, or when its events can't be listened for.
    static func watch(_ place: Place, quick: Bool?, live: Bool = false) async -> ChangeWatch? {
        guard quick == true || live else { return nil }
        return await ATSPIChanges.shared.watch(place.app.bus, on: place.connection)
    }

    /// Waits for the window to settle after an action and reports what changed: until the app's
    /// changes pause when `changes` watches them, else for a fixed time. With `live`, it replies
    /// early with what the first read shows, still reads at the end of the fixed time (or when the
    /// wait is cut, or at once when the early read came later), and sends what that read adds.
    /// `patient` is for presses through accessibility, which GTK carries out 250 ms later: their
    /// early read waits for the app's first change for as long as the usual wait would.
    /// Each read also notes the app's windows that opened or closed, and where the keyboard focus
    /// went when it left the acted-on window.
    @discardableResult
    static func settle(
        _ result: inout ActionResult, before: RawNode, place: Place, changes: ChangeWatch?, live: LiveReply? = nil,
        patient: Bool = false
    ) async -> RawNode? {
        let started = Date()
        let read: () async -> Look? = {
            guard let items = try? await ATSPI.items(of: place.app.bus, on: place.connection) else { return nil }
            var after = place
            after.items = items
            return Look(items: items, tree: try? await tree(of: after, limit: 4000), windows: AppWindows(items: items, bus: place.app.bus))
        }
        let original = flatten(before, place: place)
        let windowsBefore = AppWindows(items: place.items, bus: place.app.bus)
        let beforeHasPage = ElementSearch.page(in: before) != nil
        let changed: (Look?) -> Bool = { look in
            guard let look else { return false }
            if look.windows.windows.map(\.id) != windowsBefore.windows.map(\.id) { return true }
            guard let tree = look.tree, !beforeHasPage, ElementSearch.page(in: tree) == nil else { return false }
            return Settle.showsEffect(before: original, after: flatten(tree, place: place))
        }
        let aftermath: (Look) async -> (notices: [Notice], focus: FocusMove?) = { look in
            let notices = AppWindows.notices(before: windowsBefore, after: look.windows, acted: place.info.id)
            let moved = AppWindows.movedFocus(before: windowsBefore, after: look.windows, acted: place.window.path)
            guard let moved else { return (notices, nil) }
            return (notices, await focusMove(to: moved, items: look.items, place: place))
        }
        let settled: Look?
        if let live {
            let wait = Task { await live.sleep(for: fixedSettle + liveMargin) }
            var early: [(ref: String, node: UINode)]?
            if let look = await earlyRead(changes, pacer: patient ? settlePacer : earlyPacer, read: read) {
                var reply = result
                reply.settledMilliseconds = Int(Date().timeIntervalSince(started) * 1000)
                let nodes = look.tree.map { flatten($0, place: place) } ?? []
                if look.tree != nil {
                    let shown = Settle.diff(before: original, after: nodes)
                    reply.changes = Array(shown.prefix(40))
                    reply.moreChanges = max(0, shown.count - 40)
                }
                let (notices, focus) = await aftermath(look)
                reply.notices += notices
                reply.focus = focus
                live.reply(reply)
                if look.tree != nil { early = nodes }
            }
            await wait.value
            settled = await read()
            if let settled {
                let later = early.flatMap { early in settled.tree.map { Settle.diff(before: early, after: flatten($0, place: place)) } } ?? []
                live.send(later, focus: await aftermath(settled).focus)
            }
        } else if let changes {
            settled = await settlePacer.settle(changes, read: read, changed: changed).reading
        } else {
            try? await Task.sleep(for: fixedSettle)
            settled = await read()
        }
        guard let settled else { return nil }
        result.settledMilliseconds = Int(Date().timeIntervalSince(started) * 1000)
        let (notices, focus) = await aftermath(settled)
        result.notices += notices
        result.focus = focus
        guard let tree = settled.tree else { return nil }
        let changes = Settle.diff(before: original, after: flatten(tree, place: place))
        result.changes = Array(changes.prefix(40))
        result.moreChanges = max(0, changes.count - 40)
        return tree
    }

    /// One read of the app after an action: its items, the acted-on window's tree (nil when the
    /// window is gone), and its windows and focus.
    struct Look {
        var items: [ATSPIItem]
        var tree: RawNode?
        var windows: AppWindows
    }

    /// The focus at `path`, among `items`, as a result reports it: the element with a ref, and the
    /// text selected in it.
    static func focusMove(to path: String, items: [ATSPIItem], place: Place) async -> FocusMove? {
        guard let item = items.first(where: { $0.path == path }),
              let (raw, _) = await ATSPITree.read(items, bus: place.app.bus, from: path, on: place.connection, limit: 1) else { return nil }
        let shaper = TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place))
        var node = shaper.makeNode(raw, visible: nil)
        node.children = []
        node.omitted = 0
        return FocusMove(element: node, selectedText: isSecure(path, in: items) ? nil : await selectedText(of: item, place: place))
    }

    /// The text selected in an element with the `Text` interface; nil when nothing is selected or
    /// it can't be read.
    static func selectedText(of item: ATSPIItem, place: Place) async -> String? {
        guard item.interfaces.contains(Element.text) else { return nil }
        let call: (String, [DBusValue]) async -> [DBusValue]? = { member, arguments in
            try? await place.connection.call(place.app.bus, item.path, Element.text, member, arguments, timeout: ATSPI.timeout)
        }
        guard let count = await call("GetNSelections", [])?.first?.int, count > 0,
              let bounds = await call("GetSelection", [.int32(0)]), bounds.count == 2,
              let start = bounds[0].int, let end = bounds[1].int, end > start,
              let text = await call("GetText", [.int32(Int32(clamping: start)), .int32(Int32(clamping: end))])?.first?.string, !text.isEmpty else { return nil }
        return text
    }

    /// What a live action reads for its early reply once `pacer` says so: once the app's changes
    /// pause, or after the pacer's `silent` time when it reports none or can't be listened to.
    /// That is 50 ms with `earlyPacer`, and the usual wait's `fixedSettle` with `settlePacer`.
    static func earlyRead<Reading>(_ changes: ChangeWatch?, pacer: SettlePacer, read: () async -> Reading) async -> Reading {
        if let changes { return await pacer.settle(changes, read: read).reading }
        await pacer.sleep(pacer.silent)
        return await read()
    }

    /// A notice when text typed or pasted into `field` isn't all in its value in `after`, the
    /// window's tree once the action settled, as on the Mac.
    static func typedTextNotice(_ text: String?, pasted: Bool, into field: RawNode?, name: String, after: RawNode?) -> Notice? {
        guard let text, let field, field.subrole != "AXSecureTextField", let key = field.key, let after,
              let value = node(withKey: key, in: after)?.value else { return nil }
        return TypedText.notice(typed: text, pasted: pasted, field: name, value: value)
    }

    /// The node in `tree` with `key`, if it's still there.
    static func node(withKey key: AnyHashable, in tree: RawNode) -> RawNode? {
        if tree.key == key { return tree }
        for child in tree.children {
            if let found = node(withKey: key, in: child) { return found }
        }
        return nil
    }

    static func flatten(_ tree: RawNode, place: Place) -> [(ref: String, node: UINode)] {
        let shaped = TreeShaper(window: place.frame, maxNodes: 400, maxDepth: 40, ref: registrar(place)).shape(tree)
        var nodes: [(String, UINode)] = []
        func visit(_ node: UINode) {
            var copy = node
            copy.children = []
            copy.omitted = 0
            nodes.append((node.ref, copy))
            node.children.forEach(visit)
        }
        visit(shaped.root)
        return nodes
    }

    /// One element and the AT-SPI calls that act on it.
    struct Element {
        static let action = "org.a11y.atspi.Action"
        static let component = "org.a11y.atspi.Component"
        static let value = "org.a11y.atspi.Value"
        static let text = "org.a11y.atspi.Text"
        static let editableText = "org.a11y.atspi.EditableText"
        static let selection = "org.a11y.atspi.Selection"

        var bus: String
        var item: ATSPIItem
        var connection: DBusConnection
        var name: String

        func call(_ interface: String, _ member: String, _ arguments: [DBusValue] = []) async throws -> [DBusValue] {
            try await connection.call(bus, item.path, interface, member, arguments, timeout: ATSPI.timeout)
        }

        func property(_ interface: String, _ property: String) async throws -> DBusValue {
            try await connection.property(bus, item.path, interface, property, timeout: ATSPI.timeout)
        }

        func setProperty(_ interface: String, _ property: String, _ value: DBusValue) async throws {
            _ = try await connection.call(
                bus, item.path, "org.freedesktop.DBus.Properties", "Set", [.string(interface), .string(property), .variant(value)],
                timeout: ATSPI.timeout
            )
        }

        /// Performs the element's action that means `wanted`, or its first action for a press.
        func doAction(_ wanted: String) async throws {
            guard item.interfaces.contains(Self.action) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) has no actions to perform; it may not be pressable.")
            }
            let names = await ATSPITree.actionNames(of: item.path, bus: bus, on: connection)
            guard let index = ATSPIRoles.actionIndex(wanted, in: names) else {
                if names.allSatisfy({ !ATSPIRoles.isNamed($0) || $0.contains(".") }) {
                    throw RPCError(
                        code: RPCErrorCode.failed,
                        message: "\(name) offers no accessibility actions, as GTK 4 check buttons don't; `click` it instead."
                    )
                }
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) has no \(wanted == "AXPress" ? "press" : wanted) action.")
            }
            let done = try await call(Self.action, "DoAction", [.int32(Int32(index))]).first?.bool
            guard done != false else { throw RPCError(code: RPCErrorCode.failed, message: "\(name) refused the action.") }
        }

        /// The element's states now; nil when they can't be read.
        func states() async -> ATSPIStates? {
            let words = try? await connection.call(bus, item.path, ATSPI.accessible, "GetState", timeout: ATSPI.timeout).first?.elements
            return words.map { ATSPIStates(words: $0.compactMap(\.int)) }
        }

        /// Whether the element has keyboard focus now.
        func isFocused() async -> Bool {
            await states()?.contains(.focused) == true
        }

        /// Whether the element gets the keyboard focus within `limit`.
        func isFocused(within limit: Duration) async -> Bool {
            let started = ContinuousClock.now
            while !(await isFocused()) {
                guard ContinuousClock.now - started < limit else { return false }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return true
        }

        /// Whether the element says it is selected, or for a radio button, on.
        func isSelected() async -> Bool {
            guard let states = await states() else { return false }
            return states.contains(.selected) || (item.role == 44 && states.contains(.checked))
        }

        /// Gives the element keyboard focus, or for text whose toolkit can't grab focus (GTK 4),
        /// puts the caret at its end.
        func focus() async throws {
            if item.interfaces.contains(Self.component), (try? await call(Self.component, "GrabFocus").first?.bool) == true { return }
            if item.interfaces.contains(Self.text) {
                let end = (try? await property(Self.text, "CharacterCount").int) ?? 0
                if (try? await call(Self.text, "SetCaretOffset", [.int32(Int32(clamping: end))]).first?.bool) == true { return }
            }
            throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s app doesn't let it take focus on request.")
        }

        func scrollIntoView(in place: Place) async throws {
            guard item.interfaces.contains(Self.component) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) can't be scrolled to; scroll its list instead.")
            }
            let done = try? await call(Self.component, "ScrollTo", [.uint32(6)]).first?.bool
            if done != true, await LinuxDesktop.scrollPanes(toShow: item.path, in: place) { return }
            guard done == true else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(item.name.isEmpty ? name : name)'s app doesn't scroll elements into view on request.")
            }
        }

        /// What the element holds now, in the form its node's value has: `1` or `0` for one with a
        /// checked state, the number of a slider or stepper, the text of one whose text can be set,
        /// else its number. Nil when it can't be read.
        func heldValue() async -> String? {
            if ATSPIRoles.checkable.contains(item.role) { return await states().map { ATSPITree.checkedValue($0, role: item.role) } }
            if item.interfaces.contains(Self.value), ATSPIRoles.numeric.contains(item.role) || !item.interfaces.contains(Self.editableText) {
                guard let number = try? await property(Self.value, "CurrentValue").double else { return nil }
                let isTyped = item.role == ATSPIRoles.spinButton && item.interfaces.contains(Self.text)
                return ATSPITree.shownNumber(number, text: isTyped ? try? await call(Self.text, "GetText", [.int32(0), .int32(-1)]).first?.string : nil)
            }
            guard item.interfaces.contains(Self.editableText), item.interfaces.contains(Self.text) else { return nil }
            return try? await call(Self.text, "GetText", [.int32(0), .int32(-1)]).first?.string
        }

        /// Puts `number`, kept within the element's limits unless `anyway`, in its value and returns
        /// what it put.
        func setNumber(_ number: Double, anyway: Bool = false) async throws -> Double {
            let sent = anyway ? number : try await clamped(number)
            try await setProperty(Self.value, "CurrentValue", .double(sent))
            return sent
        }

        /// Replaces the element's text, or the number of one that has only that.
        func setText(_ value: String) async throws {
            if item.interfaces.contains(Self.editableText) {
                let done = try await call(Self.editableText, "SetTextContents", [.string(value)]).first?.bool
                guard done != false else { throw RPCError(code: RPCErrorCode.failed, message: "\(name) refused the text.") }
            } else if item.interfaces.contains(Self.value) {
                _ = try await setNumber(try ControlValue.number(value, for: name))
            } else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s value can't be set; press it or type into it instead.")
            }
        }

        func step(by steps: Int) async throws -> String {
            guard item.interfaces.contains(Self.value) else {
                let wanted = steps > 0 ? "AXIncrement" : "AXDecrement"
                for _ in 0..<abs(steps) { try await doAction(wanted) }
                return "\(steps > 0 ? "incremented" : "decremented") \(name)"
            }
            let current = try await property(Self.value, "CurrentValue").double ?? 0
            let increment = try? await property(Self.value, "MinimumIncrement").double
            let step = (increment ?? 0) > 0 ? increment! : 1
            let target = try await clamped(current + Double(steps) * step)
            try await setProperty(Self.value, "CurrentValue", .double(target))
            let shown = ATSPITree.decimal(target)
            return "\(steps > 0 ? "incremented" : "decremented") \(name) to \(shown)"
        }

        func clamped(_ number: Double) async throws -> Double {
            let low = try? await property(Self.value, "MinimumValue").double
            let high = try? await property(Self.value, "MaximumValue").double
            return Self.kept(number, from: low, to: high)
        }

        /// `number` within the limits an element gives, leaving out a limit that is missing or NaN,
        /// and both when they are the same.
        static func kept(_ number: Double, from low: Double?, to high: Double?) -> Double {
            if let low, low == high { return number }
            let raised = low.map { $0.isNaN ? number : max(number, $0) } ?? number
            return high.map { $0.isNaN ? raised : min(raised, $0) } ?? raised
        }

        /// Inserts text at the caret, or at the end when there's no caret.
        func insert(_ text: String) async throws {
            guard item.interfaces.contains(Self.editableText) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) doesn't take text through accessibility; type into it with the real keyboard (`type --real`, real=true).")
            }
            var position = (try? await property(Self.text, "CaretOffset").int) ?? -1
            if position < 0 { position = (try? await property(Self.text, "CharacterCount").int) ?? 0 }
            let done = try await call(
                Self.editableText, "InsertText", [.int32(Int32(clamping: position)), .string(text), .int32(Int32(clamping: text.count))]
            ).first?.bool
            guard done != false else { throw RPCError(code: RPCErrorCode.failed, message: "\(name) refused the text.") }
        }
    }
}

extension LinuxDesktop {
    /// `wait` on a desktop app: until an element appears, or goes away, in the window the target
    /// names, read again each time so a dialog that opens and takes focus is searched too.
    public static func wait(_ params: WaitMethod.Params) async throws -> WaitMethod.Result {
        if params.element.ocr == true, params.element.text?.isEmpty ?? true {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Text recognition needs the text to look for (--text).")
        }
        let started = Date()
        var window: WindowInfo?
        repeat {
            let place = try await place(params.target)
            window = place.info
            var found: UINode?
            if params.element.ocr == true {
                found = try await recognizeText(params.element.text, exact: params.element.exact, in: place).first?.node(index: 1)
            } else if let raw = try? await tree(of: place, limit: 8000, outOfView: true) {
                let shaper = TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place))
                if params.element.ref != nil {
                    found = (try? await resolve(params.element, in: place, tree: raw, purpose: .reading)).map { shaper.makeNode($0, visible: $0.frame) }
                } else if let hit = ElementSearch.search(raw, for: params.element, clip: place.frame, limit: 1).first {
                    found = shaper.makeNode(hit.raw, visible: hit.visible)
                }
            }
            if params.gone ? found == nil : found != nil {
                return WaitMethod.Result(satisfied: true, node: found, window: place.info, milliseconds: Int(Date().timeIntervalSince(started) * 1000))
            }
            try await Task.sleep(for: .milliseconds(250))
        } while Date().timeIntervalSince(started) < params.timeout
        return WaitMethod.Result(satisfied: false, node: nil, window: window, milliseconds: Int(Date().timeIntervalSince(started) * 1000))
    }
}
