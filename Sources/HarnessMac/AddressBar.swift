import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// A browser's address bar, where a text put through accessibility only stands until return loads it.
enum AddressBar {
    /// Safari's identifier for its address field.
    private static let safari = "WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD"

    /// Whether `element`, a text field, is the address bar of a Chromium browser or Safari: a field
    /// in a bar of the browser's own, not in one that a page draws.
    static func holds(_ element: AXUIElement, role: String, app: AppRef) async -> Bool {
        guard role == "AXTextField" || role == "AXComboBox" else { return false }
        let isSafaris = AX.string(element, "AXIdentifier") == safari
        if !isSafaris, await HiddenTrees.shared.engine(for: app) != .chromium { return false }
        return isInBrowsersBar(element, role: AX.role, parent: { AX.element($0, "AXParent") })
    }

    /// Whether the elements above `element` lead to its window through a toolbar and no page, as a
    /// toolbar in a page doesn't.
    static func isInBrowsersBar<Element>(_ element: Element, role: (Element) -> String, parent: (Element) -> Element?) -> Bool {
        var current = parent(element)
        var hasBar = false
        for _ in 0..<60 {
            guard let node = current else { return false }
            switch role(node) {
            case "AXWebArea": return false
            case "AXWindow": return hasBar
            case "AXToolbar": hasBar = true
            default: break
            }
            current = parent(node)
        }
        return false
    }

    /// Types `text` into the bar at its cursor by setting its whole value: a Chromium browser goes
    /// by a value that is set and not by a text that is inserted, so return would load nothing. The
    /// cursor ends after the text, and a completion the browser had offered goes, as it does when it
    /// is typed over. False when the bar doesn't take it.
    static func type(_ text: String, into element: AXUIElement) -> Bool {
        _ = AX.set(element, "AXFocused", kCFBooleanTrue)
        let value = AX.value(element) ?? ""
        let typed = inserting(text, into: value, at: selection(of: element))
        guard AX.set(element, "AXValue", typed.value as CFString) == .success else { return false }
        var caret = CFRange(location: typed.caret, length: 0)
        if let range = AXValueCreate(.cfRange, &caret) { AX.set(element, "AXSelectedTextRange", range) }
        return true
    }

    private static func selection(of element: AXUIElement) -> CFRange? {
        guard let value = AX.attribute(element, "AXSelectedTextRange"), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
    }

    /// `value` with `text` in place of what is selected in it, or at its end when that isn't known,
    /// and where the cursor stands then, counted in UTF-16 units.
    static func inserting(_ text: String, into value: String, at selection: CFRange?) -> (value: String, caret: Int) {
        let whole = value as NSString
        var range = NSRange(location: whole.length, length: 0)
        if let selection, selection.location >= 0, selection.length >= 0, selection.location + selection.length <= whole.length {
            range = NSRange(location: selection.location, length: selection.length)
        }
        return (whole.replacingCharacters(in: range, with: text), range.location + (text as NSString).length)
    }

    /// The notice that what the bar holds only stands in it, and what loads it; return doesn't in a
    /// minimized window. Nil for an empty bar, where there is nothing to load.
    static func notLoaded(_ held: String, minimized: Bool) -> Notice? {
        guard !held.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let how = minimized
            ? "return doesn't load it while the window is minimized: `window restore` it, then `key return`."
            : "the page isn't loaded until `key return`."
        return Notice(
            kind: ActionEffect.addressKind,
            message: "The text only stands in the address bar; \(how) `launch \(address(in: held))` opens it in a tab."
        )
    }

    /// `text` as an address to open: as it is, with `https://` when that is all it lacks, or a
    /// placeholder when it is no address.
    static func address(in text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if LaunchMethod.isURL(text) { return text }
        let isHost = text.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+(:\d+)?(/\S*)?$"#, options: .regularExpression) != nil
        return isHost ? "https://\(text)" : "<url>"
    }
}
