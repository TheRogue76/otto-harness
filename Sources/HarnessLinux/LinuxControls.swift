import Foundation
import HarnessCore
import HarnessProtocol

/// Setting the controls that aren't edited as text: switches, sliders and steppers.
struct ControlSetter {
    /// What a set left in a control.
    struct Done: Equatable {
        /// The value it is read against.
        var asked: String
        /// The number it was given, when it was kept within the control's limits.
        var sent: String?
        var outcome: SetValue.Outcome
        /// Whether the control was as asked before anything was done.
        var wasSo = false
    }

    /// The control, as messages name it.
    var name: String
    /// Whether the user stopped the agent.
    var aborted: @Sendable () async -> Bool = { false }
    /// How long stepping to a value may take.
    var steppingTime: TimeInterval = 12
    var now: @Sendable () -> ContinuousClock.Instant = { .now }
    var sleep: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }

    /// Presses a checkbox, switch or radio button until it is on or off as `value` asks, unless it
    /// is already; one with a third state takes two presses at most, and one that doesn't say
    /// whether it is on takes none, since a press could turn it the wrong way.
    func setSwitch(_ value: String, isRadio: Bool, held read: () async -> String?, press: () async throws -> Void) async throws -> Done {
        let asked = try ControlValue.isOn(value, for: name) ? "1" : "0"
        guard var held = await read() else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(name) doesn't say whether it is on, so it wasn't pressed; look at it, then press it.")
        }
        if held == asked { return Done(asked: asked, outcome: .took, wasSo: true) }
        if isRadio, asked == "0" { throw ControlValue.radioStaysOn(name) }
        var outcome = SetValue.Outcome.unread
        for _ in 0..<2 {
            try await checkStop()
            try await press()
            outcome = await check(asked: asked, before: held).watch(read)
            guard case .changed(let now) = outcome else { break }
            held = now
        }
        return Done(asked: asked, outcome: outcome)
    }

    /// Gives a slider or stepper a number: with `set`, which returns the number it gave and is nil
    /// for one that can't be set, and else, or when that changed nothing, with `step`, which is nil
    /// for one that can't be stepped.
    func setNumber(
        _ value: String, held read: () async -> String?, set: ((Double) async throws -> Double)?,
        step: ((ValueStepper.Direction) async throws -> Void)?
    ) async throws -> Done {
        let number = try ControlValue.number(value, for: name)
        let before = await read()
        var done = Done(asked: value, outcome: before.map(SetValue.Outcome.refused) ?? .unread)
        var failure: (any Error)?
        if let set {
            do {
                let given = try await set(number)
                if given != number { done.sent = ATSPITree.decimal(given) }
                done.outcome = await check(asked: value, before: before, sent: done.sent).watch(read)
                guard case .refused = done.outcome else { return done }
                if let shown = ControlValue.shownNumber(before), SetValue.isClose(shown, given) { return done }
            } catch {
                failure = error
            }
        }
        guard let step, ControlValue.shownNumber(before) != nil else {
            if let failure { throw failure }
            guard set != nil else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(name)'s value can't be set or stepped through accessibility; \(SetValue.advice(for: "AXSlider"))")
            }
            return done
        }
        let stepper = ValueStepper(goal: number, deadline: Date().addingTimeInterval(steppingTime))
        _ = try await stepper.run(
            read: { ControlValue.shownNumber(await read()) },
            step: { direction in
                try await checkStop()
                try await step(direction)
            },
            settled: { old in
                await settled(from: old) { ControlValue.shownNumber(await read()) }
            }
        )
        done.outcome = SetValue.outcome(asked: value, before: before, now: await read())
        return done
    }

    /// The number `read` gives once it has held still for 60 ms after changing from `old`, or `old`
    /// when it doesn't change for 600 ms.
    private func settled(from old: Double, _ read: () async -> Double?) async -> Double? {
        let started = now()
        var last = old
        var since = started
        while now() - started < .milliseconds(1500) {
            await sleep(.milliseconds(15))
            guard let number = await read() else { return nil }
            if number != last { (last, since) = (number, now()) }
            if last != old, now() - since >= .milliseconds(60) { return last }
            if last == old, now() - started >= .milliseconds(600) { return old }
        }
        return last
    }

    private func check(asked: String, before: String?, sent: String? = nil) -> ValueCheck {
        var check = ValueCheck(asked: asked, sent: sent, before: before)
        (check.now, check.sleep) = (now, sleep)
        return check
    }

    private func checkStop() async throws {
        if await aborted() { throw LinuxDesktop.stoppedPartway }
    }
}

