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
        var held = AX.value(target.element)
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
    static func setNumber(_ value: String, on target: ResolvedElement, name: String) async throws -> Done {
        let number = try ControlValue.number(value, for: name)
        let element = target.element
        let before = AX.value(element)
        let isText = target.raw.role != "AXSlider" && ActionService.isSettable(element, "AXSelectedText")
        if ActionService.isSettable(element, "AXValue") {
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
        let stepper = ValueStepper(goal: number, deadline: Date().addingTimeInterval(steppingTime))
        _ = try await stepper.run(
            read: { ControlValue.shownNumber(AX.value(element)) },
            step: { direction in
                let error = AX.perform(element, direction == .up ? "AXIncrement" : "AXDecrement")
                guard error == .success || error == .cannotComplete else {
                    throw RPCError(code: RPCErrorCode.failed, message: "Couldn't step \(name) (AX error \(error.rawValue)).")
                }
            },
            settled: { old in await settledNumber(of: element, from: old) }
        )
        return Done(asked: value, outcome: SetValue.outcome(asked: value, before: before, now: AX.value(element)))
    }

    /// The number `element` holds once it has held still for 60 ms after changing from `old`, or
    /// `old` when it doesn't change for 600 ms.
    private static func settledNumber(of element: AXUIElement, from old: Double) async -> Double? {
        let started = Date()
        var last = old
        var since = Date()
        while Date().timeIntervalSince(started) < 1.5 {
            try? await Task.sleep(for: .milliseconds(15))
            guard let now = ControlValue.shownNumber(AX.value(element)) else { return nil }
            if now != last { (last, since) = (now, Date()) }
            if last != old, Date().timeIntervalSince(since) >= 0.06 { return last }
            if last == old, Date().timeIntervalSince(started) >= 0.6 { return old }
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
    /// The menu or list is closed again however it ends. An option that isn't there is an error
    /// that lists the ones that are.
    static func choose(_ wanted: String, in target: ResolvedElement, name: String, window: WindowService.Window, app: AppRef) async throws -> Done {
        let element = target.element
        let before = AX.value(element)
        if let before, target.raw.role != "AXMenuButton", !before.isEmpty, before == wanted.trimmingCharacters(in: .whitespaces) {
            return Done(asked: before, outcome: .took, wasSo: true)
        }
        let opened: Opened
        do {
            opened = try await open(target, name: name, window: window, app: app)
        } catch {
            await close(element, window: window, app: app)
            throw error
        }
        let container = opened.isNewList ? opened.container : nil
        let label: String
        do {
            label = try await press(wanted, in: opened, of: target, name: name)
        } catch {
            guard await close(element, container: container, window: window, app: app) else { throw stillOpen(error, name: name) }
            throw error
        }
        let isClosed = await close(element, container: container, window: window, app: app, waiting: 0.6)
        guard isClosed else {
            throw stillOpen(RPCError(code: RPCErrorCode.failed, message: "“\(SetValue.shortened(label))” was pressed in \(name)."), name: name)
        }
        guard saysChoice(element, role: target.raw.role, label: label) else {
            return Done(asked: label, outcome: AX.label(element)?.contains(label) == true ? .took : nil, isInValue: false)
        }
        return Done(asked: label, outcome: await ActionService.outcome(ofSetting: label, on: element, before: before))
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
        return RPCError(code: (error as? RPCError)?.code ?? RPCErrorCode.failed, message: "\(message) What \(name) opened is still open; send `key escape`.")
    }

    /// The actions that open a control with this role, in the order to try them; showing a menu
    /// opens the context menu of anything but a menu or pop-up button.
    static func openingActions(role: String) -> [String] {
        ControlValue.menuRoles.contains(role) ? ["AXPress", "AXShowMenu"] : ["AXPress"]
    }

    /// Opens what the control opens, unless it is open already, and reads its options once they
    /// are the same twice. A press that brings up nothing is repeated once, since it closes what a
    /// control that doesn't say it is expanded had open.
    private static func open(_ target: ResolvedElement, name: String, window: WindowService.Window, app: AppRef) async throws -> Opened {
        if let open = options(of: target.element, known: nil, window: window, app: app) { return open }
        for _ in 0..<2 {
            let known = Set(lists(in: window, app: app).map(ElementKey.init))
            try pressOpen(target, name: name)
            let deadline = Date().addingTimeInterval(patience)
            var last: Opened?
            while Date() < deadline {
                try await Task.sleep(for: .milliseconds(60))
                guard let now = options(of: target.element, known: known, window: window, app: app) else { continue }
                if let last, last.options.map(\.label) == now.options.map(\.label) { return now }
                last = now
            }
            if let last { return last }
        }
        throw RPCError(code: RPCErrorCode.failed, message: "\(name) showed no options to choose from.")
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
            throw RPCError(code: RPCErrorCode.failed, message: "\(name) can't be opened through accessibility; `click` it and press the option.")
        }
    }

    /// Presses the option called `wanted` and returns its label as the control writes it.
    private static func press(_ wanted: String, in opened: Opened, of target: ResolvedElement, name: String) async throws -> String {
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
        if let pressable = AX.first(under: option.element, maxDepth: 3, where: { AX.actions($0).contains("AXPress") }) {
            try ActionService.check(AX.perform(pressable, "AXPress"), doing: what, notices: &ignored)
        } else if ActionService.isSettable(option.element, "AXSelected") {
            try ActionService.check(AX.set(option.element, "AXSelected", kCFBooleanTrue), doing: what, notices: &ignored)
        } else {
            if ActionService.isSettable(opened.container, "AXSelectedChildren") {
                _ = AX.set(opened.container, "AXSelectedChildren", [option.element] as CFArray)
                try? await Task.sleep(for: .milliseconds(100))
            }
            if AX.value(target.element) != option.label, ActionService.isSettable(target.element, "AXValue") {
                try ActionService.check(AX.set(target.element, "AXValue", option.label as CFString), doing: what, notices: &ignored)
            }
            if target.raw.actions.contains("AXConfirm") { _ = AX.perform(target.element, "AXConfirm") }
        }
        return option.label
    }

    /// Closes what the control opened if it is still open after `waiting` seconds; false when it
    /// stays open. The control is open while it has a menu, says it is expanded, or the list it
    /// brought up, `container`, is in the window.
    @discardableResult
    private static func close(
        _ element: AXUIElement, container: AXUIElement? = nil, window: WindowService.Window, app: AppRef, waiting: TimeInterval = 0
    ) async -> Bool {
        func isOpen() -> Bool {
            if !menus(of: element, window: window, app: app).isEmpty { return true }
            if (AX.attribute(element, "AXExpanded") as? Bool) == true { return true }
            return container.map { container in lists(in: window, app: app).contains { CFEqual($0, container) } } ?? false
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
        for menu in menus(of: element, window: window, app: app) { AX.perform(menu, "AXCancel") }
        if ActionService.isSettable(element, "AXExpanded") { AX.set(element, "AXExpanded", kCFBooleanFalse) }
        if await waitUntilClosed(0.5) { return true }
        if let escape = try? KeyCombo.parse("escape", layout: .us) {
            ActionService.post(escape, to: app.pid)
            if await waitUntilClosed(0.6) { return true }
        }
        if menus(of: element, window: window, app: app).isEmpty { AX.perform(element, "AXPress") }
        return await waitUntilClosed(0.6)
    }

    /// What the control has open: an app's own menu first, since pressing the copy of it that a
    /// web page has inside the control leaves the menu open, then a menu in the control, then a
    /// list that is in it or linked to it, or, once it was pressed, one that wasn't in the window
    /// before (`known`).
    private static func options(of element: AXUIElement, known: Set<ElementKey>?, window: WindowService.Window, app: AppRef) -> Opened? {
        for menu in menus(of: element, window: window, app: app) {
            let items = AX.children(menu).filter { AX.role($0).hasPrefix("AXMenuItem") }
            let options = items.compactMap { item in option(item, label: AX.string(item, "AXTitle") ?? AX.value(item) ?? AX.label(item)) }
            if !options.isEmpty { return Opened(container: menu, options: options, isNewList: false) }
        }
        let inside = AX.first(under: element, maxDepth: 4) { listRoles.contains(AX.role($0)) }
        let linked = AX.elements(element, "AXLinkedUIElements").first { listRoles.contains(AX.role($0)) }
        let isOpen = (AX.attribute(element, "AXExpanded") as? Bool) != false
        let new = known.flatMap { known in lists(in: window, app: app).last { !known.contains(ElementKey($0)) } }
        guard let list = inside ?? linked.flatMap({ isOpen ? $0 : nil }) ?? new else { return nil }
        let options = AX.children(list).compactMap { item -> Option? in
            guard !["AXScrollBar", "AXColumn", "AXHeader"].contains(AX.role(item)) else { return nil }
            return option(item, label: ReadText.text(of: AXReader(maxNodes: 40, maxDepth: 6, timeBudget: 0.5).read(item)))
        }
        return options.isEmpty ? nil : Opened(container: list, options: options, isNewList: inside == nil && linked == nil)
    }

    private static func option(_ element: AXUIElement, label: String?) -> Option? {
        guard let label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return Option(label: label, element: element, enabled: (AX.attribute(element, "AXEnabled") as? Bool) != false)
    }

    private static let listRoles: Set<String> = ["AXList", "AXTable", "AXOutline", "AXMenu"]

    /// The open menus that may be the control's: those the app shows apart from its windows or
    /// beside a page, then those inside the control.
    private static func menus(of element: AXUIElement, window: WindowService.Window, app: AppRef) -> [AXUIElement] {
        let own = AX.children(AX.application(app.pid)).filter { AX.role($0) == "AXMenu" }
        let beside = PointerService.menuInside(window.element).flatMap { menu in isInside(menu, element) ? nil : menu }
        let inside = AX.children(element).filter { AX.role($0) == "AXMenu" && !AX.children($0).isEmpty }
        return own + [beside].compactMap(\.self) + inside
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
    private static func lists(in window: WindowService.Window, app: AppRef) -> [AXUIElement] {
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
