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
        let performed: String
        switch params.action {
        case .press:
            try await press(element, node: target, in: place)
            performed = "pressed \(name)"
        case .focus:
            let asked = (try? await element.focus()) != nil
            if await element.isFocused() {
                performed = "focused \(name)"
            } else if !context.backgroundOnly, await Compositors.current() != nil, place.placed != nil, let frame = target.frame {
                try await clickToFocus(at: CGPoint(x: frame.midX, y: frame.midY), in: place, context: context)
                performed = "focused \(name) by clicking it"
            } else if asked {
                performed = "asked \(name) to take focus"
            } else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s app doesn't let it take focus on request.")
            }
        case .select:
            if let parent = place.items.first(where: { $0.path == item.parent }), parent.interfaces.contains(Element.selection), item.index >= 0 {
                let done = try await element.connection.call(
                    element.bus, parent.path, Element.selection, "SelectChild", [.int32(Int32(item.index))], timeout: ATSPI.timeout
                ).first?.bool
                guard done == true else { throw RPCError(code: RPCErrorCode.failed, message: "\(name) couldn't be selected.") }
            } else {
                try await element.doAction("AXPress")
            }
            performed = "selected \(name)"
        case .setValue:
            let value = try ActionService.required(params.value, "set-value needs a value")
            performed = try await element.setValue(value, current: target)
        case .increment, .decrement:
            let steps = max(params.count, 1) * (params.action == .increment ? 1 : -1)
            performed = try await element.step(by: steps)
        case .scrollTo:
            if let frame = target.frame, place.frame.contains(frame) {
                performed = "\(name) was already in view"
            } else {
                try await element.scrollIntoView()
                performed = "scrolled \(name) into view"
            }
        case .type:
            let text = try ActionService.required(params.value, "type needs text")
            try await element.insert(text)
            performed = "typed “\(text.count > 40 ? String(text.prefix(40)) + "…" : text)” into \(name)"
        case .key, .paste:
            return try await realKeys(params, context: context)
        }
        var notices = place.notices
        if params.action == .setValue || params.action == .type, target.subrole == "AXSecureTextField" {
            notices.append(Notice(kind: "secure", message: "That's a password field; what was typed isn't shown."))
        }
        var result = ActionResult(app: place.ref, window: place.info, element: node, performed: performed, via: "at-spi", notices: notices)
        let typed = params.action == .type ? params.value : nil
        if [.press, .select].contains(params.action), let placed = place.placed, let frame = target.frame, frame.width > 0, frame.height > 0 {
            result.screenPoint = Point(x: placed.frame.minX + frame.midX, y: placed.frame.minY + frame.midY)
        }
        if params.diff {
            let after = await settle(
                &result, before: before, place: place, changes: changes, live: context.live, patient: params.action == .press
            )
            if let notice = typedTextNotice(typed, pasted: false, into: target, name: name, after: after) { result.notices.append(notice) }
        }
        return result
    }

    /// Presses an element, or when it has no actions of its own, the one pressable element inside
    /// it: GTK 4's menu buttons and drop-downs are pressed through the toggle they hold.
    static func press(_ element: Element, node: RawNode, in place: Place) async throws {
        if element.item.interfaces.contains(Element.action), node.actions.contains("AXPress") {
            return try await pacedPress(element)
        }
        var pressable: [RawNode] = []
        func visit(_ child: RawNode, depth: Int) {
            guard depth < 3 else { return }
            if child.actions.contains("AXPress") { pressable.append(child) } else { child.children.forEach { visit($0, depth: depth + 1) } }
        }
        node.children.forEach { visit($0, depth: 0) }
        guard pressable.count == 1, let key = pressable[0].key?.base as? ATSPIKey,
              let item = place.items.first(where: { $0.path == key.path }) else {
            return try await pacedPress(element)
        }
        try await pacedPress(Element(bus: element.bus, item: item, connection: element.connection, name: element.name))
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
    @discardableResult
    static func settle(
        _ result: inout ActionResult, before: RawNode, place: Place, changes: ChangeWatch?, live: LiveReply? = nil,
        patient: Bool = false
    ) async -> RawNode? {
        let started = Date()
        let read: () async -> RawNode? = {
            guard let items = try? await ATSPI.items(of: place.app.bus, on: place.connection) else { return nil }
            var after = place
            after.items = items
            return try? await tree(of: after, limit: 4000)
        }
        let original = flatten(before, place: place)
        let beforeHasPage = ElementSearch.page(in: before) != nil
        let changed: (RawNode?) -> Bool = { tree in
            guard let tree, !beforeHasPage, ElementSearch.page(in: tree) == nil else { return false }
            return Settle.showsEffect(before: original, after: flatten(tree, place: place))
        }
        let settled: RawNode?
        if let live {
            let wait = Task { await live.sleep(for: fixedSettle + liveMargin) }
            var early: [(ref: String, node: UINode)]?
            if let tree = await earlyRead(changes, pacer: patient ? settlePacer : earlyPacer, read: read) {
                let nodes = flatten(tree, place: place)
                var reply = result
                reply.settledMilliseconds = Int(Date().timeIntervalSince(started) * 1000)
                let shown = Settle.diff(before: original, after: nodes)
                reply.changes = Array(shown.prefix(40))
                reply.moreChanges = max(0, shown.count - 40)
                live.reply(reply)
                early = nodes
            }
            await wait.value
            settled = await read()
            if let early, let settled { live.send(Settle.diff(before: early, after: flatten(settled, place: place))) }
        } else if let changes {
            settled = await settlePacer.settle(changes, read: read, changed: changed).reading
        } else {
            try? await Task.sleep(for: fixedSettle)
            settled = await read()
        }
        guard let tree = settled else { return nil }
        result.settledMilliseconds = Int(Date().timeIntervalSince(started) * 1000)
        let changes = Settle.diff(before: original, after: flatten(tree, place: place))
        result.changes = Array(changes.prefix(40))
        result.moreChanges = max(0, changes.count - 40)
        return tree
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
            let names = (try await call(Self.action, "GetActions").first?.elements ?? []).map { $0.fields?.first?.string ?? "" }
            let index = names.firstIndex { !$0.contains(".") && ATSPIRoles.action($0) == wanted }
                ?? (wanted == "AXPress" ? names.firstIndex { !$0.isEmpty && !$0.contains(".") } : nil)
            guard let index else {
                if names.allSatisfy({ $0.isEmpty || $0.contains(".") }) {
                    throw RPCError(
                        code: RPCErrorCode.failed,
                        message: "\(name) offers no accessibility actions, as GTK 4 check buttons don't; it can only be clicked, which Linux desktop apps can't do yet."
                    )
                }
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) has no \(wanted == "AXPress" ? "press" : wanted) action.")
            }
            let done = try await call(Self.action, "DoAction", [.int32(Int32(index))]).first?.bool
            guard done != false else { throw RPCError(code: RPCErrorCode.failed, message: "\(name) refused the action.") }
        }

        /// Whether the element has keyboard focus now.
        func isFocused() async -> Bool {
            guard let words = try? await connection.call(bus, item.path, ATSPI.accessible, "GetState", timeout: ATSPI.timeout).first?.elements else {
                return false
            }
            return ATSPIStates(words: words.compactMap(\.int)).contains(.focused)
        }

        /// Gives the element keyboard focus, or for text whose toolkit can't grab focus (GTK 4),
        /// puts the caret at its end.
        func focus() async throws {
            if item.interfaces.contains(Self.component), (try? await call(Self.component, "GrabFocus").first?.bool) == true { return }
            if item.interfaces.contains(Self.text) {
                let end = (try? await property(Self.text, "CharacterCount").int) ?? 0
                if (try? await call(Self.text, "SetCaretOffset", [.int32(Int32(end))]).first?.bool) == true { return }
            }
            throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s app doesn't let it take focus on request.")
        }

        func scrollIntoView() async throws {
            guard item.interfaces.contains(Self.component) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) can't be scrolled to; scroll its list instead.")
            }
            let done = try? await call(Self.component, "ScrollTo", [.uint32(6)]).first?.bool
            guard done == true else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(item.name.isEmpty ? name : name)'s app doesn't scroll elements into view on request.")
            }
        }

        func setValue(_ value: String, current: RawNode) async throws -> String {
            if ATSPIRoles.checkable.contains(item.role) {
                let on = ["1", "on", "true", "yes", "checked"].contains(value.lowercased())
                if (current.value == "1") != on { try await doAction("AXPress") }
                return "set \(name) to \(on ? "on" : "off")"
            }
            if item.interfaces.contains(Self.editableText) {
                let done = try await call(Self.editableText, "SetTextContents", [.string(value)]).first?.bool
                guard done != false else { throw RPCError(code: RPCErrorCode.failed, message: "\(name) refused the text.") }
                return "set \(name) to “\(value)”"
            }
            if item.interfaces.contains(Self.value) {
                guard let number = Double(value) else {
                    throw RPCError(code: RPCErrorCode.invalidParams, message: "\(name) takes a number.")
                }
                try await setProperty(Self.value, "CurrentValue", .double(try await clamped(number)))
                return "set \(name) to \(value)"
            }
            throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s value can't be set; press it or type into it instead.")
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
            let shown = target.rounded() == target ? String(Int(target)) : String(target)
            return "\(steps > 0 ? "incremented" : "decremented") \(name) to \(shown)"
        }

        func clamped(_ number: Double) async throws -> Double {
            let low = try? await property(Self.value, "MinimumValue").double
            let high = try? await property(Self.value, "MaximumValue").double
            return min(max(number, low ?? -.infinity), high ?? .infinity)
        }

        /// Inserts text at the caret, or at the end when there's no caret.
        func insert(_ text: String) async throws {
            guard item.interfaces.contains(Self.editableText) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) doesn't take text through accessibility; type into it with the real keyboard (`type --real`, real=true).")
            }
            var position = (try? await property(Self.text, "CaretOffset").int) ?? -1
            if position < 0 { position = (try? await property(Self.text, "CharacterCount").int) ?? 0 }
            let done = try await call(
                Self.editableText, "InsertText", [.int32(Int32(position)), .string(text), .int32(Int32(text.count))]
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
            } else if let raw = try? await tree(of: place, limit: 8000) {
                let shaper = TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place))
                if params.element.ref != nil {
                    found = (try? await resolve(params.element, in: place, tree: raw)).map { shaper.makeNode($0, visible: $0.frame) }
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
