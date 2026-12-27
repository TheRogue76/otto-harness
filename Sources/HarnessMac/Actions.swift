import AppKit
import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// The element an action targets, read fresh.
struct ResolvedElement {
    var element: AXUIElement
    var raw: RawNode
    var visible: CGRect?
}

enum ElementResolver {
    /// How much of the window a search for a selector reads.
    static let searchLimits = ReadLimits(maxNodes: 8000, maxDepth: 80, timeBudget: 5)

    /// A ref, a selector, or (when allowed) the app's focused element; with `orWindow`, the window
    /// itself when accessibility knows of no focused element. `read`, a read of the window from
    /// `sharedRead`, is searched in place of a new one. `purpose` says whether the element will be
    /// acted on or read.
    static func resolve(
        _ selector: ElementSelector?, window: WindowService.Window, app: AppRef, allowFocused: Bool, orWindow: Bool = false,
        read: RawNode? = nil, purpose: ElementSearch.Purpose = .acting
    ) async throws -> ResolvedElement {
        let clip = window.space.frame
        if let ref = selector?.ref {
            let element = try Snapshotter.element(for: ref, app: app)
            if purpose == .acting, !window.isSimulator, !isAttached(element, app: app) {
                throw RPCError(code: RPCErrorCode.failed, message: RefAdvice.gone(ref, in: app.name))
            }
            return single(element, clip: clip)
        }
        if let selector, !selector.isEmpty {
            var hits = search(selector, window: window, in: read)
            if hits.isEmpty, window.isSimulator {
                let deadline = Date().addingTimeInterval(5)
                while hits.isEmpty, Date() < deadline {
                    try await Task.sleep(for: .milliseconds(400))
                    hits = search(selector, window: window)
                }
            }
            if hits.isEmpty, !window.isSimulator {
                hits = openMenuHits(selector, app: app)
            }
            return try pick(hits, selector: selector, app: app, purpose: purpose)
        }
        guard allowFocused else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Say which element: a ref, a label in double quotes or an identifier.")
        }
        if window.isSimulator {
            return try focusedOnSimulator(window: window, clip: clip)
        }
        let appElement = AX.application(app.pid)
        guard let focused = AX.element(appElement, "AXFocusedUIElement") else {
            if let holder = await BackgroundFocus.holder(in: window, of: app, isNeeded: !orWindow) { return single(holder, clip: clip) }
            if orWindow { return single(window.element, clip: clip) }
            throw RPCError(code: RPCErrorCode.failed, message: "\(app.name) has no focused element; focus <el> puts the focus in one.")
        }
        if let owner = AX.element(focused, "AXWindow"), !CFEqual(owner, window.element) {
            let other = AX.string(owner, "AXTitle") ?? "another window"
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(app.name)'s focused element is in “\(other)”, not in window \(window.info.id) “\(window.info.title)”. Put the focus in this window with focus <el>, or bring it forward with window activate, first."
            )
        }
        return single(focused, clip: clip)
    }

    /// The one element the hits mean, for `purpose`; throws when there's none or it's ambiguous.
    static func pick(
        _ hits: [ElementSearch.Hit], selector: ElementSelector, app: AppRef, purpose: ElementSearch.Purpose = .acting
    ) throws -> ResolvedElement {
        let registrar = Snapshotter.registrar(for: app)
        let hit = try ElementSearch.single(hits, selector: selector, purpose: purpose) { hit in
            let label = hit.raw.label ?? hit.raw.value ?? ""
            let place = hit.visible == nil ? " (not visible)" : ""
            return "\(registrar(hit.raw)) \(hit.raw.role.dropFirst(2).lowercased()) \"\(label.prefix(40))\"\(place)"
        }
        guard let element = hit.raw.element else {
            throw RPCError(code: RPCErrorCode.internalError, message: "matched element has no AX handle")
        }
        return ResolvedElement(element: element, raw: hit.raw, visible: hit.visible)
    }

    /// Matches for the selector in the target's content: in `read`, a read of it within
    /// `searchLimits`, or else in a new read.
    static func search(_ selector: ElementSelector, window: WindowService.Window, in read: RawNode? = nil) -> [ElementSearch.Hit] {
        ElementSearch.candidates(read ?? self.read(window), for: selector, clip: window.space.frame)
    }

    /// The target's content, read within `searchLimits` with rows out of view read last.
    static func read(_ window: WindowService.Window) -> RawNode {
        AXReader(searchLimits).read(window.content)
    }

    /// One read of the window for both the search for `selector` and the "before" capture, which
    /// `Settle.Capture.take(window:app:from:)` cuts from it; nil when the search wouldn't read the
    /// window: for a ref, no selector, text recognition, or a simulator's screen.
    static func sharedRead(for selector: ElementSelector?, window: WindowService.Window) -> RawNode? {
        guard let selector, selector.ref == nil, !selector.isEmpty, selector.ocr != true, !window.isSimulator else { return nil }
        return read(window)
    }

    /// The text field being edited on a simulator's screen.
    static func focusedOnSimulator(window: WindowService.Window, clip: CGRect) throws -> ResolvedElement {
        let raw = AXReader(maxNodes: 2000, maxDepth: 30, timeBudget: 2).read(window.content)
        var editing: RawNode?
        func visit(_ node: RawNode) {
            guard editing == nil else { return }
            if ["AXTextField", "AXTextArea", "AXSearchField"].contains(node.role) || node.subrole == "AXSearchField",
               node.focused == true || node.children.contains(where: { $0.label == "Clear text" }) {
                editing = node
                return
            }
            node.children.forEach(visit)
        }
        visit(raw)
        if editing == nil {
            var fields: [RawNode] = []
            func collect(_ node: RawNode) {
                if ["AXTextField", "AXTextArea"].contains(node.role) { fields.append(node) }
                node.children.forEach(collect)
            }
            collect(raw)
            if fields.count == 1 { editing = fields[0] }
        }
        guard let editing, let element = editing.element else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "Couldn't tell which field on the simulator is being edited; focus <el> puts the focus in one."
            )
        }
        return single(element, clip: clip)
    }

    /// Matches in the app's open menus (context menus aren't part of any window).
    static func openMenuHits(_ selector: ElementSelector, app: AppRef) -> [ElementSearch.Hit] {
        let everywhere = CGRect(x: -1_000_000, y: -1_000_000, width: 2_000_000, height: 2_000_000)
        return AX.children(AX.application(app.pid)).filter { AX.role($0) == "AXMenu" }.flatMap { menu in
            ElementSearch.candidates(AXReader(maxNodes: 400, maxDepth: 4, timeBudget: 1).read(menu), for: selector, clip: everywhere)
        }
    }

    /// Whether an element that still answers is in something its app shows: it names its window,
    /// its parents lead up to one, or it has the app's keyboard focus. A page in a tab that isn't
    /// showing and the contents of a closed sheet are in none.
    static func isAttached(_ element: AXUIElement, app: AppRef) -> Bool {
        if AX.attribute(element, "AXWindow") != nil { return true }
        let leadsUp = leadsToWindow(element, role: AX.role) { node in
            var value: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(node, "AXParent" as CFString, &value)
            if error == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() { return .parent(value as! AXUIElement) }
            return error == .cannotComplete ? .unknown : .none
        }
        if leadsUp { return true }
        return AX.element(AX.application(app.pid), "AXFocusedUIElement").map { CFEqual($0, element) } ?? false
    }

    /// What is above an element.
    enum Above<Element> {
        case parent(Element)
        /// Nothing: the element is the top of its tree.
        case none
        /// The app didn't say.
        case unknown
    }

    /// Whether the elements above `element` lead to a window, sheet, menu bar or the application;
    /// also true when the app doesn't say or there are more than 100.
    static func leadsToWindow<Element>(_ element: Element, role: (Element) -> String, above: (Element) -> Above<Element>) -> Bool {
        var current = element
        for _ in 0..<100 {
            if ["AXWindow", "AXSheet", "AXMenuBar", "AXApplication"].contains(role(current)) { return true }
            switch above(current) {
            case .parent(let parent): current = parent
            case .none: return false
            case .unknown: return true
            }
        }
        return true
    }

    static func single(_ element: AXUIElement, clip: CGRect) -> ResolvedElement {
        var raw = AXReader(maxNodes: 1, maxDepth: 0).read(element)
        raw.children = []
        return ResolvedElement(element: element, raw: raw, visible: visibleFrame(element, frame: raw.frame, clip: clip))
    }

    /// The part of `frame` not clipped by the window or any scroll area around the element.
    static func visibleFrame(_ element: AXUIElement, frame: CGRect?, clip: CGRect) -> CGRect? {
        guard var visible = frame?.visiblePart(in: clip) else { return nil }
        var current = AX.element(element, "AXParent")
        while let node = current, AX.role(node) != "AXWindow" {
            if AX.role(node) == "AXScrollArea", let area = AX.frame(node) {
                guard let inside = visible.visiblePart(in: area) else { return nil }
                visible = inside
            }
            current = AX.element(node, "AXParent")
        }
        return visible
    }
}