extension LinuxDesktop {
    /// How an element's value was read after a set or a choice, to read it again once the window
    /// has settled.
    struct ReadBack {
        var check: ValueCheck
        var value: @Sendable () async -> String?
    }

    /// What a set or a choice did.
    struct Setting {
        var outcome: SetValue.Outcome?
        var readBack: ReadBack?
        var wasSo = false
        /// The option chosen, as the control writes it.
        var option: String?
    }

    /// Sets an element's value whichever way its role takes one: a switch is pressed, a number set
    /// or stepped, a pop-up's option chosen and a text put in. A web page's number field takes text
    /// where the browser lets it, since Firefox doesn't tell the page about a number, and any
    /// number, since Chrome gives 0 as the highest for a field without one.
    static func set(
        _ value: String, on element: Element, node: RawNode, isSecure: Bool, in place: Place, context: ActionContext
    ) async throws -> Setting {
        let setter = ControlSetter(name: element.name, aborted: context.shouldAbort)
        if ControlValue.switchRoles.contains(node.role) {
            let done = try await setter.setSwitch(value, isRadio: node.role == "AXRadioButton", held: { await element.heldValue() }) {
                try await pacedPress(element)
            }
            return Setting(outcome: done.outcome, readBack: readBack(done.asked, of: element), wasSo: done.wasSo)
        }
        if ControlValue.numberRoles.contains(node.role) {
            let steps = node.actions.contains("AXIncrement") && node.actions.contains("AXDecrement")
            let before = await element.heldValue()
            let isInPage = OptionLists(place.items).isInPage(element.item.path)
            let isTyped = isInPage && element.item.interfaces.contains(Element.editableText)
            let give: ((Double) async throws -> Double)? = isTyped ? { number in
                try await element.setText(value)
                return number
            } : element.item.interfaces.contains(Element.value) ? { try await element.setNumber($0, anyway: isInPage && element.item.role == ATSPIRoles.spinButton) } : nil
            let done = try await setter.setNumber(
                value, held: { await element.heldValue() }, set: give,
                step: steps ? { try await element.doAction($0 == .up ? "AXIncrement" : "AXDecrement") } : nil
            )
            return Setting(outcome: done.outcome, readBack: readBack(value, of: element, sent: done.sent, before: before))
        }
        let isMenu = ControlValue.menuRoles.contains(node.role) || isMenuButton(node, items: place.items)
        if isMenu || (node.role == "AXComboBox" && !element.item.interfaces.contains(Element.editableText)) {
            return try await choose(value, in: element, node: node, place: place, context: context)
        }
        if !value.isEmpty { try await FormattedEditor.check(element.item, name: element.name, in: place) }
        let before = isSecure ? nil : await element.heldValue()
        try await element.setText(value)
        guard !isSecure else { return Setting() }
        let check = ValueCheck(asked: value, before: before)
        let outcome = await check.watch { await element.heldValue() }
        if case .refused = outcome, node.role == "AXComboBox", !value.isEmpty {
            do {
                return try await choose(value, in: element, node: node, place: place, context: context)
            } catch where OptionChooser.isFinal(error) {
                throw error
            } catch {
                return Setting(outcome: outcome)
            }
        }
        return Setting(outcome: outcome, readBack: ReadBack(check: check) { await element.heldValue() })
    }

