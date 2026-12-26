import AppKit
import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// Setting the controls that aren't edited as text, and choosing from the ones that open a menu
/// or a list, all through accessibility.
enum ControlActions {
    /// What a set or a choice left in a control: the value to read it against, and what became of
    /// it; `outcome` is nil when the control has no value that says.
    struct Done {
        var asked: String
        var outcome: SetValue.Outcome?
        /// Whether the control was as asked before anything was done.
        var wasSo = false
        /// Whether the control's value is what says so, and can be read again later.
        var isInValue = true
    }

    /// Presses a checkbox, switch or radio button until it is on or off as `value` asks, unless
    /// it is already; its value is read for `patience` seconds after a press.
    static func setSwitch(_ value: String, on target: ResolvedElement, name: String, patience: TimeInterval, notices: inout [Notice]) async throws -> Done {
        let asked = try ControlValue.isOn(value, for: name) ? "1" : "0"
        guard var held = AX.value(target.element) else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(name) doesn't say whether it is on, so it wasn't pressed; look at it, then press it.")
        }
        if held == asked { return Done(asked: asked, outcome: .took, wasSo: true) }
        if target.raw.role == "AXRadioButton", asked == "0" { throw ControlValue.radioStaysOn(name) }
        var outcome = SetValue.Outcome.unread
        for _ in 0..<2 {
            if let action = ActionService.pressActionName(actions: target.raw.actions, role: target.raw.role) {
                try ActionService.check(AX.perform(target.element, action), doing: "press \(name)", notices: &notices)
            } else {
                _ = AX.set(target.element, "AXValue", NSNumber(value: asked == "1" ? 1 : 0))
            }
            outcome = await ActionService.outcome(ofSetting: asked, on: target.element, before: held, patience: patience)
            guard case .changed(let now) = outcome else { break }
            held = now
        }
        return Done(asked: asked, outcome: outcome)
    }

    /// How long stepping to a value may take.
    static let steppingTime: TimeInterval = 12

    /// Gives a slider or stepper a number: directly where it takes one, and else a step at a time
    /// until it holds it or the nearest its steps and limits allow.
    static func setNumber(
        _ value: String, on target: ResolvedElement, name: String, onSimulator: Bool, context: ActionContext
    ) async throws -> Done {
        let number = try ControlValue.number(value, for: name)
        let element = target.element
        let before = AX.value(element)
        let isText = target.raw.role != "AXSlider" && ActionService.isSettable(element, "AXSelectedText")
        if !onSimulator, ActionService.isSettable(element, "AXValue") {
            let error = AX.set(element, "AXValue", isText ? value as CFString : NSNumber(value: number))
            if error == .success {
                let outcome = await ActionService.outcome(ofSetting: value, on: element, before: before)
                guard case .refused = outcome, !isText else { return Done(asked: value, outcome: outcome) }
            }
        }
        guard !isText, target.raw.actions.contains("AXIncrement"), target.raw.actions.contains("AXDecrement"),
              ControlValue.shownNumber(before) != nil else {
            return Done(asked: value, outcome: before.map(SetValue.Outcome.refused) ?? .unread)
        }
        let stepper = ValueStepper(goal: number, deadline: Date().addingTimeInterval(onSimulator ? 2 * steppingTime : steppingTime))
        _ = try await stepper.run(
            read: { ControlValue.shownNumber(AX.value(element)) },
            step: { direction in
                if await context.shouldAbort() { throw stopped("before \(name) had the value") }
                let error = AX.perform(element, direction == .up ? "AXIncrement" : "AXDecrement")
                guard error == .success || error == .cannotComplete else {
                    throw RPCError(code: RPCErrorCode.failed, message: "Couldn't step \(name) (AX error \(error.rawValue)).")
                }
            },
            settled: { old in await settledNumber(of: element, from: old, onSimulator: onSimulator) }
        )
        return Done(asked: value, outcome: SetValue.outcome(asked: value, before: before, now: AX.value(element)))
    }

    /// The error for an action the user stopped partway, `when` saying how far it got.
    private static func stopped(_ when: String) -> RPCError {
        RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped this agent \(when).")
    }

    /// The number `element` holds once it has held still for 60 ms after changing from `old`, or
    /// `old` when it doesn't change for 600 ms; a simulator's tree shows a step seconds later and in
    /// parts, so it gets ten times as long.
    private static func settledNumber(of element: AXUIElement, from old: Double, onSimulator: Bool) async -> Double? {
        let factor: Double = onSimulator ? 10 : 1
        let started = Date()
        var last = old
        var since = Date()
        while Date().timeIntervalSince(started) < 1.5 * factor {
            try? await Task.sleep(for: .milliseconds(15))
            guard let now = ControlValue.shownNumber(AX.value(element)) else { return nil }
            if now != last { (last, since) = (now, Date()) }
            if last != old, Date().timeIntervalSince(since) >= 0.06 * factor { return last }
            if last == old, Date().timeIntervalSince(started) >= 0.6 * factor { return old }
        }
        return last
    }
}

