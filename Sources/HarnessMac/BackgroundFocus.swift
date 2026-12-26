import AppKit
import ApplicationServices
import HarnessCore
import HarnessProtocol

/// Puts the keyboard focus of an app that isn't in front in one of its elements, and leaves the
/// user's app in front.
enum BackgroundFocus {
    /// How long a text field is given to say that it has the focus.
    static let patience: Duration = .milliseconds(150)
    /// How long it is watched whether the app comes forward with the focus.
    static let watch: Duration = .milliseconds(200)

    /// Gives `element` the focus. WebKit brings its app forward when an element of a page is told to
    /// take the focus, but not when the cursor is put in a field, which focuses it all the same; for
    /// any other element a pause of the user's typing is waited for, and the front is given back as soon
    /// as it is taken. Throws when they don't pause.
    @discardableResult
    static func give(to element: AXUIElement, role: String, app: AppRef) async throws -> AXError {
        guard await AppControl.frontmostPID() != app.pid, await HiddenTrees.shared.engine(for: app) != .chromium,
              isInPage(element, role: AX.role, parent: { AX.element($0, "AXParent") }) else {
            return AX.set(element, "AXFocused", kCFBooleanTrue)
        }
        guard !hasFocus(element) else { return .success }
        if ["AXTextField", "AXTextArea", "AXComboBox"].contains(role), await putCursor(in: element) { return .success }
        try await UserActivity.guardFocusChange(for: app.name)
        let front = await AppControl.frontmostPID()
        let started = Date()
        let error = AX.set(element, "AXFocused", kCFBooleanTrue)
        guard error == .success, let front, front != app.pid else { return error }
        await returnFront(to: front, from: app.pid, since: started)
        return error
    }

    /// Whether `element` is part of a web page.
    static func isInPage<Element>(_ element: Element, role: (Element) -> String, parent: (Element) -> Element?) -> Bool {
        var current = parent(element)
        for _ in 0..<100 {
            guard let node = current else { return false }
            switch role(node) {
            case "AXWebArea": return true
            case "AXWindow", "AXApplication": return false
            default: current = parent(node)
            }
        }
        return false
    }

    /// The element in the page of `window` that says it has the focus, for an app that names none itself
    /// because it isn't in front, as Safari does. A page is only searched for a moment when the element
    /// isn't `isNeeded`.
    static func holder(in window: WindowService.Window, of app: AppRef, isNeeded: Bool) async -> AXUIElement? {
        guard await HiddenTrees.shared.engine(for: app) != .chromium, BrowserWindow(window.element).page != nil else { return nil }
        var limits = ElementResolver.searchLimits
        if !isNeeded { limits.timeBudget = 0.5 }
        return holder(in: AXReader(limits).read(window.content))?.element
    }

    /// The element in the page of `root` that says it has the focus; nil when none does.
    static func holder(in root: RawNode) -> RawNode? {
        var found: RawNode?
        func visit(_ node: RawNode) {
            if node.focused == true, !["AXWebArea", "AXScrollArea"].contains(node.role) { found = node }
            node.children.forEach(visit)
        }
        ElementSearch.page(in: root).map(visit)
        return found
    }

    private static func hasFocus(_ element: AXUIElement) -> Bool { (AX.attribute(element, "AXFocused") as? Bool) == true }

    /// Puts the cursor where it is in a field, or at its start; whether the field has the focus then.
    private static func putCursor(in field: AXUIElement) async -> Bool {
        var start = CFRange(location: 0, length: 0)
        let range = AX.attribute(field, "AXSelectedTextRange") ?? AXValueCreate(.cfRange, &start)
        guard let range, AX.set(field, "AXSelectedTextRange", range) == .success else { return false }
        return await BrowserNavigation.waitUntil(within: patience) { hasFocus(field) }
    }

    /// Gives `front` its place back when `app` has taken it, once, unless the user has clicked since
    /// `started`, which may be what brought the app forward.
    private static func returnFront(to front: pid_t, from app: pid_t, since started: Date) async {
        let deadline = ContinuousClock.now + watch
        while ContinuousClock.now < deadline {
            if SkyLight.frontProcessPID() == app {
                guard !UserInput.happened([.click], after: started) else { return }
                AX.set(AX.application(front), "AXFrontmost", kCFBooleanTrue)
                return
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
    }
}