extension ActionService {
    public static func act(_ params: ActMethod.Params, context: ActionContext) async throws -> ActionResult {
        if params.target.androidDevice != nil { return try await AndroidService.act(params, context: context) }
        if params.action == .key, params.element == nil, params.target.simulatorDevice == nil {
            let app = try await MainActor.run { try AppResolver.resolve(params.target.app) }
            if (try? WindowService.resolve(params.target, app: app)) == nil {
                return try await keyWithoutWindow(params, app: app, context: context)
            }
        }
        if params.action == .chooseFile { return try await chooseFile(params, context: context) }
        let scrollDeadline = Date().addingTimeInterval(SimulatorScrolling.budget)
        let located = try await Settle.lookingAgain(in: params.target, context: context) {
            try await locate(params, context: context, scrollDeadline: scrollDeadline)
        }
        let (app, window, treeNotice, namedFocus) = (located.app, located.window, located.treeNotice, located.namedFocus)
        var (before, target, node) = (located.before, located.target, located.node)
        let name = describe(node)
        let isSecure = target.raw.subrole == "AXSecureTextField"
        let isPaste = params.action == .paste
        let sendsText = (isPaste || params.action == .type) && !window.isSimulator && !isSecure
        let sentText: String? = sendsText ? params.value : nil
        let textBefore = sendsText ? AX.value(target.element) : nil

        var via = "AX"
        var notices: [Notice] = [treeNotice, namedFocus].compactMap { $0 }
        let focusUnknown = params.element == nil && CFEqual(target.element, window.element)
        if focusUnknown {
            notices.append(Notice(
                kind: "focusUnknown",
                message: "Accessibility doesn't know what has focus in \(app.name), so the keys went to its window wherever the caret is; check the result."
            ))
        }
        var settle = true
        var settledInBackground: ActionResult?
        var borrowedClipboard: (snapshot: Clipboard.Snapshot, changeCount: Int, at: Date)?
        let performed: String
        var heldBefore: String?
        /// What the action's own result was read back as, and for a set the value it is read against.
        var setOutcome: SetValue.Outcome?
        var asked: String?
        var edits = false
        var foreground: RealInputSession?
        var menuTurn: UUID?
        var changes = await watchChanges(for: context.early, window: window, app: app)
        let focusBefore: Settle.FocusBefore? = window.isSimulator ? nil : Settle.FocusBefore(app: app)
        let mayBeAddress = [.setValue, .type].contains(params.action) && !params.real && !window.isSimulator
        let isAddressBar = mayBeAddress ? await AddressBar.holds(target.element, role: target.raw.role, app: app) : false
        switch params.action {
        case .press:
            if let action = try? pressAction(for: target, name: name) {
                if action == "AXShowMenu" || ["AXPopUpButton", "AXMenuButton"].contains(target.raw.role) {
                    let turn = try await context.takeTurn()
                    menuTurn = turn.token
                    if let notice = turn.notice { notices.append(notice) }
                }
                do {
                    try check(AX.perform(target.element, action), doing: "press \(name)", notices: &notices)
                } catch {
                    if let menuTurn { await context.endTurn(menuTurn) }
                    throw error
                }
                performed = action == "AXPress" ? "pressed \(name)" : "\(action.dropFirst(2).lowercased()) on \(name)"
                if target.raw.role == "AXMenuItem" { await Settle.waitForMenuToClose(target.element) }
            } else if let visible = target.visible {
                let point = CGPoint(x: visible.midX, y: visible.midY)
                if let cover = ClickTarget.cover(at: point, of: target.element, pid: app.pid) {
                    throw RPCError(
                        code: RPCErrorCode.failed,
                        message: "\(name) has no accessibility action, and \(ClickTarget.describe(cover)) covers it where it would be clicked, so nothing was pressed. Close or move what covers it, or press that instead if it's what you meant."
                    )
                }
                let gesture = BackgroundInput.Gesture.click(count: 1, button: .left)
                if let off = BackgroundInput.turnedOffNotice(gesture, at: point, in: window) {
                    notices.append(off)
                } else if BackgroundInput.routes(at: point, in: window) {
                    if let skipped = BackgroundInput.skipNotice(gesture, element: target.element, at: point, app: app) {
                        notices.append(skipped)
                    } else {
                        var probe = ActionResult(app: app, window: window.info, element: node, performed: "", via: "", notices: [])
                        if BackgroundInput.stands(await BackgroundInput.attempt(gesture, app: app, window: window, at: point, before: before, result: &probe)) {
                            settledInBackground = probe
                        } else {
                            notices.append(BackgroundInput.fallbackNotice(gesture))
                        }
                    }
                }
                if settledInBackground != nil {
                    settle = false
                    via = gesture.via
                } else {
                    await RealInputHooks.shared.willAct?(point, "click \(name)", context.owner, context.ownerName)
                    let session = try await RealInputSession.begin(app: app, window: window, context: context, keyboard: false)
                    if session.waited {
                        before = Settle.Capture.take(window: window, app: app)
                        changes = await watchChanges(for: context.early, window: window, app: app)
                    }
                    do { try await session.click(at: point) } catch { await session.end(); await session.finish(); throw error }
                    await session.end()
                    foreground = session
                    notices += session.notices
                    via = "real input"
                }
                performed = "clicked \(name) (it has no accessibility action)"
            } else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) has no accessibility action and isn't visible to click; scroll it into view first.")
            }
        case .setValue where setsWithoutText(target, onSimulator: window.isSimulator):
            let value = try required(params.value, "set needs a value")
            heldBefore = AX.value(target.element)
            let done: ControlActions.Done
            if ControlValue.switchRoles.contains(target.raw.role) {
                done = try await ControlActions.setSwitch(value, on: target, name: name, patience: window.isSimulator ? 3 : 1, notices: &notices)
            } else if ControlValue.numberRoles.contains(target.raw.role) {
                done = try await ControlActions.setNumber(value, on: target, name: name, onSimulator: window.isSimulator, context: context)
            } else {
                done = try await choose(value, in: target, name: name, window: window, app: app, context: context, turn: &menuTurn, notices: &notices)
            }
            if case .refused(let held)? = done.outcome {
                if let menuTurn { await context.endTurn(menuTurn) }
                throw SetValue.failure(name: name, role: target.raw.role, held: held)
            }
            (asked, setOutcome) = (done.isInValue ? done.asked : nil, done.outcome)
            performed = SetValue.performed(name: name, value: value, isSecure: false, outcome: setOutcome) + (done.wasSo ? ", as it was already" : "")
        case .setValue:
            let value = try required(params.value, "set needs a value")
            let isText = ["AXTextField", "AXTextArea", "AXComboBox"].contains(target.raw.role)
            if target.raw.role == "AXTextField", !window.isSimulator, cantBeEdited(
                hasFocus: hasKeyboardFocus(target.element, app: app), focusSettable: isSettable(target.element, "AXFocused"),
                rangeSettable: isSettable(target.element, "AXSelectedTextRange")
            ) {
                throw RPCError(
                    code: RPCErrorCode.failed,
                    message: "\(name) shows its text but can't be edited where it is: no cursor can be put in it. To change a name in a list, select it and send key return, then type, or set the field that takes the focus."
                )
            }
            if !window.isSimulator, !value.isEmpty { try FormattedEditor.check(target, name: name) }
            var wasChosen = false
            if isText, target.raw.focused != true, isSettable(target.element, "AXFocused") {
                try await BackgroundFocus.give(to: target.element, role: target.raw.role, app: app)
            }
            if window.isSimulator {
                try await setValueOnSimulator(value, on: target, name: name, window: window)
            } else {
                heldBefore = AX.value(target.element)
                try setValue(value, on: target, name: name)
                if isAddressBar { await AddressBar.dropCompletion(of: value, in: target.element) }
                if !isSecure {
                    asked = value
                    setOutcome = await outcome(ofSetting: value, on: target.element, before: heldBefore)
                    if case .refused? = setOutcome, target.raw.role == "AXComboBox", !value.isEmpty {
                        do {
                            let done = try await choose(
                                value, in: target, name: name, window: window, app: app, context: context, turn: &menuTurn, notices: &notices
                            )
                            (asked, setOutcome) = (done.isInValue ? done.asked : nil, done.outcome)
                            wasChosen = true
                        } catch where !ControlActions.isFinal(error) {}
                    }
                }
            }
            performed = SetValue.performed(name: name, value: value, isSecure: isSecure, outcome: setOutcome)
            if case .refused(let held)? = setOutcome {
                if let menuTurn { await context.endTurn(menuTurn) }
                throw SetValue.failure(name: name, role: target.raw.role, held: held)
            }
            edits = isText && !wasChosen && heldBefore != value
        case .focus where hasKeyboardFocus(target.element, app: app):
            setOutcome = .took
            performed = "focused \(name), which had the focus already"
        case .focus:
            let error = try await BackgroundFocus.give(to: target.element, role: target.raw.role, app: app)
            try check(error, doing: "focus \(name)", notices: &notices)
            for _ in 0..<15 {
                if hasKeyboardFocus(target.element, app: app) {
                    setOutcome = .took
                    break
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
            performed = "focused \(name)"
        case .select where params.option != nil:
            let option = params.option ?? ""
            guard !window.isSimulator else {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "select takes an option in Mac apps only; on a simulator, press \(name) and then the option.")
            }
            guard ControlActions.opens(target) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name) isn't a pop-up button, menu button or combo box, so it has no option to choose; select the row or item itself.")
            }
            heldBefore = AX.value(target.element)
            let done = try await choose(option, in: target, name: name, window: window, app: app, context: context, turn: &menuTurn, notices: &notices)
            if case .refused(let held)? = done.outcome {
                if let menuTurn { await context.endTurn(menuTurn) }
                throw SetValue.failure(name: name, role: target.raw.role, held: held)
            }
            (asked, setOutcome) = (done.isInValue ? done.asked : nil, done.outcome)
            performed = "chose “\(done.asked)” in \(name)" + (done.wasSo ? ", as it was already" : "")
        case .select:
            let selected = try await select(target, name: name, window: window, notices: &notices)
            performed = selected.performed
            if selected.isSelected { setOutcome = .took }
        case .chooseFile:
            return try await chooseFile(params, context: context)
        case .scrollTo where window.isSimulator:
            if SimulatorInput.inReach(target.visible, window: window) {
                performed = "\(name) was already in view"
                settle = false
            } else {
                if !(await SimulatorInput.scrollIntoView(target.element, window: window, deadline: scrollDeadline)) {
                    throw RPCError(code: RPCErrorCode.failed, message: "\(name) couldn't be scrolled onto the simulator's screen; use swipe instead.")
                }
                target = ElementResolver.single(target.element, clip: window.space.frame)
                node = elementNode(target, window: window, app: app)
                performed = "scrolled \(name) into view"
            }
        case .point where window.isSimulator:
            throw RPCError(code: RPCErrorCode.invalidParams, message: "point shows things in Mac apps only.")
        case .scrollTo, .point:
            let scrolled = AX.scrollIntoView(target.element)
            if scrolled != .actionUnsupported { try check(scrolled, doing: "scroll to \(name)", notices: &notices) }
            if await comesIntoView(target.element, window: window) {
                setOutcome = .took
            } else if let wheel = try await ScrollIntoView.withWheel(
                target.element, name: name, window: window, app: app, context: context, mayUseMouse: scrolled == .actionUnsupported
            ) {
                setOutcome = .took
                via = wheel.via
                foreground = wheel.session
                notices += wheel.notices + (wheel.session?.notices ?? [])
            }
            if params.action == .point { try await Pointing.shared.show(target.element, name: name, note: params.value, in: window) }
            performed = params.action == .point ? "pointed at \(name)" : "scrolled \(name) into view"
        case .type where window.isSimulator:
            let text = try required(params.value, "type needs text")
            if !params.real, isSettable(target.element, "AXValue") {
                let current = target.raw.value.flatMap { $0 == target.raw.placeholder ? nil : $0 } ?? ""
                try await setValueOnSimulator(current + text, on: target, name: name, window: window)
            } else {
                let point = try simulatorPoint(target, name: name)
                let session = try await RealInputSession.begin(app: app, window: window, context: context, keyboard: true)
                if session.waited {
                    before = Settle.Capture.take(window: window, app: app)
                    changes = await watchChanges(for: context.early, window: window, app: app)
                }
                do {
                    try await session.click(at: point)
                    try await Task.sleep(for: .milliseconds(400))
                    try await SimulatorInput.type(text, pid: app.pid)
                } catch {
                    await session.end()
                    await session.finish()
                    throw error
                }
                await session.end()
                foreground = session
                notices += session.notices
                via = "real input"
            }
            performed = TypedText.performed(text, into: name, isSecure: isSecure)
        case .type where params.real:
            let text = try required(params.value, "type needs text")
            if !focusUnknown, isSettable(target.element, "AXFocused") { _ = AX.set(target.element, "AXFocused", kCFBooleanTrue) }
            let session = try await RealInputSession.begin(app: app, window: window, context: context, keyboard: true)
            if session.waited {
                before = Settle.Capture.take(window: window, app: app)
                changes = await watchChanges(for: context.early, window: window, app: app)
            }
            do { try await session.type(text) } catch { await session.end(); await session.finish(); throw error }
            await session.end()
            foreground = session
            notices += session.notices
            via = "real input"
            performed = TypedText.performed(text, into: name, isSecure: isSecure)
        case .type:
            let text = try required(params.value, "type needs text")
            if params.element == nil {
                if let notice = try await focusNamedWindow(window, of: app, named: params.target.window != nil, context: context) { notices.append(notice) }
                try await checkKeyWindow(of: app, context: context, sending: "Typing without a field")
            }
            let isTyped = isAddressBar ? await AddressBar.type(text, into: target.element) : false
            if !isTyped, isSettable(target.element, "AXFocused") { try await BackgroundFocus.give(to: target.element, role: target.raw.role, app: app) }
            if isTyped || typeThroughAX(text, into: target) {
                via = "AX"
            } else {
                try await checkKeyWindow(of: app, context: context, sending: "The typed keys")
                postText(text, to: app.pid)
                via = "background keys"
            }
            performed = TypedText.performed(text, into: name, isSecure: isSecure)
        case .paste:
            let text = try required(params.value, "paste needs text")
            if window.isSimulator {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "paste isn't available on a simulator; use type, or device pasteboard set and paste in the app.")
            }
            if params.element != nil, isSettable(target.element, "AXFocused") { _ = AX.set(target.element, "AXFocused", kCFBooleanTrue) }
            let combo = try KeyCombo.parse("cmd+v", layout: await KeyLayout.current())
            let snapshot = try await MainActor.run { try Clipboard.save() }
            let changeCount = await MainActor.run { Clipboard.put(text) }
            let inFront = await AppControl.frontmostPID() == app.pid
            do {
                if params.real || (!window.info.hasSheet && !inFront) {
                    let session = try await RealInputSession.begin(app: app, window: window, context: context, keyboard: true)
                    if session.waited {
                        before = Settle.Capture.take(window: window, app: app)
                        changes = await watchChanges(for: context.early, window: window, app: app)
                    }
                    do { try await session.key(combo) } catch { await session.end(); await session.finish(); throw error }
                    await session.end()
                    foreground = session
                    notices += session.notices
                    via = "real input"
                } else {
                    if let panel = try await FilePanels.keyTarget(in: window, of: app) {
                        post(combo, to: panel)
                    } else {
                        if let notice = try await focusNamedWindow(window, of: app, named: params.target.window != nil, context: context) { notices.append(notice) }
                        try await checkKeyWindow(of: app, context: context, sending: "The paste")
                        post(combo, to: app.pid)
                    }
                    via = "background keys"
                }
            } catch {
                _ = await MainActor.run { Clipboard.restore(snapshot, ifStill: changeCount) }
                throw error
            }
            borrowedClipboard = (snapshot, changeCount, Date())
            performed = TypedText.performed(text, pasted: true, into: name, isSecure: isSecure)
        case .key where params.real:
            let combo = try KeyCombo.parse(try required(params.value, "key needs a combination, e.g. cmd+s"), layout: await KeyLayout.current())
            let session = try await RealInputSession.begin(app: app, window: window, context: context, keyboard: true)
            if session.waited {
                before = Settle.Capture.take(window: window, app: app)
                changes = await watchChanges(for: context.early, window: window, app: app)
            }
            do { try await session.key(combo) } catch { await session.end(); await session.finish(); throw error }
            await session.end()
            foreground = session
            notices += session.notices
            via = "real input"
            performed = "pressed \(combo.display) in \(app.name)"
        case .key where window.isSimulator:
            let combo = try KeyCombo.parse(try required(params.value, "key needs a combination, e.g. return"), layout: .us)
            via = try await keyOnSimulator(
                combo, at: target, name: name, app: app, window: window, context: context, notices: &notices, foreground: &foreground
            )
            performed = "pressed \(combo.display) in \(name)"
        case .key:
            let combo = try KeyCombo.parse(try required(params.value, "key needs a combination, e.g. cmd+s"), layout: await KeyLayout.current())
            if let panel = try await FilePanels.keyTarget(in: window, of: app) {
                post(combo, to: panel)
                notices.append(Notice(kind: "panel", message: "A file panel is open, so the keys went to its process."))
            } else {
                if let notice = try await focusNamedWindow(window, of: app, named: params.target.window != nil, context: context) { notices.append(notice) }
                try await checkKeyWindow(of: app, context: context, sending: combo.display)
                post(combo, to: app.pid)
            }
            via = "background keys"
            performed = "sent \(combo.display) to \(app.name)"
            if params.target.window == nil, !window.info.focused, !window.info.hasSheet, !holdsTheKeys(window, of: app) {
                notices.append(Notice(kind: "keyWindow", message: "Keys go to \(app.name)'s focused window, which isn't window \(window.info.id) “\(window.info.title)”."))
            }
            let frontmost = await AppControl.frontmostPID()
            if frontmost != app.pid, !combo.flags.isEmpty {
                notices.append(Notice(kind: "notFrontmost", message: "\(app.name) isn't frontmost; many shortcuts only reach the frontmost window. If nothing changed, choose the command from the app's menu instead."))
            }
        }

        let isBorrowed = KeyLoan.current?.isOut == true
        if isBorrowed, via == "background keys" { await untilTaken(sentText, by: target.element, before: textBefore, app: app) }
        notices += KeyLoan.current?.giveBack() ?? []
        var result = ActionResult(app: app, window: window.info, element: node, performed: performed, via: via, notices: notices)
        if isAddressBar, let held = AX.value(target.element) ?? params.value,
           let waiting = AddressBar.notLoaded(held, minimized: window.info.minimized) {
            result.notices.append(waiting)
            ActionEffect.judge(&result, step: .element(params.action), checked: false)
            edits = false
        }
        if let setOutcome, setOutcome != .unread { ActionEffect.judge(&result, step: .element(params.action), checked: false, outcome: setOutcome) }
        if let hit = node.hit {
            let global = window.space.global(hit)
            result.screenPoint = Point(x: global.x, y: global.y)
        }
        if settle {
            if let sentText, via != "AX", await arrives(sentText, in: target.element, before: textBefore) {
                setOutcome = .took
                ActionEffect.judge(&result, step: .element(params.action), checked: false, outcome: setOutcome)
            }
            let outcome = setOutcome
            let element = target.element
            await Settle.finish(
                &result, before: before, window: window, app: app, changes: changes, early: context.early, focusBefore: isBorrowed ? nil : focusBefore,
                acted: window.isSimulator ? nil : Settle.Acted(element: element, before: node), focus: Settle.FocusMeaning(params.action),
                noting: { early in
                    if edits { ActionEffect.noteEditing(&early, outcome: outcome, text: AX.value(element)) }
                    guard let sentText, let value = AX.value(element), value != textBefore else { return }
                    if let notice = TypedText.notice(typed: sentText, pasted: isPaste, field: name, value: value) { early.notices.append(notice) }
                }
            )
            if let asked, let first = setOutcome, first != .unread, let now = AX.value(target.element) {
                let last = SetValue.outcome(asked: asked, before: heldBefore, now: now)
                if case .refused(let held) = last { result.notices.append(SetValue.reverted(to: held, role: target.raw.role)) }
                if last != first, let value = params.option ?? params.value {
                    result.performed = SetValue.performed(name: name, value: value, isSecure: isSecure, outcome: last)
                }
                setOutcome = last
            }
            if edits { ActionEffect.noteEditing(&result, outcome: setOutcome, text: AX.value(target.element)) }
            if let sentText {
                if context.early?.wait.isCut == true, setOutcome != .took { _ = await arrives(sentText, in: element, before: textBefore) }
                let notice = AX.value(element).flatMap { TypedText.notice(typed: sentText, pasted: isPaste, field: name, value: $0) }
                if let notice { result.notices.append(notice) }
            }
        }
        if let borrowed = borrowedClipboard {
            let sincePaste = Date().timeIntervalSince(borrowed.at)
            let hasTaken = setOutcome == .took || ActionEffect.changed(result, focusConfirms: false)
            if !hasTaken, sincePaste < 0.5 { try? await Task.sleep(for: .seconds(0.5 - sincePaste)) }
            if await !MainActor.run(body: { Clipboard.restore(borrowed.snapshot, ifStill: borrowed.changeCount) }) {
                result.notices.append(Notice(
                    kind: "clipboardChanged", message: "The clipboard changed while pasting, so it was left as it is now instead of being put back."
                ))
            }
        }
        if let settledInBackground {
            result.changes = settledInBackground.changes
            result.moreChanges = settledInBackground.moreChanges
            result.settledMilliseconds = settledInBackground.settledMilliseconds
            result.notices += settledInBackground.notices
        }
        if let sentText {
            let hasChanged = ActionEffect.changed(result, focusConfirms: false)
            result.notices += fieldNotices(typed: sentText, target: target, window: window, changed: hasChanged)
        }
        if !settle, settledInBackground == nil {
            result.effect = "confirmed"
        } else {
            ActionEffect.judge(&result, step: .element(params.action), checked: true, outcome: setOutcome)
        }
        if let menuTurn {
            await context.endTurn(menuTurn, holdingMenuOf: app.pid)
        }
        context.early?.conclude(result)
        if let notice = await foreground?.finish(handingOn: context.early?.wait.isCutForRealInput == true) {
            result.notices.append(notice)
        }
        return result
    }

    /// What an action found before it acts.
    struct Located {
        var app: AppRef
        var window: WindowService.Window
        /// The window as it was before the action.
        var before: Settle.Capture
        var target: ResolvedElement
        /// The element as the result names it.
        var node: UINode
        var treeNotice: Notice?
        var namedFocus: Notice?
    }

    /// Finds the app, the window and the element an action names, claims the window and reads it
    /// before anything is done to it; an error when one isn't there or the element is disabled.
    static func locate(_ params: ActMethod.Params, context: ActionContext, scrollDeadline: Date) async throws -> Located {
        let (app, window) = try await TargetResolver.resolve(TargetResolver.target(params.target, holding: params.element?.ref))
        try OwnUI.refuse(app)
        try await context.claim(window, app: app)
        let treeNotice = try await Snapshotter.prepare(window, app: app)
        let windowRead = ElementResolver.sharedRead(for: params.element, window: window)
        let before = Settle.Capture.take(window: window, app: app, from: windowRead)
        if params.element?.ocr == true {
            throw RPCError(
                code: RPCErrorCode.invalidParams,
                message: "Text found by OCR isn't an accessibility element, so it can't be pressed or edited; click it with the pointer instead."
            )
        }
        let allowFocused = [.type, .key, .paste].contains(params.action)
        let namedFocus = allowFocused && params.element == nil && !params.real && !window.isSimulator && !context.isDryRun
            ? try await focusNamedWindow(window, of: app, named: params.target.window != nil, context: context) : nil
        let target: ResolvedElement
        if window.isSimulator, let selector = params.element, selector.ref == nil, !selector.isEmpty {
            target = try await SimulatorScrolling.reveal(selector, window: window, app: app, deadline: scrollDeadline)
        } else {
            target = try await ElementResolver.resolve(
                params.element, window: window, app: app, allowFocused: allowFocused,
                orWindow: params.element == nil && (params.action == .key || (params.real && [.type, .paste].contains(params.action))),
                read: windowRead
            )
        }
        AX.setTimeout(target.element, seconds: window.isSimulator ? 8 : 2)
        let node = elementNode(target, window: window, app: app)
        let needsEnabled: Set<ElementAction> = [.press, .setValue, .select, .type]
        if needsEnabled.contains(params.action), target.raw.enabled == false {
            throw RPCError(code: RPCErrorCode.disabled, message: "\(describe(node)) is disabled, so nothing happened.")
        }
        let step = asked(params, node: node, app: app)
        if try await context.ask(before: step) {
            let again = try await locate(params, context: context.answered, scrollDeadline: scrollDeadline)
            guard asked(params, node: again.node, app: again.app) == step else { throw ActionContext.outdated(step) }
            return again
        }
        return Located(app: app, window: window, before: before, target: target, node: node, treeNotice: treeNotice, namedFocus: namedFocus)
    }

    /// The step an action is, for asking the user before it.
    static func asked(_ params: ActMethod.Params, node: UINode, app: AppRef) -> AskedStep {
        let label = node.label ?? ""
        let isSecure = node.subrole == "AXSecureTextField"
        let action: AskedStep.Action = switch params.action {
        case .press: .press
        case .type, .paste, .setValue: .text(params.value ?? "")
        case .key: .key(params.value ?? "")
        case .scrollTo, .focus, .point: .look
        default: .other("Choose \(params.value.map { "“\($0)”" } ?? "“\(label)”") in \(app.name)?")
        }
        return AskedStep(action, label: label, name: describe(node), isSecure: isSecure, app: app)
    }

    /// An element as a result names it.
    static func elementNode(_ target: ResolvedElement, window: WindowService.Window, app: AppRef) -> UINode {
        TreeShaper(space: window.space, maxNodes: 1, maxDepth: 0, ref: Snapshotter.registrar(for: app)).makeNode(target.raw, visible: target.visible)
    }

    /// Whether `element` comes to hold `text`, sent to it as keys, reading its value while it goes on
    /// changing, for up to 1 s: until it has stayed the same for 150 ms, or for 120 ms when it never
    /// changed from `before`. False when it held the text already or its value can't be read.
    static func arrives(_ text: String, in element: AXUIElement, before: String?) async -> Bool {
        guard before?.contains(text) != true else { return false }
        let started = Date()
        var last = before
        var changed = started
        while Date().timeIntervalSince(started) < 1 {
            guard let now = AX.value(element) else { return false }
            if now.contains(text) { return true }
            if now != last { (last, changed) = (now, Date()) }
            if Date().timeIntervalSince(changed) > (last == before ? 0.12 : 0.15) { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// A watch on the accessibility notifications the app posts from now, for `Settle.finish` to
    /// pace the early reply by; nil without an `early` to give, on a simulator's window, or when
    /// the app can't be observed.
    static func watchChanges(for early: EarlyReply?, window: WindowService.Window, app: AppRef) async -> ChangeWatch? {
        guard early != nil, !window.isSimulator else { return nil }
        return await AXChanges.shared.watch(app.pid)
    }

    /// What typing into a field showed when the window's tree didn't: the field's value holds the
    /// text, or it can't be read; and whether the field is outside the tree `find` reads.
    static func fieldNotices(typed text: String, target: ResolvedElement, window: WindowService.Window, changed: Bool) -> [Notice] {
        var notices: [Notice] = []
        var current = AX.element(target.element, "AXParent")
        var inside = CFEqual(target.element, window.content)
        var depth = 0
        while !inside, let parent = current, depth < 100 {
            if CFEqual(parent, window.content) || CFEqual(parent, window.element) { inside = true }
            current = AX.element(parent, "AXParent")
            depth += 1
        }
        if !inside {
            notices.append(Notice(
                kind: "outsideTree",
                message: "The field that took the text isn't inside the window that find and look read (a sheet or popover macOS keeps apart, perhaps), so they can't see it; type reaches it, as here."
            ))
        }
        guard !changed else { return notices }
        if let value = AX.value(target.element) {
            if value.contains(text) {
                notices.append(Notice(kind: "fieldHoldsText", message: "Nothing else in the window changed, but the field's value now holds the text."))
            }
        } else {
            notices.append(Notice(kind: "fieldUnreadable", message: "This field's value can't be read."))
        }
        return notices
    }

    /// Presses a key on the simulator: the software keyboard's own key through AX when it shows
    /// one, else a real tap on the element (so Device Hub passes keys to the simulator) and the key.
    static func keyOnSimulator(
        _ combo: KeyCombo, at target: ResolvedElement, name: String, app: AppRef, window: WindowService.Window,
        context: ActionContext, notices: inout [Notice], foreground: inout RealInputSession?
    ) async throws -> String {
        if combo.flags.isEmpty, let key = SimulatorInput.softwareKey(for: combo, in: window) {
            try check(AX.perform(key, "AXPress"), doing: "press \(combo.display)", notices: &notices)
            return "AX (the on-screen keyboard)"
        }
        let point = try simulatorPoint(target, name: name)
        let session = try await RealInputSession.begin(app: app, window: window, context: context, keyboard: true)
        do {
            try await session.click(at: point)
            try await Task.sleep(for: .milliseconds(300))
            post(combo, to: app.pid)
        } catch {
            await session.end()
            await session.finish()
            throw error
        }
        await session.end()
        foreground = session
        notices += session.notices
        return "real input"
    }

    /// Sets a value on the simulator, waiting out the pauses iOS takes (its keyboard's first start
    /// on a new simulator) and checking the value landed before trying once more.
    static func setValueOnSimulator(_ value: String, on target: ResolvedElement, name: String, window: WindowService.Window) async throws {
        guard isSettable(target.element, "AXValue") else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s value can't be set directly; focus it and write type real \"<text>\", or press it.")
        }
        for _ in 0..<2 {
            let error = AX.set(target.element, "AXValue", value as CFString)
            if error == .success { return }
            guard error == .cannotComplete else {
                throw RPCError(code: RPCErrorCode.failed, message: "Couldn't set \(name) (AX error \(error.rawValue)).")
            }
            _ = await SimulatorScreens.waitForContent(window, timeout: 15)
            if AX.value(target.element) == value { return }
        }
        throw RPCError(code: RPCErrorCode.failed, message: "The simulator didn't take the new value of \(name); look and try again.")
    }

    /// Where to tap an element on the simulator's screen.
    static func simulatorPoint(_ target: ResolvedElement, name: String) throws -> CGPoint {
        guard let visible = target.visible else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(name) isn't on the simulator's screen; use scroll-to first.")
        }
        return CGPoint(x: visible.midX, y: visible.midY)
    }

    /// Sends a key to an app that has no window, and says which it opened.
    static func keyWithoutWindow(_ params: ActMethod.Params, app: AppRef, context: ActionContext) async throws -> ActionResult {
        let combo = try KeyCombo.parse(try required(params.value, "key needs a combination, e.g. cmd+s"), layout: await KeyLayout.current())
        let listed: [WindowService.Window] = (try? WindowService.windows(of: app)) ?? []
        post(combo, to: app.pid)
        var result = ActionResult(app: app, window: nil, element: nil, performed: "sent \(combo.display) to \(app.name)", via: "background keys")
        await Settle.finishWithoutWindow(&result, app: app, besides: Set(listed.map(\.info.id)), early: context.early)
        ActionEffect.judge(&result, step: .element(.key), checked: true)
        return result
    }

    /// The best "do it" action an element offers.
    static func pressAction(for target: ResolvedElement, name: String) throws -> String {
        if let action = pressActionName(actions: target.raw.actions, role: target.raw.role) { return action }
        let offered = target.raw.actions.isEmpty ? "none" : target.raw.actions.joined(separator: ", ")
        throw RPCError(code: RPCErrorCode.failed, message: "\(name) can't be pressed (its actions: \(offered)).")
    }

    /// The AX action that presses an element with these actions and role, or nil when only a
    /// click would; showing a menu only counts for elements that are menu or pop-up buttons.
    static func pressActionName(actions: [String], role: String) -> String? {
        if let action = ["AXPress", "AXConfirm", "AXPick", "AXOpen"].first(where: actions.contains) { return action }
        if actions.contains("AXShowMenu"), ["AXMenuButton", "AXPopUpButton"].contains(role) { return "AXShowMenu" }
        return nil
    }

    /// The AX action that selects an element by pressing it, as tabs and radio buttons are; nil
    /// when it has none, since confirming, opening or showing a menu doesn't select.
    static func selectPressActionName(actions: [String]) -> String? {
        ["AXPress", "AXPick"].first(where: actions.contains)
    }

    /// What `select` needs to know of an element above the one it was asked to select.
    struct SelectionLink: Equatable {
        var role: String
        /// Whether the element's `AXSelected` can be set.
        var selectable: Bool
        /// The attribute through which its selected children can be set, if any.
        var chooser: String?
    }

    /// One way to select an element through what holds it.
    enum SelectionRoute: Equatable {
        /// Select the row at this index among the links.
        case row(Int)
        /// Set the selected children of the container at this index among the links to one of
        /// the elements between it and the element (`candidates`).
        case children(Int, attribute: String)
    }

    /// The ways to select an element through the elements above it, given nearest first, in the
    /// order to try them: the nearest row whose `AXSelected` can be set, then the nearest
    /// container whose selected children can be set.
    static func selectionRoutes(_ links: [SelectionLink]) -> [SelectionRoute] {
        var routes: [SelectionRoute] = []
        if let row = links.firstIndex(where: { $0.role == "AXRow" && $0.selectable }) {
            routes.append(.row(row))
        }
        if let index = links.firstIndex(where: { $0.chooser != nil }), let attribute = links[index].chooser {
            routes.append(.children(index, attribute: attribute))
        }
        return routes
    }

    /// The elements a `.children(index, …)` route tries as the container's one selected child,
    /// nearest first: the element itself, then each element above it below the container.
    static func candidates<Element>(_ element: Element, above: [Element], holder index: Int) -> [Element] {
        [element] + above.prefix(index)
    }

    /// Up to `limit` elements above `element`, nearest first, stopping below the window and the
    /// application.
    static func ancestors(of element: AXUIElement, below window: AXUIElement, limit: Int = 6) -> [AXUIElement] {
        var found: [AXUIElement] = []
        var current = AX.element(element, "AXParent")
        while let node = current, found.count < limit, !CFEqual(node, window), !["AXWindow", "AXApplication"].contains(AX.role(node)) {
            found.append(node)
            current = AX.element(node, "AXParent")
        }
        return found
    }

    /// What `select` needs to know of `element`, an element above the one it selects.
    static func selectionLink(_ element: AXUIElement) -> SelectionLink {
        let role = AX.role(element)
        return SelectionLink(
            role: role,
            selectable: role == "AXRow" && isSettable(element, "AXSelected"),
            chooser: ["AXSelectedRows", "AXSelectedChildren"].first { isSettable(element, $0) }
        )
    }

    /// Sets `AXSelected` on `element`: the set's error, and whether the element then reads as
    /// selected (or doesn't say), read again after 200 ms when it didn't at once.
    static func setSelected(_ element: AXUIElement) async -> (error: AXError, selected: Bool) {
        let error = AX.set(element, "AXSelected", kCFBooleanTrue)
        guard error == .success || error == .cannotComplete else { return (error, false) }
        if (AX.attribute(element, "AXSelected") as? Bool) == false {
            try? await Task.sleep(for: .milliseconds(200))
            if (AX.attribute(element, "AXSelected") as? Bool) == false { return (error, false) }
        }
        return (error, true)
    }

    /// Sets `child` as the one selected child of `holder` through `attribute`: the set's error,
    /// and whether `attribute` then holds it, read again after 200 ms when it didn't at once.
    static func setSelectedChild(_ child: AXUIElement, of holder: AXUIElement, attribute: String) async -> (error: AXError, selected: Bool) {
        let error = AX.set(holder, attribute, [child] as CFArray)
        guard error == .success || error == .cannotComplete else { return (error, false) }
        if AX.elements(holder, attribute).contains(where: { CFEqual($0, child) }) { return (error, true) }
        try? await Task.sleep(for: .milliseconds(200))
        return (error, AX.elements(holder, attribute).contains(where: { CFEqual($0, child) }))
    }

    /// Makes one of `candidates` the one selected child of `holder` through `attribute`, trying
    /// them in order and stopping at the first that `attribute` then holds: that set's error, or
    /// nil when none took, in which case `attribute` is put back to what it held before.
    static func setSelectedChild(among candidates: [AXUIElement], of holder: AXUIElement, attribute: String) async -> AXError? {
        let saved = AX.attribute(holder, attribute)
        var touched = false
        for candidate in candidates {
            let outcome = await setSelectedChild(candidate, of: holder, attribute: attribute)
            if outcome.selected { return outcome.error }
            touched = touched || outcome.error == .success || outcome.error == .cannotComplete
        }
        if touched, let saved { AX.set(holder, attribute, saved) }
        return nil
    }

    /// Selects `target`, or else what holds it, and says what was selected: the element itself
    /// when its `AXSelected` can be set, then the nearest row above it whose `AXSelected` can be
    /// set, then the nearest container above it whose selected children can be set to the element
    /// or one above it (its selection put back when none takes), then a press for tabs and radio
    /// buttons; throws when none of them selected anything. `isSelected` says whether it was seen
    /// to be selected afterwards, also when it was before.
    static func select(
        _ target: ResolvedElement, name: String, window: WindowService.Window, notices: inout [Notice]
    ) async throws -> (performed: String, isSelected: Bool) {
        if isShownSelected(target.element) { return ("selected \(name), as it was already", true) }
        var stayedUnselected = false
        if isSettable(target.element, "AXSelected") {
            let outcome = await setSelected(target.element)
            if outcome.selected {
                try check(outcome.error, doing: "select \(name)", notices: &notices)
                return ("selected \(name)", isShownSelected(target.element))
            }
            stayedUnselected = true
        }
        let above = ancestors(of: target.element, below: window.element)
        let routes = selectionRoutes(above.map { selectionLink($0) })
        for route in routes {
            switch route {
            case .row(let index):
                let outcome = await setSelected(above[index])
                if outcome.selected {
                    try check(outcome.error, doing: "select the row holding \(name)", notices: &notices)
                    return ("selected the row holding \(name)", isShownSelected(above[index]))
                }
                stayedUnselected = true
            case .children(let index, attribute: let attribute):
                let tried = candidates(target.element, above: above, holder: index)
                if let error = await setSelectedChild(among: tried, of: above[index], attribute: attribute) {
                    try check(error, doing: "select \(name)", notices: &notices)
                    return ("selected \(name)", true)
                }
            }
        }
        if let action = selectPressActionName(actions: target.raw.actions) {
            try check(AX.perform(target.element, action), doing: "select \(name)", notices: &notices)
            for _ in 0..<10 where !isShownSelected(target.element) { try? await Task.sleep(for: .milliseconds(20)) }
            return ("selected \(name)", isShownSelected(target.element))
        }
        if stayedUnselected {
            throw RPCError(code: RPCErrorCode.failed, message: "\(name) says it can be selected, but stayed unselected; click it instead.")
        }
        let offered = target.raw.actions.isEmpty ? "none" : target.raw.actions.map { $0.replacingOccurrences(of: "AX", with: "").lowercased() }.joined(separator: ", ")
        throw RPCError(code: RPCErrorCode.failed, message: "\(name) can't be selected through accessibility (its actions: \(offered)); click it instead.")
    }

    /// Whether `element` says it is selected: by its `AXSelected`, or a tab or radio button by its
    /// value.
    static func isShownSelected(_ element: AXUIElement) -> Bool {
        if (AX.attribute(element, "AXSelected") as? Bool) == true { return true }
        return AX.role(element) == "AXRadioButton" && AX.value(element) == "1"
    }

    /// Whether `set-value` sets this element some other way than by giving it a text: a switch, a
    /// number that isn't typed, or a button with a menu. On a simulator only those it can step or
    /// press.
    static func setsWithoutText(_ target: ResolvedElement, onSimulator: Bool) -> Bool {
        let role = target.raw.role
        if ControlValue.switchRoles.contains(role) { return true }
        if ControlValue.numberRoles.contains(role) { return !onSimulator || target.raw.actions.contains("AXIncrement") }
        return ControlValue.menuRoles.contains(role) && !onSimulator
    }

    /// `ControlActions.choose` during a turn with the menus, which only one agent opens at a time;
    /// `turn` is set while it lasts, for the caller to end once the window has settled.
    static func choose(
        _ option: String, in target: ResolvedElement, name: String, window: WindowService.Window, app: AppRef, context: ActionContext,
        turn: inout UUID?, notices: inout [Notice]
    ) async throws -> ControlActions.Done {
        let granted = try await context.takeTurn()
        if let notice = granted.notice { notices.append(notice) }
        do {
            let done = try await ControlActions.choose(option, in: target, name: name, window: window, app: app, context: context)
            turn = granted.token
            return done
        } catch {
            await context.endTurn(granted.token)
            throw error
        }
    }

    /// Whether some of `element` shows in its window within 400 ms, for an app that scrolls to it
    /// a little at a time.
    static func comesIntoView(_ element: AXUIElement, window: WindowService.Window) async -> Bool {
        for _ in 0..<8 {
            if ScrollIntoView.isInView(element, window: window) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// Whether a text field is one no editing reaches, so `set-value` refuses it rather than set a
    /// value the app may never take: it doesn't have the keyboard focus, and neither its focus nor
    /// its selected range can be set, as with Finder's name field in a list row.
    static func cantBeEdited(hasFocus: Bool, focusSettable: Bool, rangeSettable: Bool) -> Bool {
        !hasFocus && !focusSettable && !rangeSettable
    }

    /// Whether keys posted to the app reach `window` though it isn't the app's focused window: it
    /// is the app's main window and no window of the app is focused, or the focused one is minor
    /// (small and untitled). Finder's rename editor leaves the app with no focused window at all.
    static func holdsTheKeys(_ window: WindowService.Window, of app: AppRef) -> Bool {
        let windows = (try? WindowService.windows(of: app)) ?? []
        guard windows.contains(where: { $0.info.id == window.info.id && $0.info.main }) else { return false }
        guard let focused = windows.first(where: { $0.info.focused }) else { return true }
        return Settle.isMinor(focused.info)
    }

    /// Whether `element` has the app's keyboard focus: it is the app's focused element, or says
    /// it has the focus.
    static func hasKeyboardFocus(_ element: AXUIElement, app: AppRef) -> Bool {
        if let focused = AX.element(AX.application(app.pid), "AXFocusedUIElement"), CFEqual(focused, element) { return true }
        return (AX.attribute(element, "AXFocused") as? Bool) == true
    }

    /// What `element` made of being set to `asked`, reading its value until it holds that, 100 ms
    /// after it changed to something else, or for `patience` seconds while it stays as it was
    /// `before`.
    static func outcome(ofSetting asked: String, on element: AXUIElement, before: String?, patience: TimeInterval = 1) async -> SetValue.Outcome {
        let started = Date()
        var changed: Date?
        while true {
            let now = AX.value(element)
            let outcome = SetValue.outcome(asked: asked, before: before, now: now)
            if outcome == .took || outcome == .unread { return outcome }
            if changed == nil, now != before { changed = Date() }
            if let changed, Date().timeIntervalSince(changed) >= 0.1 { return outcome }
            guard Date().timeIntervalSince(started) < patience else { return outcome }
            try? await Task.sleep(for: .milliseconds(Date().timeIntervalSince(started) < 0.2 ? 10 : 40))
        }
    }

    /// Sets the element's text through accessibility.
    static func setValue(_ value: String, on target: ResolvedElement, name: String) throws {
        guard isSettable(target.element, "AXValue") else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s value can't be set directly; try type or press.")
        }
        let error = AX.set(target.element, "AXValue", value as CFString)
        guard error == .success else {
            throw RPCError(code: RPCErrorCode.failed, message: "Couldn't set \(name) (AX error \(error.rawValue)).")
        }
    }

    /// Inserts text at the insertion point of the element, which has the focus, through accessibility;
    /// false when the app doesn't take it that way.
    static func typeThroughAX(_ text: String, into target: ResolvedElement) -> Bool {
        guard isSettable(target.element, "AXSelectedText") else { return false }
        let before = AX.value(target.element)
        guard AX.set(target.element, "AXSelectedText", text as CFString) == .success else { return false }
        for _ in 0..<5 where AX.value(target.element) == before {
            Thread.sleep(forTimeInterval: 0.04)
        }
        return AX.value(target.element) != before
    }

    /// Makes a named window the app's focused window before keys are posted to the app, since
    /// background keys go to its focused window; refuses when it can't, so they don't land elsewhere.
    /// Leaves things as they are when the window already holds the keys (`holdsTheKeys`): it is
    /// the app's main window and no window is focused or the focused one is minor, as while
    /// Finder's rename editor is open, which taking the focus would close.
    static func focusNamedWindow(_ window: WindowService.Window, of app: AppRef, named: Bool, context: ActionContext) async throws -> Notice? {
        guard named, !window.info.hasSheet, WindowService.focusedWindowID(of: app) != window.info.id, !holdsTheKeys(window, of: app) else { return nil }
        let isBorrowed = try await KeyLoan.take(for: window, of: app, context: context)
        _ = AX.set(window.element, "AXMain", kCFBooleanTrue)
        _ = AX.set(window.element, "AXFocused", kCFBooleanTrue)
        for _ in 0..<10 {
            if WindowService.focusedWindowID(of: app) == window.info.id {
                return isBorrowed ? nil : Notice(kind: "keyWindow", message: "Made window \(window.info.id) “\(window.info.title)” \(app.name)'s focused window first, since keys go to its focused window.")
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        throw RPCError(
            code: RPCErrorCode.failed,
            message: "Keys go to \(app.name)'s focused window, and window \(window.info.id) “\(window.info.title)” couldn't be made its focused window, so nothing was sent. Bring it forward with window activate first, or put the text in a field with set <el> <text>."
        )
    }

    /// Waits until the app has taken the keys posted to it, before its keys go to another window: text
    /// until `element` holds it, anything else until the app has answered twice since.
    static func untilTaken(_ text: String?, by element: AXUIElement, before: String?, app: AppRef) async {
        if let text, await arrives(text, in: element, before: before) { return }
        for _ in 0..<2 {
            try? await Task.sleep(for: .milliseconds(60))
            _ = WindowService.focusedWindowID(of: app)
        }
    }

    /// Refuses keystrokes that would land in a window another agent session is working in:
    /// background keys go to the app's focused window, whatever window the action named.
    static func checkKeyWindow(of app: AppRef, context: ActionContext, sending what: String) async throws {
        guard context.owner != ActionContext.unattended.owner, let id = WindowService.focusedWindowID(of: app),
              let holder = await WindowClaims.shared.holder(of: WindowClaims.key(window: id), besides: context.owner) else { return }
        throw RPCError(
            code: RPCErrorCode.windowClaimed,
            message: "\(what) would go to \(app.name)'s focused window, \(holder.place), where \(holder.ownerName) is working. Put the text in a field with set <el> <text>, bring your own window forward first (window activate), or use press or menu."
        )
    }

    /// Sends text as key events to the app's focused element.
    static func postText(_ text: String, to pid: pid_t) {
        let source = CGEventSource(stateID: .privateState)
        for unit in text.utf16 {
            for keyDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: keyDown)
                var character = unit
                event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &character)
                event?.postToPid(pid)
            }
        }
    }

    static func post(_ combo: KeyCombo, to pid: pid_t) {
        let source = CGEventSource(stateID: .privateState)
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: keyDown)
            event?.flags = combo.flags
            event?.postToPid(pid)
        }
    }

    static func isSettable(_ element: AXUIElement, _ attribute: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success && settable.boolValue
    }

    /// Throws for an AX error, except "cannot complete", which becomes a notice.
    static func check(_ error: AXError, doing what: String, notices: inout [Notice]) throws {
        switch error {
        case .success:
            return
        case .cannotComplete:
            notices.append(Notice(kind: "unconfirmed", message: "The app didn't confirm “\(what)”; it may be showing a dialog. Check the changes below."))
        default:
            throw RPCError(code: RPCErrorCode.failed, message: "Couldn't \(what) (AX error \(error.rawValue)).")
        }
    }

}

