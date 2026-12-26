import AppKit
import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// The browsers Otto can send to an address.
enum BrowserKind {
    case chromium, safari

    private static let safaris: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]

    /// The kind of browser `app` is; nil for any other app, and for a browser made from another
    /// source, such as Firefox.
    static func of(_ app: AppRef) async -> BrowserKind? {
        if let identifier = app.bundleIdentifier, safaris.contains(identifier) { return .safari }
        guard LaunchWindow.isBrowser(NSRunningApplication(processIdentifier: app.pid)?.bundleURL) else { return nil }
        return await HiddenTrees.shared.engine(for: app) == .chromium ? .chromium : nil
    }
}

/// The controls of a browser's window that Otto uses, known by the names their makers gave them,
/// which are the same in every language.
struct BrowserControls {
    /// The address bar.
    var bar: AXUIElement

    /// The button that loads the page again, or stops it while it loads.
    var reload: AXUIElement?

    /// A Chromium browser's class for the address bar.
    private static let omnibox = "OmniboxViewViews"
    /// What both kinds of browser call the button that loads the page again: its class in a Chromium
    /// browser and its identifier in Safari's.
    private static let reloadButton = "ReloadButton"

    /// The most elements looked at.
    private static let limit = 600

    /// Looks for the controls of `window`, outside its page; nil when it has no address bar, as a
    /// window that an app or a pop-up page has to itself. A text field that is no address bar, such
    /// as one of a side panel, is passed by.
    init?(_ window: AXUIElement, of app: AppRef) async {
        var queue = AX.children(window)
        var next = 0
        while next < min(queue.count, Self.limit) {
            let element = queue[next]
            next += 1
            let role = AX.role(element)
            switch role {
            case "AXWebArea", "AXSheet", "AXMenu", "AXOutline", "AXTable", "AXList": continue
            case "AXButton":
                if reload == nil, Self.classes(of: element).contains(Self.reloadButton) || AX.string(element, "AXIdentifier") == Self.reloadButton { reload = element }
            case "AXTextField", "AXComboBox":
                if Self.classes(of: element).contains(Self.omnibox) {
                    bar = element
                    return
                }
                if await AddressBar.holds(element, role: role, app: app) {
                    bar = element
                    return
                }
            default: queue += AX.children(element)
            }
        }
        return nil
    }

    private static func classes(of element: AXUIElement) -> [String] {
        AX.attribute(element, "AXDOMClassList") as? [String] ?? []
    }

    /// The item of the app's menus that opens a tab, by its shortcut, which is ⌘T in every language.
    static func newTabItem(of app: AppRef) -> AXUIElement? {
        guard let bar = AX.element(AX.application(app.pid), "AXMenuBar") else { return nil }
        for menu in AX.children(bar).dropFirst().prefix(3).flatMap(AX.children) {
            let found = AX.children(menu).first { item in
                AX.string(item, "AXMenuItemCmdChar") == "T" && (AX.attribute(item, "AXMenuItemCmdModifiers") as? Int) == 0
            }
            if let found { return found }
        }
        return nil
    }
}

