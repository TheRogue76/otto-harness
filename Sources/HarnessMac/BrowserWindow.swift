import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// The parts of a browser's window around its page, found with few questions to the browser: what
/// can't hold them (a sheet, a menu, a list of files) isn't looked into.
struct BrowserWindow {
    /// The page showing; nil when none is given to accessibility.
    var page: AXUIElement?
    /// The page's title.
    var title: String?
    /// The tab showing; nil when no tab says it is.
    var showing: AXUIElement?
    /// The showing tab's name.
    var tabName: String?
    /// Whether it has tabs or a bar with buttons.
    var hasControls = false
    /// Whether it is a dialog or a file panel, which never shows a page.
    var isDialog = false
    private var isPageEmpty = true

    /// What a window shows of a browser's page.
    enum PageState: Equatable {
        /// It holds the page's elements.
        case shown
        /// It is a browser's window, without a page or with one that holds nothing.
        case empty
        /// It has no page, and neither tabs nor a bar that would say it should: a window a page
        /// opened, or a web app's, before its page is given, or one that never shows a page.
        case bare
        /// It is a dialog.
        case none
    }

    /// Roles that hold neither a page nor tabs.
    private static let passedBy: Set<String> = [
        "AXSheet", "AXMenu", "AXMenuBar", "AXPopover", "AXOutline", "AXTable", "AXBrowser", "AXList", "AXButton", "AXStaticText",
        "AXImage", "AXTextField", "AXComboBox", "AXPopUpButton", "AXMenuButton", "AXCheckBox", "AXScrollBar", "AXSplitter",
    ]
    private static let attributes = ["AXRole", "AXSubrole", "AXChildren", "AXValue", "AXSelected", "AXURL", "AXTitle", "AXDescription"]

    /// The most elements looked at, tabs not counted.
    private static let limit = 400

    /// What one question to the browser gives of an element.
    private struct Part {
        var role: String
        var subrole: String?
        var children: [AXUIElement]
        var value: String?
        var isSelected: Bool
        var address: String?
        var label: String?

        init(_ element: AXUIElement) {
            var values: CFArray?
            AXUIElementCopyMultipleAttributeValues(element, BrowserWindow.attributes as CFArray, AXCopyMultipleAttributeOptions(), &values)
            let list = (values as? [AnyObject]) ?? []
            func at(_ index: Int) -> AnyObject? { index < list.count ? list[index] : nil }
            role = AXReader.text(at(0)) ?? ""
            subrole = AXReader.text(at(1))
            children = (at(2) as? [AXUIElement]) ?? []
            value = AXReader.valueText(at(3), limit: 8)
            isSelected = (at(4) as? Bool) == true
            address = AXReader.urlText(at(5))
            label = AXReader.text(at(6)) ?? AXReader.text(at(7))
        }
    }

    /// Looks for the parts of `window`.
    init(_ window: AXUIElement) {
        isDialog = ["AXDialog", "AXSystemDialog"].contains(AX.string(window, "AXSubrole") ?? "")
            || FilePanels.panelKind(AX.string(window, "AXIdentifier")) != nil
        guard !isDialog else { return }
        var queue = AX.children(window)
        var next = 0
        var looked = 0
        while next < queue.count, looked < Self.limit {
            let element = queue[next]
            next += 1
            let part = Part(element)
            if (part.role == "AXRadioButton" && part.subrole == "AXTabButton") || part.role == "AXTab" {
                hasControls = true
                if showing == nil, part.value == "1" || part.isSelected { (showing, tabName) = (element, part.label) }
            } else {
                looked += 1
                switch part.role {
                case "AXWebArea":
                    guard page == nil, !ElementSearch.isBrowsersOwn(address: part.address) else { continue }
                    (page, title, isPageEmpty) = (element, part.label, part.children.isEmpty)
                case "AXToolbar": hasControls = true
                case let role where Self.passedBy.contains(role): break
                default: queue += part.children
                }
            }
            if page != nil, showing != nil { return }
        }
    }

    /// What the window shows of its page.
    var state: PageState {
        if isDialog { return .none }
        if page != nil { return isPageEmpty ? .empty : .shown }
        return hasControls ? .empty : .bare
    }
}
