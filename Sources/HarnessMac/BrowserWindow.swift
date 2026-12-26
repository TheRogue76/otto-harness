import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// The parts of a browser's window around its page, found with few questions to the browser: what
/// can't hold them (a sheet, a menu, a list of files) isn't looked into.
struct BrowserWindow {
    /// The page showing; nil when none is given to accessibility.
    var page: AXUIElement?
    /// The tab showing; nil when no tab says it is.
    var showing: AXUIElement?
    /// Whether it has tabs or a bar with buttons, as a dialog hasn't.
    var hasControls = false

    /// What a window shows of a browser's page.
    enum PageState: Equatable {
        /// It holds the page's elements.
        case shown
        /// It is a browser's window, without a page or with one that holds nothing.
        case empty
        /// It isn't a window that shows a page, as a dialog.
        case none
    }

    /// Roles that hold neither a page nor tabs.
    private static let passedBy: Set<String> = [
        "AXSheet", "AXMenu", "AXMenuBar", "AXPopover", "AXOutline", "AXTable", "AXBrowser", "AXList", "AXButton", "AXStaticText",
        "AXImage", "AXTextField", "AXComboBox", "AXPopUpButton", "AXMenuButton", "AXCheckBox", "AXScrollBar", "AXSplitter",
    ]

    /// The most elements looked at.
    private static let limit = 400

    /// Looks for the parts of `window`.
    init(_ window: AXUIElement) {
        var queue = AX.children(window)
        var next = 0
        while next < min(queue.count, Self.limit) {
            let element = queue[next]
            next += 1
            let role = AX.role(element)
            switch role {
            case "AXWebArea":
                let address = AXReader.urlText(AX.attribute(element, "AXURL") as AnyObject?)
                if page == nil, !ElementSearch.isBrowsersOwn(address: address) { page = element }
            case "AXToolbar":
                hasControls = true
            case "AXRadioButton", "AXTab":
                guard role == "AXTab" || AX.string(element, "AXSubrole") == "AXTabButton" else { continue }
                hasControls = true
                let isShowing = AX.value(element) == "1" || (AX.attribute(element, "AXSelected") as? Bool) == true
                if showing == nil, isShowing { showing = element }
            case let role where Self.passedBy.contains(role): break
            default: queue += AX.children(element)
            }
            if page != nil, showing != nil { return }
        }
    }

    /// What the window shows of its page.
    var state: PageState {
        if let page { return AX.children(page).isEmpty ? .empty : .shown }
        return hasControls ? .empty : .none
    }
}