extension Settle {
    struct Capture {
        var nodes: [(ref: String, node: UINode)]
        var windowIDs: [UInt32: String]
        /// Every element read, in view or not, as content and state; nil when the read was cut short.
        var contents: [String]? = nil
        /// Windows small and untitled enough to be tooltips, which don't count as opening or closing.
        var minorWindowIDs: Set<UInt32> = []
        /// The element each of `nodes` is in, by their refs.
        var parents: [String: String] = [:]
        /// Whether the tree read holds a web page (an `AXWebArea`).
        var hasPage = false

        /// How much of the window a capture reads, rows out of view left out.
        static let limits = ReadLimits(maxNodes: 3000, maxDepth: 60, timeBudget: 1.5)

        /// The window as it is now; from `read`, a read of it within limits that cover `limits`,
        /// cut down to what a capture reads, instead of reading it again.
        static func take(window: WindowService.Window, app: AppRef, from read: RawNode? = nil) -> Capture {
            let raw = read?.narrowed(to: limits) ?? AXReader(limits, rowsOutOfView: .skip).read(window.content)
            let shaped = TreeShaper(
                space: window.space, maxNodes: 400, maxDepth: 40, ref: Snapshotter.registrar(for: app)
            ).shape(raw)
            var nodes: [(String, UINode)] = []
            var parents: [String: String] = [:]
            func flatten(_ node: UINode) {
                var copy = node
                copy.children = []
                copy.omitted = 0
                nodes.append((node.ref, copy))
                for child in node.children {
                    parents[child.ref] = node.ref
                    flatten(child)
                }
            }
            flatten(shaped.root)
            let windows = (try? WindowService.windows(of: app)) ?? []
            return Capture(
                nodes: nodes, windowIDs: WindowService.titles(of: windows, app: app, otherSpaces: window.info.otherSpace == true),
                contents: Settle.contents(of: raw), minorWindowIDs: Set(windows.filter { Settle.isMinor($0.info) }.map(\.info.id)), parents: parents,
                hasPage: ElementSearch.page(in: raw) != nil
            )
        }

