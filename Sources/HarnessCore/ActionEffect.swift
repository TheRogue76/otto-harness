import Foundation
import HarnessProtocol

/// Whether an action visibly did something, and what to try when it didn't.
package enum ActionEffect {
    package enum Step: Equatable {
        case element(ElementAction)
        case pointer(PointerAction)
        case menu
    }

    /// Sets the result's effect and suggestion from what it saw; `checked` is false when the
    /// result wasn't diffed. A keyboard focus that moved counts as a change, but for text sent to a field. `outcome`, the
    /// action's own result read back, decides by itself when it was read: the value a set left,
    /// or `took` for a focus, a selection or a scroll that is as asked, whether or not it was
    /// before. A notice that the element went back
    /// to what it held means no change, unless something else in the window changed, which leaves
    /// it unverifiable.
    package static func judge(_ result: inout ActionResult, step: Step, checked: Bool, outcome: SetValue.Outcome? = nil) {
        if result.notices.contains(where: { $0.kind == SetValue.revertedKind }) {
            let element = result.element?.ref
            let elsewhere = result.moreChanges > 0 || result.changes.contains { $0.node.ref != element && !isOnlyFocus($0) }
            result.effect = elsewhere ? "unverifiable" : "noChange"
            result.suggestion = elsewhere
                ? "The element is as it was, but the window changed; check whether the value was taken another way, as a tag for example."
                : "The app put its own value back. \(SetValue.advice(for: result.element?.role ?? ""))"
            return
        }
        if result.notices.contains(where: { $0.kind == addressKind }) {
            result.effect = "unverifiable"
            result.suggestion = nil
            return
        }
        switch outcome {
        case .took?, .reformatted?:
            result.effect = "confirmed"
            result.suggestion = nil
            return
        case .changed?:
            result.effect = "unverifiable"
            result.suggestion = "What it holds isn't what was asked; check that it is what was meant."
            return
        case .refused?, .unread?, nil:
            break
        }
        let isText = [.element(.type), .element(.paste)].contains(step)
        let hasChangedThere = !(result.destination?.changes.isEmpty ?? true)
        let changed = hasChangedThere || changed(result, focusConfirms: !isText)
        let assessed = assess(step: step, via: result.via, changed: changed, notices: result.notices.map(\.kind), checked: checked)
        result.effect = assessed.effect
        result.suggestion = assessed.suggestion
    }

    /// What an early reply says of an action that has shown nothing yet.
    package static let sentAdvice = "It was sent, and nothing has shown yet; whatever reads the window next waits for it to settle."

    /// Sets an early reply's effect from what has shown by then, unless the action's own result
    /// already did: `confirmed` when something changed, and otherwise `unverifiable`, never
    /// `noChange`, since the effect may still be on its way. Without `focusConfirms`, for text sent
    /// to a field, a keyboard focus that moved isn't one.
    package static func judgeEarly(_ early: inout ActionResult, focusConfirms: Bool = true) {
        guard early.effect == nil else { return }
        let hasNotice = early.notices.contains { showing.contains($0.kind) }
        let hasShown = hasNotice || changed(early, focusConfirms: focusConfirms)
        early.effect = hasShown ? "confirmed" : "unverifiable"
        early.suggestion = hasShown ? nil : sentAdvice
    }

    /// Whether a result lists a change; without `focusConfirms`, one that is more than the keyboard
    /// focus moving.
    package static func changed(_ result: ActionResult, focusConfirms: Bool) -> Bool {
        if result.moreChanges > 0 { return true }
        if focusConfirms { return !result.changes.isEmpty || result.focus != nil }
        return result.changes.contains { !isOnlyFocus($0) }
    }

    /// The kinds of notice that say an action did something the changes don't list.
    private static let showing: Set<String> = [
        "windowOpened", "windowClosed", "appQuit", "pixelsOnly", "changedOutOfView", "fieldHoldsText",
    ]

    /// The kind of the notice that a text stands in a browser's address bar without being loaded,
    /// which leaves the action unverifiable whatever the bar shows.
    package static let addressKind = "addressNotLoaded"

    /// The kind of the notice that a field is still being edited.
    package static let editingKind = "editing"

    /// Puts the notice that a field called for in `result` is still being edited among its
    /// notices, or takes it out: it goes there when the field holds the value it was given and
    /// nothing outside it changed, since an app that keeps a value only when editing ends shows
    /// no other sign of it. `text` is what the field holds.
    package static func noteEditing(_ result: inout ActionResult, outcome: SetValue.Outcome?, text: String?) {
        result.notices.removeAll { $0.kind == editingKind }
        guard let field = result.element, result.moreChanges == 0 else { return }
        switch outcome {
        case .refused?, .unread?, nil: return
        case .took?, .reformatted?, .changed?: break
        }
        let sawElsewhere = result.changes.contains { !isOnlyFocus($0) && !isPart($0, of: field, holding: text) }
            || result.notices.contains { ["windowOpened", "windowClosed", "changedOutOfView"].contains($0.kind) }
        guard !sawElsewhere else { return }
        result.notices.append(Notice(
            kind: editingKind,
            message: "The field holds the value, but nothing else in the window took it: the app may save it only when editing ends. If it should show elsewhere, key tab or key return ends the editing."
        ))
    }

    /// Whether a change is in `field` itself: the field, or a text inside its frame that is what
    /// it holds.
    private static func isPart(_ change: UIChange, of field: UINode, holding text: String?) -> Bool {
        if change.node.ref == field.ref { return true }
        guard change.node.role == "AXStaticText", let outer = field.frame, let inner = change.node.frame ?? change.before?.frame else { return false }
        let isInside = inner.midX >= outer.x && inner.midX <= outer.x + outer.width && inner.midY >= outer.y && inner.midY <= outer.y + outer.height
        return isInside && (change.kind == "removed" || text == nil || change.node.value.map { text?.contains($0) == true } == true)
    }

    /// What `window close` did: the window closed, or was only asked to while it is still open.
    package static func closed(_ name: String, stillOpen: Bool) -> String {
        stillOpen ? "asked \(name) to close" : "closed \(name)"
    }

    /// Whether all that changed in an element is that it gained or lost the keyboard focus.
    private static func isOnlyFocus(_ change: UIChange) -> Bool {
        guard var before = change.before else { return false }
        before.focused = change.node.focused
        return before == change.node
    }

    package static func assess(step: Step, via: String, changed: Bool, notices: [String], checked: Bool) -> (effect: String, suggestion: String?) {
        guard checked else { return ("unverifiable", "The result wasn't checked; look to see it.") }
        if changed || notices.contains(where: showing.contains) {
            return ("confirmed", nil)
        }
        if notices.contains("fieldUnreadable") {
            return ("unverifiable", "Nothing Otto can see changed, and it can't read this field's value, so it can't tell whether the text went in; take a picture to check.")
        }
        if notices.contains("backgroundUnconfirmed") {
            return ("unverifiable", "Nothing visible changed after the background click, and it wasn't repeated in case it worked out of sight. If it didn't take, repeat it with click real.")
        }
        let realMouse = via == "real input"
        switch step {
        case .element(.key):
            return ("unverifiable", "Keys can do things the tree doesn't show, like saving or copying; take a picture if it matters. Some shortcuts only work in the app that is in front.")
        case .menu:
            return ("unverifiable", "Menu commands can change things the tree doesn't show, like the clipboard or files; check another way if it matters.")
        case .pointer(.hover):
            return ("unverifiable", "Hover effects such as tooltips are often not in the tree; take a picture to see them.")
        case .element(.scrollTo), .pointer(.scroll), .pointer(.swipe):
            return ("unverifiable", "Scrolling moves elements without changing them, so the tree can't show it; look lists what is in view now.")
        case .element(.press) where !realMouse:
            return ("noChange", "The app took the press but nothing in the window changed. Look for a sheet or another window (windows lists them), check it's the right element, or try click on it.")
        case .element(.setValue):
            return ("noChange", "The field may already hold that value, or save only when editing ends: key tab or key return ends the editing.")
        case .element(.type), .element(.paste):
            return ("noChange", "If the text didn't appear, give the field focus first (focus <el>), or write type real \"<text>\".")
        case .element(.chooseFile):
            return ("unverifiable", "Take a look at the window to see what it made of the file.")
        case .element(.focus):
            return ("noChange", "It may already have had focus.")
        case .element(.select):
            return ("noChange", "It may already have been selected.")
        case .element(.increment), .element(.decrement):
            return ("noChange", "It may be at its limit.")
        case .pointer(.drag):
            return ("noChange", "Nothing changed where the drag started or ended. The drop may need to be held longer first (drag <el> to <el> hold 1) or another spot; look at the destination.")
        case .element(.press), .pointer(.click), .pointer(.doubleClick), .pointer(.rightClick), .pointer(.longPress):
            return ("noChange", "Nothing changed after clicking. Check the point with see, find the target with find ocr <text>, or make sure nothing covers it.")
        }
    }

    /// The effect of a window action from the window as it was and is now (nil when it's gone),
    /// and whether it is full screen now, when that's known.
    package static func window(
        _ params: WindowActionMethod.Params, before: WindowInfo, now: WindowInfo?, fullScreen: Bool? = nil
    ) -> (effect: String, suggestion: String?) {
        if params.action == .close {
            return now == nil ? ("confirmed", nil) : ("noChange", nil)
        }
        guard let now else { return ("unverifiable", "The window isn't listed now; windows shows the app's windows.") }
        func arranged(_ asked: (Double?, Double?), _ old: (Double, Double), _ new: (Double, Double)) -> (effect: String, suggestion: String?) {
            let there = abs((asked.0 ?? new.0) - new.0) <= 1 && abs((asked.1 ?? new.1) - new.1) <= 1
            return there || old != new ? ("confirmed", nil) : ("noChange", "The window stayed as it was; its app may not allow it.")
        }
        switch params.action {
        case .activate, .close:
            return ("confirmed", nil)
        case .move:
            return arranged((params.x, params.y), (before.frame.x, before.frame.y), (now.frame.x, now.frame.y))
        case .resize:
            return arranged((params.width, params.height), (before.frame.width, before.frame.height), (now.frame.width, now.frame.height))
        case .minimize, .restore:
            return now.minimized == (params.action == .minimize) ? ("confirmed", nil) : ("noChange", "The window stayed as it was; its app may not allow it.")
        case .fullscreen, .exitFullscreen:
            return fullScreen == (params.action == .fullscreen)
                ? ("confirmed", nil) : ("unverifiable", "The change may still be under way; take a picture to check.")
        }
    }
}
