import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// The controls of a browser's window that Otto uses, known by the names their makers gave them,
/// which are the same in every language.
struct BrowserControls {
    /// The address bar.
    var bar: AXUIElement
    /// Whether it is Safari's, which loads what the bar holds when it is confirmed.
    var isSafari: Bool

    /// The button that loads the page again, in a Chromium browser.
    var reload: AXUIElement?

    /// A Chromium browser's classes for the address bar and the button that loads the page again.
    private static let omnibox = "OmniboxViewViews"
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
                if reload == nil, Self.classes(of: element).contains(Self.reloadButton) { reload = element }
            case "AXTextField", "AXComboBox":
                if Self.classes(of: element).contains(Self.omnibox) {
                    (bar, isSafari) = (element, false)
                    return
                }
                if await AddressBar.holds(element, role: role, app: app) {
                    (bar, isSafari) = (element, AX.actions(element).contains("AXConfirm"))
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

/// What a browser's window says of the page in the tab showing.
struct PageState {
    /// The page's element, another one for every page that is loaded; nil while there is none.
    var page: ElementKey?
    /// The page's address; empty when it isn't given.
    var url: String
    var title: String
    /// Whether the page is loading, as far as the browser says.
    var isLoading: Bool
    /// What stands in the address bar.
    var bar: String
    /// What a Chromium browser says of the button that loads the page again, which stops the page
    /// while it loads and then says something else.
    var reload: Data?

    init(page: ElementKey?, url: String, title: String, isLoading: Bool = false, bar: String = "", reload: Data? = nil) {
        (self.page, self.url, self.title, self.isLoading, self.bar, self.reload) = (page, url, title, isLoading, bar, reload)
    }

    init(of window: AXUIElement, controls: BrowserControls) {
        bar = AX.value(controls.bar) ?? ""
        reload = controls.reload.flatMap { AX.attribute($0, "AXCustomContent") as? Data }
        guard let page = BrowserWindow(window).page else {
            (self.page, title, isLoading) = (nil, "", false)
            url = AX.string(window, "AXDocument") ?? ""
            return
        }
        self.page = ElementKey(page)
        url = AXReader.urlText(AX.attribute(page, "AXURL") as AnyObject?) ?? ""
        title = AX.string(page, "AXTitle") ?? AX.string(page, "AXDescription") ?? ""
        let progress = (AX.attribute(page, "AXLoadingProgress") as? Double) ?? 1
        isLoading = (AX.attribute(page, "AXLoaded") as? Bool) == false || progress < 1 || Self.saysLoading(page)
    }

    /// Whether Safari says that the view holding the page hasn't loaded it.
    private static func saysLoading(_ page: AXUIElement) -> Bool {
        var current = AX.element(page, "AXParent")
        for _ in 0..<6 {
            guard let view = current else { return false }
            if let name = AX.string(view, "AXIdentifier"), name.hasPrefix("BrowserView?") { return name.contains("IsPageLoaded=false") }
            current = AX.element(view, "AXParent")
        }
        return false
    }
}