        /// The capture without the elements `refs` name, and without the window `window` when one
        /// is given.
        func leavingOut(_ refs: Set<String>, window: UInt32?) -> Capture {
            var kept = self
            kept.nodes.removeAll { refs.contains($0.ref) }
            if let window { kept.windowIDs[window] = nil }
            kept.contents = nil
            return kept
        }

        /// The refs of an element and of what is in it.
        func refs(within ref: String) -> Set<String> {
            var found: Set<String> = [ref]
            for (inner, _) in nodes {
                if let parent = parents[inner], found.contains(parent) { found.insert(inner) }
            }
            return found
        }

        /// What counts as a change: content and state, not position.
        var signature: [String] {
            nodes.map { ref, node in
                "\(ref)|\(node.role)|\(node.label ?? "")|\(node.value ?? "")|\(node.enabled ?? true)|\(node.focused ?? false)|\(node.selected ?? false)"
            } + windowIDs.keys.sorted().map { "window \($0)" }
        }
    }

    /// The element that had the app's keyboard focus before an action, for `finish` to tell where
    /// the focus went.
    struct FocusBefore {
        /// The app's focused element then; nil when nothing had the focus.
        var element: AXUIElement?

        /// The app's focused element now.
        init(app: AppRef) {
            element = AX.element(AX.application(app.pid), "AXFocusedUIElement")
        }
    }

