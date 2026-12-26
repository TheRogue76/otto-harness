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
    /// is typed over, and so does one it offers now. False when the bar doesn't take it.
    static func type(_ text: String, into element: AXUIElement) async -> Bool {
        _ = AX.set(element, "AXFocused", kCFBooleanTrue)
        let value = AX.value(element) ?? ""
        let typed = inserting(text, into: value, at: selection(of: element))
        guard AX.set(element, "AXValue", typed.value as CFString) == .success else { return false }
        await dropCompletion(of: typed.value, in: element)
        select(typed.caret, 0, in: element)
        return true
    }

    /// Takes away what the browser has added to `asked` by itself, an address it knows that starts
    /// the same, which return would load instead. A space after the text keeps it from adding it
    /// again and is no part of the address; the cursor is left before it.
    static func dropCompletion(of asked: String, in element: AXUIElement) async {
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(40))
            guard let held = AX.value(element), completion(of: asked, in: held) != nil else { continue }
            AX.set(element, "AXValue", "\(asked) " as CFString)
            select((asked as NSString).length, 0, in: element)
            return
        }
    }

    /// Where in `held` the browser's completion of `asked` is; nil when there is none.
    static func completion(of asked: String, in held: String) -> NSRange? {
        guard !asked.isEmpty, held != asked, held.lowercased().hasPrefix(asked.lowercased()) else { return nil }
        let start = (asked as NSString).length
        return NSRange(location: start, length: (held as NSString).length - start)
    }

    private static func select(_ location: Int, _ length: Int, in element: AXUIElement) {
        var range = CFRange(location: location, length: length)
        if let value = AXValueCreate(.cfRange, &range) { AX.set(element, "AXSelectedTextRange", value) }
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
            ? "return doesn't load it while the window is minimized: window restore, then key return."
            : "the page isn't loaded until key return."
        return Notice(
            kind: ActionEffect.addressKind,
            message: "The text only stands in the address bar; \(how) go \(address(in: held)) sets and loads it in one line, and open \(address(in: held)) does in a new tab."
        )
    }

    /// `text` as an address to open: as it is, with `https://` when that is all it lacks, `http://`
    /// for one on this computer or by number, or a placeholder when it is no address.
    static func address(in text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if LaunchMethod.isURL(text) { return text }
        let isLocal = text.range(of: #"^(localhost|\d{1,3}(\.\d{1,3}){3})(:\d+)?(/\S*)?$"#, options: .regularExpression) != nil
        if isLocal { return "http://\(text)" }
        let isHost = text.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+(:\d+)?(/\S*)?$"#, options: .regularExpression) != nil
        return isHost ? "https://\(text)" : "<url>"
    }
}