    private static func readBack(_ asked: String, of element: Element, sent: String? = nil, before: String? = nil) -> ReadBack {
        ReadBack(check: ValueCheck(asked: asked, sent: sent, before: before)) { await element.heldValue() }
    }

    /// Whether an element opens something to choose from: a pop-up button, a menu button, a combo
    /// box, or another control that says it has a popup or can expand, and can be pressed.
    static func opens(_ node: RawNode, item: ATSPIItem, in items: [ATSPIItem]) -> Bool {
        if ControlValue.menuRoles.contains(node.role) || node.role == "AXComboBox" || isMenuButton(node, items: items) { return true }
        return node.actions.contains("AXPress") && (item.states.contains(.hasPopup) || item.states.contains(.expandable))
    }

    /// Chooses the option called `wanted` in a control that opens a menu or a list.
    static func choose(
        _ wanted: String, in element: Element, node: RawNode, place: Place, context: ActionContext
    ) async throws -> Setting {
        let control = DesktopOptions(
            element, pressed: pressed(element, node: node, in: place), role: node.role, title: node.title, window: place.window.path,
            aborted: context.shouldAbort
        )
        let before = await control.chosen()
        let done = try await OptionChooser(name: element.name, aborted: context.shouldAbort).choose(wanted, in: control)
        let hasValue = await control.chosen() != nil
        return Setting(
            outcome: done.outcome, readBack: hasValue ? ReadBack(check: ValueCheck(asked: done.asked, before: before)) { await control.chosen() } : nil,
            wasSo: done.wasSo, option: done.asked
        )
    }

    /// Whether the element shows in its window within 400 ms.
    static func comesIntoView(_ element: Element, in place: Place) async -> Bool {
        for _ in 0..<4 {
            var fresh = place
            if let items = try? await ATSPI.items(of: place.app.bus, on: place.connection) { fresh.items = items }
            if let tree = try? await tree(of: fresh, limit: 8000), isInView(element.item.path, in: tree, of: place) { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// Whether the element at `path` shows in its window's tree: all of it, but for a few points at
    /// the edges, or as much as fits in the window and in the scroll areas around it.
    static func isInView(_ path: String, in tree: RawNode, of place: Place) -> Bool {
        isInView(AnyHashable(ATSPIKey(bus: place.app.bus, path: path)), in: tree, clip: place.frame)
    }

    static func isInView(_ key: AnyHashable, in tree: RawNode, clip: CGRect) -> Bool {
        standing(of: key, in: tree, clip: clip).map { shows($0.frame, in: $0.clip) } ?? false
    }

    /// The part of the element with `key` that shows in its window's tree; nil when none does.
    static func visiblePart(of key: AnyHashable, in tree: RawNode, clip: CGRect) -> CGRect? {
        standing(of: key, in: tree, clip: clip).flatMap { $0.clip.isNull ? nil : $0.frame.visiblePart(in: $0.clip) }
    }

    /// Where the element with `key` is in the tree, and what the window and the scroll areas around it
    /// leave of it.
    private static func standing(of key: AnyHashable, in node: RawNode, clip: CGRect) -> (frame: CGRect, clip: CGRect)? {
        if node.key == key { return node.frame.map { ($0, clip) } }
        let inner = node.role == "AXScrollArea" ? node.frame.map { $0.intersection(clip) } ?? clip : clip
        for child in node.children {
            if let found = standing(of: key, in: child, clip: inner) { return found }
        }
        return nil
    }

    private static func shows(_ frame: CGRect, in clip: CGRect) -> Bool {
        guard !clip.isNull, clip.width > 0, clip.height > 0, frame.width > 0, frame.height > 0 else { return false }
        let shown = frame.intersection(clip)
        guard !shown.isNull else { return false }
        return shown.width >= min(frame.width, clip.width) - 24 && shown.height >= min(frame.height, clip.height) - 2 && shown.width > 0
    }
}