    /// Where the app's keyboard focus is now, as a result reports it, when it moved off the
    /// element that had it `before` to one that `shown`, the capture being reported, doesn't hold:
    /// outside the acted-on window's tree, or in another window; nil otherwise.
    static func movedFocus(from before: FocusBefore, shown: Capture, window: WindowService.Window, app: AppRef) -> FocusMove? {
        guard let now = AX.element(AX.application(app.pid), "AXFocusedUIElement") else { return nil }
        if let previous = before.element, CFEqual(previous, now) { return nil }
        let focused = ElementResolver.single(now, clip: window.space.frame)
        var node = TreeShaper(space: window.space, maxNodes: 1, maxDepth: 0, ref: Snapshotter.registrar(for: app))
            .makeNode(focused.raw, visible: focused.visible)
        guard !shown.nodes.contains(where: { $0.ref == node.ref }) else { return nil }
        node.children = []
        node.omitted = 0
        return FocusMove(element: node, selectedText: AX.string(now, "AXSelectedText"))
    }

    /// The element an action acted on and how it looked before, for `finish` to report its own
    /// change when the capture it reports doesn't hold it.
    struct Acted {
        var element: AXUIElement
        /// The element as the result names it, shaped before the action.
        var before: UINode
    }

    /// The acted-on element's change since `last`, with the element as it is now under the ref it
    /// had, when `shown`, the capture being reported, doesn't hold it (a field outside the
    /// window's tree, like Finder's rename editor); nil when it does, when the element is gone, or
    /// when its label, value, enabled, focused and selected states are as in `last`.
    static func actedChange(_ acted: Acted, since last: UINode, shown: Capture, window: WindowService.Window, app: AppRef) -> UIChange? {
        guard !shown.nodes.contains(where: { $0.ref == acted.before.ref }), AX.string(acted.element, "AXRole") != nil else { return nil }
        let read = ElementResolver.single(acted.element, clip: window.space.frame)
        var now = TreeShaper(space: window.space, maxNodes: 1, maxDepth: 0, ref: Snapshotter.registrar(for: app))
            .makeNode(read.raw, visible: read.visible)
        now.children = []
        now.omitted = 0
        return diff(before: [(ref: "acted", node: last)], after: [(ref: "acted", node: now)]).first { $0.kind == "changed" }
    }