/// Choosing an option by its name in a pop-up button, a menu button, a combo box, or a web page's
/// own version of one.
extension ControlActions {
    /// One option a control shows while it is open.
    private struct Option {
        var label: String
        var element: AXUIElement
        var enabled: Bool
    }

    /// The menu or list a control opened.
    private struct Opened {
        var container: AXUIElement
        var options: [Option]
        /// Whether it is a list that came into the window with the press, and so leaves it when the
        /// control closes.
        var isNewList: Bool
    }

    /// A control whose options are being chosen from, and what was open before it was pressed.
    private struct Chooser {
        var target: ResolvedElement
        var name: String
        var window: WindowService.Window
        var app: AppRef
        var context: ActionContext
        /// The menus outside the control and the lists in the window before the press: none of
        /// them is the control's.
        var menusBefore: Set<ElementKey> = []
        var listsBefore: Set<ElementKey> = []

        var element: AXUIElement { target.element }
    }

    /// Roles of controls that open something to choose from.
    static let choosingRoles: Set<String> = ["AXPopUpButton", "AXMenuButton", "AXComboBox"]

    /// Whether an element opens something to choose from: a pop-up button, a menu button, a combo
    /// box, or another control that says it can expand and be pressed.
    static func opens(_ target: ResolvedElement) -> Bool {
        if choosingRoles.contains(target.raw.role) { return true }
        guard target.raw.actions.contains("AXPress") else { return false }
        return AX.attribute(target.element, "AXExpanded") as? Bool != nil || (AX.attribute(target.element, "AXHasPopup") as? Bool) == true
    }

    /// How long a control gets to show its options after a press.
    private static let patience: TimeInterval = 1.5

    /// Opens the control, presses its option called `wanted` and reads the control's value back.
    /// What it opened is closed again however it ends, and nothing else that is open is touched.
    /// An option that isn't there is an error that lists the ones that are.
    static func choose(
        _ wanted: String, in target: ResolvedElement, name: String, window: WindowService.Window, app: AppRef, context: ActionContext
    ) async throws -> Done {
        let element = target.element
        let before = AX.value(element)
        if let before, target.raw.role != "AXMenuButton", !before.isEmpty, before == wanted.trimmingCharacters(in: .whitespaces) {
            return Done(asked: before, outcome: .took, wasSo: true)
        }
        let labelBefore = AX.label(element)
        var chooser = Chooser(target: target, name: name, window: window, app: app, context: context)
        let opened: Opened
        do {
            opened = try await open(&chooser)
        } catch {
            guard await close(chooser) else { throw stillOpen(error, name: name) }
            throw error
        }
        let container = opened.isNewList ? opened.container : nil
        let label: String
        do {
            if await context.shouldAbort() { throw stopped("before an option was chosen") }
            label = try await press(wanted, in: opened, of: chooser)
        } catch {
            guard await close(chooser, container: container) else { throw stillOpen(error, name: name) }
            throw error
        }
        guard await close(chooser, container: container, waiting: 0.6) else {
            throw stillOpen(RPCError(code: RPCErrorCode.failed, message: "“\(SetValue.shortened(label))” was pressed in \(name)."), name: name)
        }
        guard saysChoice(element, role: target.raw.role, label: label) else {
            let took = showsChoice(label, before: labelBefore, now: AX.label(element))
            return Done(asked: label, outcome: took ? .took : nil, isInValue: false)
        }
        return Done(asked: label, outcome: await ActionService.outcome(ofSetting: label, on: element, before: before))
    }

