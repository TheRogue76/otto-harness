import AppKit
import ApplicationServices
import HarnessCore

/// Helpers over the C accessibility API.
public enum AX {
    public static func application(_ pid: pid_t) -> AXUIElement {
        AXUIElementCreateApplication(pid)
    }

    public static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard OwnWindows.reaching(element, { AXUIElementCopyAttributeValue(element, name as CFString, &value) }) == .success else { return nil }
        return value
    }

    public static func string(_ element: AXUIElement, _ name: String) -> String? {
        guard let value = attribute(element, name) as? String, !value.isEmpty else { return nil }
        return value
    }

    public static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
        (attribute(element, name) as? [AXUIElement]) ?? []
    }

    public static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    public static func children(_ element: AXUIElement) -> [AXUIElement] {
        elements(element, "AXChildren")
    }

    public static func role(_ element: AXUIElement) -> String {
        string(element, "AXRole") ?? "?"
    }

    /// AXValue as text, whatever its underlying type.
    public static func value(_ element: AXUIElement) -> String? {
        switch attribute(element, "AXValue") {
        case let text as String: text
        case let number as NSNumber: text(of: number)
        default: nil
        }
    }

    /// A number as a value shows it, one with a fraction as `Double.plain` writes it.
    static func text(of number: NSNumber) -> String {
        CFNumberIsFloatType(number) ? number.doubleValue.plain : number.stringValue
    }

    /// The best human-readable name: title, then description, then placeholder or help.
    public static func label(_ element: AXUIElement) -> String? {
        string(element, "AXTitle") ?? string(element, "AXDescription")
            ?? string(element, "AXPlaceholderValue") ?? string(element, "AXHelp")
    }

    /// The element's frame in global screen coordinates, top-left origin; nil when missing or not
    /// finite.
    public static func frame(_ element: AXUIElement) -> CGRect? {
        guard let position = attribute(element, "AXPosition"), let size = attribute(element, "AXSize"),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &origin)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        guard [origin.x, origin.y, extent.width, extent.height].allSatisfy(\.isFinite) else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    public static func actions(_ element: AXUIElement) -> [String] {
        var names: CFArray?
        guard OwnWindows.reaching(element, { AXUIElementCopyActionNames(element, &names) }) == .success else { return [] }
        return (names as? [String]) ?? []
    }

    /// Scrolls `element` into view: through the nearest ancestor that can scroll itself into view,
    /// else by moving the enclosing scroll area's scroll bars.
    @discardableResult
    public static func scrollIntoView(_ element: AXUIElement) -> AXError {
        var current: AXUIElement? = element
        while let node = current, role(node) != "AXWindow" {
            if actions(node).contains("AXScrollToVisible") { return perform(node, "AXScrollToVisible") }
            current = self.element(node, "AXParent")
        }
        return scrollWithScrollBars(element)
    }

    /// How high all a scroll area scrolls over is, items it hasn't made yet included; nil when it
    /// doesn't say.
    static func contentHeight(_ area: AXUIElement) -> CGFloat? {
        guard let value = attribute(area, "AXContentSize"), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(value as! AXValue, .cgSize, &size), size.height.isFinite, size.height > 0 else { return nil }
        return size.height
    }

    /// Centers `element` in its nearest scroll area by setting the scroll bars' values.
    static func scrollWithScrollBars(_ element: AXUIElement) -> AXError {
        guard let target = frame(element) else { return .failure }
        var current = self.element(element, "AXParent")
        while let node = current, role(node) != "AXWindow" {
            if role(node) == "AXScrollArea", let visible = frame(node),
               let content = children(node).first(where: { role($0) != "AXScrollBar" }), let document = frame(content) {
                let height = max(document.height, contentHeight(node) ?? 0)
                let vertical = scroll(node, bar: "AXVerticalScrollBar", by: target.midY - visible.midY, range: height - visible.height)
                let horizontal = scroll(node, bar: "AXHorizontalScrollBar", by: target.midX - visible.midX, range: document.width - visible.width)
                if vertical || horizontal { return .success }
            }
            current = self.element(node, "AXParent")
        }
        return .actionUnsupported
    }

    static func scroll(_ area: AXUIElement, bar name: String, by offset: CGFloat, range: CGFloat) -> Bool {
        guard range > 1, abs(offset) >= 1, let bar = element(area, name) else { return false }
        let position = (attribute(bar, "AXValue") as? Double) ?? 0
        let target = min(1, max(0, position + Double(offset / range)))
        return set(bar, "AXValue", NSNumber(value: target)) == .success
    }

    @discardableResult
    public static func perform(_ element: AXUIElement, _ action: String) -> AXError {
        OwnWindows.reaching(element) { AXUIElementPerformAction(element, action as CFString) }
    }

    @discardableResult
    public static func set(_ element: AXUIElement, _ name: String, _ value: CFTypeRef) -> AXError {
        OwnWindows.reaching(element) { AXUIElementSetAttributeValue(element, name as CFString, value) }
    }

    /// Caps how long one AX call may block on an unresponsive app.
    public static func setTimeout(_ element: AXUIElement, seconds: Float) {
        AXUIElementSetMessagingTimeout(element, seconds)
    }

    /// The first element under `root` that matches, searching depth-first.
    public static func first(
        under root: AXUIElement, maxDepth: Int = 40, where matches: (AXUIElement) -> Bool
    ) -> AXUIElement? {
        if matches(root) { return root }
        guard maxDepth > 0 else { return nil }
        for child in children(root) {
            if let found = first(under: child, maxDepth: maxDepth - 1, where: matches) { return found }
        }
        return nil
    }
}

public enum RunningApps {
    /// Finds a running app by bundle ID or name, case-insensitively, or by pid.
    @MainActor
    public static func find(_ query: String) -> (pid: pid_t, name: String)? {
        let needle = query.lowercased()
        let app = NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier?.lowercased() == needle || $0.localizedName?.lowercased() == needle
                || pid_t(query) == $0.processIdentifier
        }
        guard let app else { return nil }
        return (app.processIdentifier, app.localizedName ?? query)
    }
}

/// Accessibility elements of windows that the app's `AXWindows` leaves out, such as a window on a
/// Space that isn't showing, found by their element IDs as window switchers do.
enum RemoteElements {
    private typealias CreateWithRemoteToken = @convention(c) (CFData) -> Unmanaged<AXUIElement>?

    private static let create: CreateWithRemoteToken? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementCreateWithRemoteToken")
        .map { unsafeBitCast($0, to: CreateWithRemoteToken.self) }

    /// The window element of window `id` of `pid` among the first `tries` element IDs; nil when
    /// the app hasn't handed it out yet, or the call is missing.
    static func window(pid: pid_t, id: CGWindowID, tries: UInt64 = 5000) -> AXUIElement? {
        lookup(pid: pid, id: id, tries: tries)?.element
    }

    /// The window element and its element ID, for the spike that reports both.
    static func lookup(pid: pid_t, id: CGWindowID, tries: UInt64) -> (element: AXUIElement, elementID: UInt64)? {
        guard let create else { return nil }
        var token = Data(count: 20)
        token.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
        token.replaceSubrange(4..<8, with: withUnsafeBytes(of: Int32(0)) { Data($0) })
        token.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636F_636F)) { Data($0) })
        for elementID in 0..<tries {
            token.replaceSubrange(12..<20, with: withUnsafeBytes(of: elementID) { Data($0) })
            guard let element = create(token as CFData)?.takeRetainedValue(),
                  WindowService.windowID(of: element) == id, AX.role(element) == "AXWindow" else { continue }
            return (element, elementID)
        }
        return nil
    }
}