    /// Puts `change` first among the result's changes, keeping to the 40 a result lists.
    static func prepend(_ change: UIChange, to result: inout ActionResult) {
        result.changes.insert(change, at: 0)
        if result.changes.count > 40 {
            result.changes.removeLast()
            result.moreChanges += 1
        }
    }

    /// When an action looks at the window for its early reply: 50 ms after the app's notifications
    /// pause, or after 120 ms with none.
    static let earlyPacer = SettlePacer(quiet: .milliseconds(50), silent: .milliseconds(120), rereads: 0)

    /// One look at the acted-on window while it settles: its tree, or the app's windows when it
    /// has closed.
    enum Look {
        case open(Capture)
        case closed(windowIDs: [UInt32: String])
    }

    /// Looks at the acted-on window once.
    static func look(window: WindowService.Window, app: AppRef) -> Look {
        let windows = (try? WindowService.windows(of: app)) ?? []
        let titles = WindowService.titles(of: windows, app: app, otherSpaces: window.info.otherSpace == true)
        guard titles[window.info.id] != nil else { return .closed(windowIDs: titles) }
        return .open(Capture.take(window: window, app: app))
    }

    /// Waits for the window to settle, then puts what changed in it into `result`; `subject` names
    /// the window if it closes. When the tree shows no change and `watchPixels` is on, it then waits
    /// for the window's pixels to hold still, since apps whose content has no tree draw after the
    /// tree settles.
    /// With `early`, outside simulators, it first replies early with what the window shows 50 ms
    /// after the app's notifications, counted by `changes`, pause (after 120 ms when it posts none
    /// or can't be observed), saying whether something has shown; `noting` gets that reply before it
    /// goes out. Each later read that differs from what was last sent goes out too. Meanwhile
    /// requests find the wait: a cut reads once more and stops; a hurry lets the reads run their
    /// course and skips the pixel watch, or ends it when it comes during the watch.
    /// With `focusBefore`, outside simulators, the early reply, each later line and the result say
    /// where the app's keyboard focus went when it moved somewhere the changes don't show (see
    /// `movedFocus`); a later line carries it when it differs from the focus last sent.
    /// With `acted`, outside simulators, each of them also lists first the acted-on element's own
    /// change when the capture doesn't hold it (see `actedChange`): a later line its change since
    /// the last one sent, the result its change since before the action.
    static func finish(
        _ result: inout ActionResult, before: Capture, window: WindowService.Window, app: AppRef, subject: String = "The window",
        watchPixels: Bool = true, changes: ChangeWatch? = nil, early: EarlyReply? = nil, focusBefore: FocusBefore? = nil,
        acted: Acted? = nil, focus: FocusMeaning = .mention, noting: ((inout ActionResult) -> Void)? = nil
    ) async {
        let early = window.isSimulator ? nil : early
        early?.wait.begin(in: app, window: window.info.id, usingRealInput: result.via == "real input")
        let focusFrom = window.isSimulator ? nil : focusBefore
        let actedFrom = window.isSimulator ? nil : acted
        var actedSent = actedFrom?.before
        let started = Date()
        let original = before.signature
        var previous = original
        var after = before
        var closed = false
        var settled = false
        var sent: Capture?
        let limit: TimeInterval = window.isSimulator ? 5 : 2
        let waitForChange: TimeInterval = window.isSimulator ? 2 : 0
        let interval = Duration.milliseconds(window.isSimulator ? 250 : 120)
        var pauseFromStart = false
        let isKnown = result.effect == "confirmed"
        var pixels = PixelWatch()
        if let early {
            let look: Look
            let began: Date
            if let changes {
                let outcome = await earlyPacer.settle(changes) { (began: Date(), look: Settle.look(window: window, app: app)) }
                (began, look) = (outcome.reading.began, outcome.reading.look)
            } else {
                try? await Task.sleep(for: earlyPacer.silent)
                began = Date()
                look = Settle.look(window: window, app: app)
            }
            switch look {
            case .closed(let windowIDs):
                result.notices.append(Notice(kind: "windowClosed", message: "\(subject) closed."))
                after = Capture(nodes: [], windowIDs: windowIDs)
                closed = true
                settled = true
            case .open(let current):
                after = current
                if Duration.seconds(began.timeIntervalSince(started)) < interval {
                    pauseFromStart = true
                } else {
                    previous = current.signature
                }
            }
            var reply = result
            reply.settledMilliseconds = Int(Date().timeIntervalSince(started) * 1000)
            reportChanges(&reply, before: before, after: after, window: window)
            if let focusFrom { reply.focus = movedFocus(from: focusFrom, shown: after, window: window, app: app) }
            if let actedFrom, let last = actedSent, let change = actedChange(actedFrom, since: last, shown: after, window: window, app: app) {
                prepend(change, to: &reply)
                actedSent = change.node
            }
            noting?(&reply)
            ActionEffect.judgeEarly(&reply, focusConfirms: focus != .nothing)
            let isFocusMoved = focus == .effect && ActionEffect.changed(reply, focusConfirms: true)
            if closed || isFocusMoved || hasConsequence(reply.changes, before: before, after: after, of: actedFrom) { early.wait.markShown() }
            early.wait.spread(to: after.windowIDs.keys.filter { before.windowIDs[$0] == nil })
            early.reply(reply)
            sent = after
        }
        while !settled, Date().timeIntervalSince(started) < limit {
            let pause = pauseFromStart ? max(Duration.zero, interval - Duration.seconds(Date().timeIntervalSince(started))) : interval
            pauseFromStart = false
            if let early { await early.wait.sleep(for: pause) } else { try? await Task.sleep(for: pause) }
            let windows = (try? WindowService.windows(of: app)) ?? []
            let titles = WindowService.titles(of: windows, app: app, otherSpaces: window.info.otherSpace == true)
            guard titles[window.info.id] != nil else {
                result.notices.append(Notice(kind: "windowClosed", message: "\(subject) closed."))
                after = Capture(nodes: [], windowIDs: titles)
                closed = true
                break
            }
            let current = Capture.take(window: window, app: app)
            let signature = current.signature
            after = current
            if let early, let last = sent {
                let focus = focusFrom.flatMap { movedFocus(from: $0, shown: current, window: window, app: app) }
                var lines = signature != last.signature ? diff(before: last.nodes, after: current.nodes) : []
                if let actedFrom, let lastActed = actedSent,
                   let change = actedChange(actedFrom, since: lastActed, shown: current, window: window, app: app) {
                    lines.insert(change, at: 0)
                    actedSent = change.node
                }
                if signature != last.signature { sent = current }
                early.wait.spread(to: current.windowIDs.keys.filter { before.windowIDs[$0] == nil })
                early.send(lines, focus: focus)
            }
            if early?.wait.isCut == true { break }
            let elapsed = Date().timeIntervalSince(started)
            let empty = window.isSimulator && current.nodes.count <= 1
            let isStill = signature == previous && elapsed > 0.25 && !empty
            previous = signature
            guard isStill else { continue }
            if window.isSimulator {
                if signature != original || elapsed > waitForChange { break }
                continue
            }
            let hasShown = hasEffect(before: before, after: current) || (focus == .effect && signature != original)
            if hasShown {
                let isFocusMoved = focus == .effect && signature != original
                let changes = diff(before: before.nodes, after: current.nodes)
                if isFocusMoved || hasConsequence(changes, before: before, after: current, of: actedFrom) { early?.wait.markShown() }
                break
            }
            let watching = watchPixels && signature == original && early?.wait.isHurried != true
            if watching { await pixels.look(at: window, app: app) }
            let mayEnd = isKnown || early == nil || elapsed >= lateLimit
            if mayEnd, !watching || pixels.isDone { break }
        }
        if closed { early?.wait.markShown() }
        early?.wait.markSettled()
        if closed, after.windowIDs.isEmpty, let quit = await quitNotice(app, wait: early?.wait) { result.notices.append(quit) }
        if pixels.hasChanged, after.signature == original {
            early?.wait.markShown()
            result.notices.append(Notice(kind: "pixelsOnly", message: "Only the window's pixels changed; its accessibility tree shows no change."))
        }
        result.settledMilliseconds = Int(Date().timeIntervalSince(started) * 1000)
        reportChanges(&result, before: before, after: after, window: window)
        if let actedFrom, let change = actedChange(actedFrom, since: actedFrom.before, shown: after, window: window, app: app) {
            prepend(change, to: &result)
        }
        if let focusFrom { result.focus = movedFocus(from: focusFrom, shown: after, window: window, app: app) }
    }