    /// Whether a control's own label says that the option `label` was chosen: it is that, or it
    /// changed and holds it as whole words now.
    static func showsChoice(_ label: String, before: String?, now: String?) -> Bool {
        guard let now else { return false }
        if now == label { return true }
        guard now != before, let range = now.range(of: label) else { return false }
        let ends = [now[..<range.lowerBound].last, now[range.upperBound...].first].compactMap(\.self)
        return ends.allSatisfy { !$0.isLetter && !$0.isNumber }
    }

    /// Whether the control's value says which option is chosen: a menu button's doesn't, nor does
    /// that of a button a page builds a pop-up from, which is empty.
    private static func saysChoice(_ element: AXUIElement, role: String, label: String) -> Bool {
        guard let value = AX.value(element), !value.isEmpty else { return false }
        return role != "AXMenuButton" || value == label
    }

    /// `error` with a warning that what it opened didn't close.
    private static func stillOpen(_ error: any Error, name: String) -> RPCError {
        let message = (error as? RPCError)?.message ?? String(describing: error)
        return RPCError(code: (error as? RPCError)?.code ?? RPCErrorCode.failed, message: "\(message) What \(name) opened is still open\(leftOpen)")
    }

    /// The end of the message of an error after which something is still open.
    private static let leftOpen = "; close it with key escape, or a click elsewhere."

    /// Whether an error has to be passed on whatever is tried next: the user stopped the agent,
    /// or something is still open.
    static func isFinal(_ error: any Error) -> Bool {
        guard let error = error as? RPCError else { return false }
        return error.code == RPCErrorCode.stoppedByUser || error.message.hasSuffix(leftOpen)
    }

    /// The actions that open a control with this role, in the order to try them; showing a menu
    /// opens the context menu of anything but a menu or pop-up button.
    static func openingActions(role: String) -> [String] {
        ControlValue.menuRoles.contains(role) ? ["AXPress", "AXShowMenu"] : ["AXPress"]
    }

    /// Opens what the control opens, unless it is open already, and reads its options once they
    /// are the same twice. A press that brings up nothing is repeated once, since it closes what a
    /// control that doesn't say it is expanded had open. While a menu that isn't the control's is
    /// open nothing is pressed, since the press would go to that.
    private static func open(_ chooser: inout Chooser) async throws -> Opened {
        chooser.menusBefore = Set(menusOutside(chooser).map(ElementKey.init))
        if let menu = matchingMenu(chooser) { chooser.menusBefore.remove(ElementKey(menu)) }
        guard chooser.menusBefore.isEmpty else {
            throw RPCError(code: RPCErrorCode.failed, message: "Another menu is open in \(chooser.app.name), so \(chooser.name) wasn't opened; close that first.")
        }
        if let open = options(chooser, wasPressed: false) { return open }
        if ["AXPopUpButton", "AXMenuButton"].contains(chooser.target.raw.role) {
            try await UserActivity.guardMenuOpening(AX.label(chooser.target.element) ?? chooser.name)
        }
        for _ in 0..<2 {
            if await chooser.context.shouldAbort() { throw stopped("before an option was chosen") }
            chooser.listsBefore = Set(lists(in: chooser.window).map(ElementKey.init))
            try pressOpen(chooser.target, name: chooser.name)
            let deadline = Date().addingTimeInterval(patience)
            var last: Opened?
            while Date() < deadline {
                try await Task.sleep(for: .milliseconds(60))
                guard let now = options(chooser, wasPressed: true) else { continue }
                if let last, last.options.map(\.label) == now.options.map(\.label) { return now }
                last = now
            }
            if let last { return last }
        }
        throw RPCError(code: RPCErrorCode.failed, message: "\(chooser.name) showed no options to choose from.")
    }

