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
    /// result wasn't diffed. A keyboard focus that moved counts as a change. `outcome`, what a set
    /// left in the element, decides by itself when it was read. A notice that the element went back
    /// to what it held means no change, unless something else in the window changed, which leaves
    /// it unverifiable.
    package static func judge(_ result: inout ActionResult, step: Step, checked: Bool, outcome: SetValue.Outcome? = nil) {
        if result.notices.contains(where: { $0.kind == SetValue.revertedKind }) {
            let element = result.element?.ref
            let elsewhere = result.moreChanges > 0 || result.changes.contains { $0.node.ref != element && !isOnlyFocus($0) }
            result.effect = elsewhere ? "unverifiable" : "noChange"
            result.suggestion = elsewhere
                ? "The element is as it was, but the window changed; check whether the value was taken another way, as a tag for example."
                : "The app put its own value back. `focus` it and `type`, or choose the value the way a user would."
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
        let changed = !result.changes.isEmpty || result.moreChanges > 0 || !(result.destination?.changes.isEmpty ?? true)
            || result.focus != nil
        let assessed = assess(step: step, via: result.via, changed: changed, notices: result.notices.map(\.kind), checked: checked)
        result.effect = assessed.effect
        result.suggestion = assessed.suggestion
    }

    /// Whether all that changed in an element is that it gained or lost the keyboard focus.
    private static func isOnlyFocus(_ change: UIChange) -> Bool {
        guard var before = change.before else { return false }
        before.focused = change.node.focused
        return before == change.node
    }

    package static func assess(step: Step, via: String, changed: Bool, notices: [String], checked: Bool) -> (effect: String, suggestion: String?) {
        guard checked else { return ("unverifiable", "The result wasn't checked; take a snapshot to see it.") }
        if changed || notices.contains(where: ["windowOpened", "windowClosed", "pixelsOnly", "changedOutOfView", "fieldHoldsText"].contains) {
            return ("confirmed", nil)
        }
        if notices.contains("fieldUnreadable") {
            return ("unverifiable", "Nothing Otto can see changed, and it can't read this field's value, so it can't tell whether the text went in; take a screenshot to check.")
        }
        if notices.contains("backgroundUnconfirmed") {
            return ("unverifiable", "Nothing visible changed after the background click, and it wasn't repeated in case it worked out of sight. If it didn't take, repeat it with real=true (CLI --real).")
        }
        let realMouse = via == "real input"
        switch step {
        case .element(.key):
            return ("unverifiable", "Keys can do things the tree doesn't show, like saving or copying; take a screenshot if it matters. A shortcut that needs the app in front works after `window activate`, or with real=true.")
        case .menu:
            return ("unverifiable", "Menu commands can change things the tree doesn't show, like the clipboard or files; check another way if it matters.")
        case .pointer(.hover):
            return ("unverifiable", "Hover effects such as tooltips are often not in the tree; take a screenshot to see them.")
        case .element(.scrollTo), .pointer(.scroll), .pointer(.swipe):
            return ("unverifiable", "Scrolling moves elements without changing them, so the tree can't show it; `snapshot --since last` lists what came into view.")
        case .element(.press) where !realMouse:
            return ("noChange", "The app took the press but nothing in the window changed. Look for a sheet or another window (`windows`), check it's the right element, or try `click` on it.")
        case .element(.setValue):
            return ("noChange", "The field may already hold that value, or save only when editing ends: send `key tab` or `key return`.")
        case .element(.type), .element(.paste):
            return ("noChange", "If the text didn't appear, give the field focus first (`focus`) or type with real=true.")
        case .element(.focus):
            return ("noChange", "It may already have had focus.")
        case .element(.select):
            return ("noChange", "It may already have been selected.")
        case .element(.increment), .element(.decrement):
            return ("noChange", "It may be at its limit.")
        case .pointer(.drag):
            return ("noChange", "Nothing changed where the drag started or ended. The drop may need a longer hold (hold) or another spot; take a snapshot of the destination.")
        case .element(.press), .pointer(.click), .pointer(.doubleClick), .pointer(.rightClick), .pointer(.longPress):
            return ("noChange", "Nothing changed after clicking. Check the point with `screenshot --grid 100`, find the target with `find --ocr`, or make sure nothing covers it.")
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
        guard let now else { return ("unverifiable", "The window isn't listed now; `windows` shows the app's windows.") }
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
                ? ("confirmed", nil) : ("unverifiable", "The change may still be under way; take a screenshot to check.")
        }
    }
}