    /// How long an app without a window is given to open one before the reply says that nothing has
    /// shown yet.
    static let openingPatience: TimeInterval = 0.4

    /// What `finish` does for an action in an app that had no window: waits for the window it opens,
    /// for `lateLimit` at most, and names it. The windows `known` were there before, when the action
    /// named one that is gone.
    static func finishWithoutWindow(_ result: inout ActionResult, app: AppRef, besides known: Set<UInt32> = [], early: EarlyReply?) async {
        let started = Date()
        early?.wait.begin(in: app, window: nil)
        var opened: [WindowInfo] = []
        while opened.isEmpty, Date().timeIntervalSince(started) < lateLimit, early?.wait.isCut != true {
            opened = ((try? WindowService.windows(of: app)) ?? []).map(\.info).filter { !isMinor($0) && !known.contains($0.id) }
            if !opened.isEmpty { break }
            if let early, !early.hasReplied, Date().timeIntervalSince(started) >= openingPatience { early.reply(unlessConfirmed(result)) }
            try? await Task.sleep(for: .milliseconds(30))
        }
        result.window = opened.first ?? result.window
        result.notices += opened.map { Notice(kind: "windowOpened", message: "Opened window \($0.id) “\($0.title)”.") }
        if let early {
            early.reply(unlessConfirmed(result))
            early.wait.spread(to: opened.map(\.id))
            if !opened.isEmpty { _ = await untilStill(Target(app: String(app.pid)), limit: .seconds(2), wait: early.wait) }
            early.wait.markSettled()
        }
        result.settledMilliseconds = max(1, Int(Date().timeIntervalSince(started) * 1000))
    }