    /// The menu outside the control that shows the same items as the one a page has inside it, as
    /// Chrome does for a pop-up that is open.
    private static func matchingMenu(_ chooser: Chooser) -> AXUIElement? {
        func titles(_ menu: AXUIElement) -> [String] { AX.children(menu).compactMap { AX.string($0, "AXTitle") ?? AX.value($0) } }
        guard let inside = menusInside(chooser.element).first.map(titles), !inside.isEmpty else { return nil }
        return menusOutside(chooser).first { titles($0) == inside }
    }

    /// Presses the control, its button, or sets it to be expanded, whichever it takes.
    private static func pressOpen(_ target: ResolvedElement, name: String) throws {
        let element = target.element
        var ignored: [Notice] = []
        let button = AX.children(element).first { AX.role($0) == "AXButton" && AX.actions($0).contains("AXPress") }
        if let action = openingActions(role: target.raw.role).first(where: target.raw.actions.contains) {
            try ActionService.check(AX.perform(element, action), doing: "open \(name)", notices: &ignored)
        } else if let button {
            try ActionService.check(AX.perform(button, "AXPress"), doing: "open \(name)", notices: &ignored)
        } else if ActionService.isSettable(element, "AXExpanded") {
            try ActionService.check(AX.set(element, "AXExpanded", kCFBooleanTrue), doing: "open \(name)", notices: &ignored)
        } else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(name) can't be opened through accessibility; click it and press the option.")
        }
    }

    /// Presses the option called `wanted` and returns its label as the control writes it. An
    /// option without a press of its own is selected, or clicked in the middle in the background;
    /// a button inside it is left alone, since that may do something else to it.
    private static func press(_ wanted: String, in opened: Opened, of chooser: Chooser) async throws -> String {
        let (target, name) = (chooser.target, chooser.name)
        let labels = opened.options.map(\.label)
        let option: Option
        switch OptionChoice.find(wanted, in: labels) {
        case .one(let index): option = opened.options[index]
        case .none: throw OptionChoice.missing(wanted, in: labels, of: name)
        case .several(let alike): throw OptionChoice.ambiguous(wanted, alike.map { labels[$0] }, of: name)
        }
        guard option.enabled else {
            throw RPCError(code: RPCErrorCode.disabled, message: "“\(SetValue.shortened(option.label))” in \(name) is disabled, so nothing was chosen.")
        }
        let what = "choose “\(SetValue.shortened(option.label))” in \(name)"
        var ignored: [Notice] = []
        if AX.actions(option.element).contains("AXPress") {
            try ActionService.check(AX.perform(option.element, "AXPress"), doing: what, notices: &ignored)
            return option.label
        }
        if ActionService.isSettable(opened.container, "AXSelectedChildren") {
            _ = AX.set(opened.container, "AXSelectedChildren", [option.element] as CFArray)
            try? await Task.sleep(for: .milliseconds(100))
            if target.raw.actions.contains("AXConfirm") { AX.perform(target.element, "AXConfirm") }
            if await shows(option.label, in: target.element) { return option.label }
        }
        if ActionService.isSettable(option.element, "AXSelected") {
            AX.set(option.element, "AXSelected", kCFBooleanTrue)
            if await shows(option.label, in: target.element) { return option.label }
        }
        if let frame = AX.frame(option.element), let shown = ElementResolver.visibleFrame(option.element, frame: frame, clip: chooser.window.space.frame) {
            let point = CGPoint(x: shown.midX, y: shown.midY)
            let gesture = BackgroundInput.Gesture.click(count: 1, button: .left)
            if BackgroundInput.routes(at: point, in: chooser.window), ClickTarget.cover(at: point, of: option.element, pid: chooser.app.pid) == nil,
               await BackgroundInput.send(gesture, app: chooser.app, window: chooser.window, at: point) { return option.label }
        }
        if ActionService.isSettable(target.element, "AXValue"), target.raw.role == "AXComboBox" {
            try ActionService.check(AX.set(target.element, "AXValue", option.label as CFString), doing: what, notices: &ignored)
            if target.raw.actions.contains("AXConfirm") { AX.perform(target.element, "AXConfirm") }
            return option.label
        }
        throw RPCError(code: RPCErrorCode.failed, message: "“\(SetValue.shortened(option.label))” in \(name) can't be chosen through accessibility; click it.")
    }

    /// Whether the control shows `label` as its value or in its label within 300 ms.
    private static func shows(_ label: String, in element: AXUIElement) async -> Bool {
        for _ in 0..<6 {
            if AX.value(element) == label || AX.label(element) == label { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// Closes what the control opened if it is still open after `waiting` seconds; false when it
    /// stays open. The control is open while it has a menu, says it is expanded, or the list it
    /// brought up, `container`, is in the window. Escape is sent only while the control's window
    /// has the app's keys and no other session is working in it.
    private static func close(_ chooser: Chooser, container: AXUIElement? = nil, waiting: TimeInterval = 0) async -> Bool {
        let element = chooser.element
        func isOpen() -> Bool {
            if !menus(chooser).isEmpty { return true }
            if (AX.attribute(element, "AXExpanded") as? Bool) == true { return true }
            return container.map { container in lists(in: chooser.window).contains { CFEqual($0, container) } } ?? false
        }
        func waitUntilClosed(_ seconds: TimeInterval) async -> Bool {
            let deadline = Date().addingTimeInterval(seconds)
            while isOpen() {
                guard Date() < deadline else { return false }
                try? await Task.sleep(for: .milliseconds(40))
            }
            return true
        }
        if await waitUntilClosed(waiting) { return true }
        for menu in menus(chooser) { AX.perform(menu, "AXCancel") }
        if ActionService.isSettable(element, "AXExpanded") { AX.set(element, "AXExpanded", kCFBooleanFalse) }
        if await waitUntilClosed(0.5) { return true }
        if let escape = try? KeyCombo.parse("escape", layout: .us), await holdsKeys(chooser) {
            ActionService.post(escape, to: chooser.app.pid)
            if await waitUntilClosed(0.6) { return true }
        }
        if menus(chooser).isEmpty { AX.perform(element, "AXPress") }
        return await waitUntilClosed(0.6)
    }

    /// Whether a key posted to the app reaches the control's window, and may.
    private static func holdsKeys(_ chooser: Chooser) async -> Bool {
        guard WindowService.focusedWindowID(of: chooser.app) == chooser.window.info.id || ActionService.holdsTheKeys(chooser.window, of: chooser.app) else {
            return false
        }
        return (try? await ActionService.checkKeyWindow(of: chooser.app, context: chooser.context, sending: "Escape")) != nil
    }

    /// What the control has open: the app's own menu first, since pressing the copy of it that a
    /// web page has inside the control leaves the menu open, then a menu in the control, then a
    /// list that is in it or linked to it, or, once it was pressed, the one of the lists that
    /// weren't in the window before that belongs to it.
    private static func options(_ chooser: Chooser, wasPressed: Bool) -> Opened? {
        let element = chooser.element
        for menu in menus(chooser) {
            let items = AX.children(menu).filter { AX.role($0).hasPrefix("AXMenuItem") }
            let options = items.compactMap { item in option(item, label: AX.string(item, "AXTitle") ?? AX.value(item) ?? AX.label(item)) }
            if !options.isEmpty { return Opened(container: menu, options: options, isNewList: false) }
        }
        let inside = AX.first(under: element, maxDepth: 4) { listRoles.contains(AX.role($0)) }
        let linked = ["AXLinkedUIElements", "AXOwns", "AXControls"].lazy.flatMap { AX.elements(element, $0) }.first { listRoles.contains(AX.role($0)) }
        let isOpen = (AX.attribute(element, "AXExpanded") as? Bool) != false
        guard let list = inside ?? linked.flatMap({ isOpen ? $0 : nil }) ?? (wasPressed ? newList(chooser) : nil) else { return nil }
        let options = AX.children(list).compactMap { item -> Option? in
            guard !["AXScrollBar", "AXColumn", "AXHeader"].contains(AX.role(item)) else { return nil }
            return option(item, label: ReadText.text(of: AXReader(maxNodes: 40, maxDepth: 6, timeBudget: 0.5).read(item)))
        }
        return options.isEmpty ? nil : Opened(container: list, options: options, isNewList: inside == nil && linked == nil)
    }

    /// The list that came into the window with the press and belongs to the control: the one the
    /// keyboard focus went into, or else the nearest one beside it.
    private static func newList(_ chooser: Chooser) -> AXUIElement? {
        let new = lists(in: chooser.window).filter { !chooser.listsBefore.contains(ElementKey($0)) }
        guard !new.isEmpty else { return nil }
        if let focused = AX.element(AX.application(chooser.app.pid), "AXFocusedUIElement"),
           let holder = new.first(where: { CFEqual($0, focused) || isInside(focused, $0) }) { return holder }
        guard let control = AX.frame(chooser.element) else { return nil }
        return nearest(to: control, among: new.map { AX.frame($0) }).map { new[$0] }
    }

    /// Which of the lists at these frames a control at `control` opened: the nearest that lies
    /// above, below or over it, sharing some of its width, within `reach` points. Nil when none
    /// does.
    static func nearest(to control: CGRect, among lists: [CGRect?], reach: CGFloat = 80) -> Int? {
        let gaps = lists.enumerated().compactMap { index, frame -> (index: Int, gap: CGFloat)? in
            guard let frame, frame.height >= 1, frame.maxX > control.minX, frame.minX < control.maxX else { return nil }
            let gap = max(frame.minY - control.maxY, control.minY - frame.maxY, 0)
            return gap <= reach ? (index, gap) : nil
        }
        return gaps.min { $0.gap < $1.gap }?.index
    }

    private static func option(_ element: AXUIElement, label: String?) -> Option? {
        guard let label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return Option(label: label, element: element, enabled: (AX.attribute(element, "AXEnabled") as? Bool) != false)
    }

    private static let listRoles: Set<String> = ["AXList", "AXTable", "AXOutline", "AXMenu"]

    /// The open menus that are the control's: those that came up outside it with the press, an
    /// app's own before others, then those inside it.
    private static func menus(_ chooser: Chooser) -> [AXUIElement] {
        menusOutside(chooser).filter { !chooser.menusBefore.contains(ElementKey($0)) } + menusInside(chooser.element)
    }

    /// The open menus the app shows apart from its windows, or beside a page in this one.
    private static func menusOutside(_ chooser: Chooser) -> [AXUIElement] {
        let own = AX.children(AX.application(chooser.app.pid)).filter { AX.role($0) == "AXMenu" }
        let beside = PointerService.menuInside(chooser.window.element).flatMap { menu in isInside(menu, chooser.element) ? nil : menu }
        return own + [beside].compactMap(\.self)
    }

    private static func menusInside(_ element: AXUIElement) -> [AXUIElement] {
        AX.children(element).filter { AX.role($0) == "AXMenu" && !AX.children($0).isEmpty }
    }

    private static func isInside(_ element: AXUIElement, _ holder: AXUIElement) -> Bool {
        var current = AX.element(element, "AXParent")
        for _ in 0..<12 {
            guard let parent = current else { return false }
            if CFEqual(parent, holder) { return true }
            current = AX.element(parent, "AXParent")
        }
        return false
    }

    /// The lists and menus in the window, a web page's included.
    private static func lists(in window: WindowService.Window) -> [AXUIElement] {
        var found: [AXUIElement] = []
        func visit(_ node: RawNode) {
            if listRoles.contains(node.role), let element = node.element {
                found.append(element)
                return
            }
            node.children.forEach(visit)
        }
        visit(AXReader(maxNodes: 4000, maxDepth: 60, timeBudget: 1.5, rowsOutOfView: .skip).read(window.content))
        return found
    }
}
