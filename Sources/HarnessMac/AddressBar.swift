import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// A browser's address bar, where a text put through accessibility only stands until return loads it.
enum AddressBar {
    /// Safari's identifier for its address field.
    private static let safari = "WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD"

    /// Whether `element`, a text field, is the address bar of a browser: a field in the browser's
    /// own bar, outside any page.
    static func holds(_ element: AXUIElement, role: String, app: AppRef) async -> Bool {
        guard role == "AXTextField" || role == "AXComboBox" else { return false }
        if AX.string(element, "AXIdentifier") == safari { return true }
        guard await HiddenTrees.shared.engine(for: app) == .chromium else { return false }
        var current = AX.element(element, "AXParent")
        for _ in 0..<30 {
            guard let node = current else { return false }
            let role = AX.role(node)
            if role == "AXToolbar" { return true }
            if role == "AXWebArea" || role == "AXWindow" { return false }
            current = AX.element(node, "AXParent")
        }
        return false
    }

    /// Sets the text that was typed into `element` once more as its value: a Chromium browser goes
    /// by a value that is set and not by a text that is inserted, so return would load nothing.
    static func keepTyped(in element: AXUIElement) {
        guard let value = AX.value(element) else { return }
        AX.set(element, "AXValue", value as CFString)
    }

    /// The notice that the text only stands in the address bar, and what loads it; return doesn't
    /// in a minimized window.
    static func notLoaded(_ text: String, minimized: Bool) -> Notice {
        let how = minimized
            ? "return doesn't load it while the window is minimized: `window restore` it, then `key return`."
            : "the page isn't loaded until `key return`."
        return Notice(
            kind: ActionEffect.addressKind,
            message: "The text only stands in the address bar; \(how) `launch \(address(in: text))` opens it in a tab."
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