    /// A result as it is given before the window has settled: what isn't confirmed was sent, and may
    /// still show.
    static func unlessConfirmed(_ result: ActionResult) -> ActionResult {
        guard result.effect != "confirmed" else { return result }
        var early = result
        early.effect = nil
        early.suggestion = nil
        ActionEffect.judgeEarly(&early)
        return early
    }

    /// The notice that the app quit, for one whose last window has closed, which it may do up to
    /// half a second later; nil when it goes on running, or `wait` is cut first.
    static func quitNotice(_ app: AppRef, wait: SettlingWait?) async -> Notice? {
        let deadline = Date().addingTimeInterval(0.5)
        while ProcessInspector.exists(app.pid) {
            guard Date() < deadline, wait?.isCut != true else { return nil }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return Notice(kind: "appQuit", message: "\(app.name) quit.")
    }

    /// What `find` finds in what `target` names, looked for again while the window may still be
    /// changing because of the action before this one (see `Stillness.lookingAgain`).
    static func lookingAgain<Found>(
        in target: Target, context: ActionContext, _ find: () async throws -> Found
    ) async throws -> Found {
        try await Stillness.lookingAgain(
            after: context.unsettled, canStillCome: canStillCome, read: { await reading(of: target) }, find: find
        )
    }

    /// Whether what an error says is missing, out of reach or disabled may be there once the
    /// window has settled.
    static func canStillCome(_ error: any Error) -> Bool {
        guard let error = error as? RPCError else { return false }
        return [RPCErrorCode.notFound, RPCErrorCode.ambiguous, RPCErrorCode.disabled, RPCErrorCode.failed].contains(error.code)
    }

    /// Reads the window `target` names, or the app's focused one, until two reads in a row show the
    /// same, at the same places, and `least` has passed, for up to `limit`; whether it came to that.
    /// An app without a window counts as still. It stops when `wait` is cut.
    static func untilStill(_ target: Target, least: Duration = .milliseconds(250), limit: Duration, wait: SettlingWait? = nil) async -> Bool {
        let interval = Duration.milliseconds(target.simulatorDevice == nil ? 120 : 250)
        return await Stillness.reached(every: interval, least: least, limit: limit) { duration in
            guard let wait else { return (try? await Task.sleep(for: duration)) != nil }
            await wait.sleep(for: duration)
            return !wait.isCut
        } read: {
            await reading(of: target)
        }
    }

    /// What the window `target` names, or the app's focused one, shows now and where, to compare
    /// with another reading; empty when there is no window, and nil for a simulator's screen that
    /// is still loading.
    private static func reading(of target: Target) async -> [String]? {
        guard let (app, window) = try? await TargetResolver.resolve(target) else { return target.simulatorDevice == nil ? [] : nil }
        let capture = Capture.take(window: window, app: app)
        if window.isSimulator, capture.nodes.count <= 1 { return nil }
        var reading: [String] = capture.signature
        reading += capture.contents ?? []
        reading.append(place(of: window.info.frame))
        for (_, node) in capture.nodes { reading.append(place(of: node.frame)) }
        return reading
    }

    /// A frame as text, for `reading` to compare; empty without one.
    private static func place(of frame: Rect?) -> String {
        guard let frame else { return "" }
        return "\(frame.x),\(frame.y),\(frame.width),\(frame.height)"
    }

    /// Waits up to `limit` for the pixels of the window `target` names to hold still; at once when it
    /// can't be pictured.
    static func untilPixelsHoldStill(_ target: Target, limit: Duration) async {
        guard let (app, window) = try? await TargetResolver.resolve(target), var last = await BackgroundInput.look(window, app: app) else { return }
        let deadline = ContinuousClock.now + limit
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(150))
            guard let next = await BackgroundInput.look(window, app: app), BackgroundInput.differs(last, next) else { return }
            last = next
        }
    }

    /// Puts what changed between `before` and `after` into `result`: windows that opened or
    /// closed, and the changes in the acted-on window.
    static func reportChanges(_ result: inout ActionResult, before: Capture, after: Capture, window: WindowService.Window) {
        for (id, title) in after.windowIDs where before.windowIDs[id] == nil && !after.minorWindowIDs.contains(id) {
            result.notices.append(Notice(kind: "windowOpened", message: "Opened window \(id) “\(title)”."))
        }
        for (id, title) in before.windowIDs where after.windowIDs[id] == nil && id != window.info.id && !before.minorWindowIDs.contains(id) {
            result.notices.append(Notice(kind: "windowClosed", message: "Closed window \(id) “\(title)”."))
        }
        guard !after.nodes.isEmpty else { return }
        if window.isSimulator, after.nodes.count <= 1 {
            result.notices.append(Notice(
                kind: "simulatorLoading", message: "The simulator's screen was still loading, so there's no list of changes; look in a moment."
            ))
            return
        }
        let changes = diff(before: before.nodes, after: after.nodes)
        result.changes = Array(changes.prefix(40))
        result.moreChanges = max(0, changes.count - 40)
        if changes.isEmpty, let old = before.contents, let new = after.contents, old != new {
            result.notices.append(Notice(
                kind: "changedOutOfView", message: "Elements scrolled out of view changed; find lists them, in view or not."
            ))
        }
    }

    /// How long after an action whose tree shows no effect the tree is still read for one, when the
    /// action has answered already: what 2.4.0 took to settle such a window, pixels included.
    static let lateLimit: TimeInterval = 0.9

    /// What a keyboard focus that moved says of an action.
    enum FocusMeaning {
        /// It is what the action was for.
        case effect
        /// It is worth telling, but what the action was for may still come.
        case mention
        /// It says nothing: the text sent is what counts.
        case nothing

        init(_ action: ElementAction) {
            switch action {
            case .key, .focus: self = .effect
            case .type, .paste: self = .nothing
            default: self = .mention
            }
        }
    }

    /// Whether `after` shows more than the focus moving: a change in the window, or a window of the
    /// app, other than a tooltip, that opened or closed.
    static func hasEffect(before: Capture, after: Capture) -> Bool {
        hasOtherWindows(before: before, after: after) || showsEffect(before: before.nodes, after: after.nodes)
    }

    /// Whether something that follows from an action on `acted` shows (see `Settle.hasConsequence`):
    /// among `changes`, those between `before` and `after`, or another window of the app that opened
    /// or closed.
    static func hasConsequence(_ changes: [UIChange], before: Capture, after: Capture, of acted: Acted?) -> Bool {
        if hasOtherWindows(before: before, after: after) { return true }
        guard !changes.isEmpty else { return false }
        guard let acted = acted?.before.ref else { return hasConsequence(changes) }
        return hasConsequence(changes, besides: before.refs(within: acted).union(after.refs(within: acted)))
    }

    /// Whether a window of the app, other than a tooltip, opened or closed.
    private static func hasOtherWindows(before: Capture, after: Capture) -> Bool {
        let old = Set(before.windowIDs.keys).subtracting(before.minorWindowIDs)
        let new = Set(after.windowIDs.keys).subtracting(after.minorWindowIDs)
        return old != new
    }

    /// How long the window's pixels are watched for a change when its tree showed none.
    static let pixelWatch: TimeInterval = 0.5

    /// The window's pixels, looked at while its tree shows no change: for `pixelWatch` seconds, or
    /// until they changed and then held still.
    struct PixelWatch {
        private var first: CGImage?
        private var last: CGImage?
        private var began = Date()
        private var hasMoved = false
        private var isMoving = false
        /// Whether the window couldn't be pictured, so that there is nothing to wait for.
        private var isBlind = false

        /// Looks once more.
        mutating func look(at window: WindowService.Window, app: AppRef) async {
            guard !isBlind else { return }
            guard let now = await BackgroundInput.look(window, app: app) else {
                isBlind = true
                return
            }
            guard first != nil else {
                (first, last, began) = (now, now, Date())
                return
            }
            isMoving = BackgroundInput.differs(last, now)
            hasMoved = hasMoved || isMoving
            last = now
        }

        /// Whether the pixels have held still for as long as they are watched.
        var isDone: Bool {
            if isBlind { return true }
            guard first != nil, !isMoving else { return false }
            return hasMoved || Date().timeIntervalSince(began) >= Settle.pixelWatch
        }

        /// Whether the window looks different from when the watch began.
        var hasChanged: Bool { BackgroundInput.differs(first, last) }
    }

    /// Waits up to 1.5 s for the menu holding `item` to close.
    static func waitForMenuToClose(_ item: AXUIElement) async {
        var menu = AX.element(item, "AXParent")
        while let current = menu, AX.role(current) != "AXMenu" { menu = AX.element(current, "AXParent") }
        guard let menu else { return }
        let started = Date()
        while Date().timeIntervalSince(started) < 1.5, !AX.children(menu).isEmpty, AX.role(menu) == "AXMenu" {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

}
