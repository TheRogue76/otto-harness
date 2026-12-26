import ApplicationServices
import Foundation
import HarnessProtocol

/// The dialogs a browser shows over one of its windows, such as "Leave site?".
struct BrowserDialogs {
    /// A dialog or sheet.
    struct Dialog {
        var element: ElementKey
        /// What it says, with its buttons.
        var words: String
    }

    /// Those over the window when this was made.
    private let known: Set<ElementKey>
    private let window: WindowService.Window
    private let app: AppRef

    init(over window: WindowService.Window, of app: AppRef) {
        (self.window, self.app) = (window, app)
        known = Set(Self.elements(over: window, of: app).map { ElementKey($0) })
    }

    /// The first dialog that is over the window now, or only one that has come since.
    func first(onlyNew: Bool) -> Dialog? {
        Self.elements(over: window, of: app).first { !onlyNew || !known.contains(ElementKey($0)) }.map {
            Dialog(element: ElementKey($0), words: Notices.words(of: $0) ?? "it says nothing")
        }
    }

    /// The sheets of the window, and the app's dialogs that lie over it. While Chrome shows one it
    /// calls all its windows dialogs, but only its real ones have no button to minimize them.
    private static func elements(over window: WindowService.Window, of app: AppRef) -> [AXUIElement] {
        let sheets = AX.children(window.element).filter { AX.role($0) == "AXSheet" }
        let windows: [WindowService.Window] = (try? WindowService.windows(of: app)) ?? []
        let frame = window.info.frame
        let dialogs = windows.filter { other in
            other.info.id != window.info.id && isDialog(other) && isOver(other.info.frame, frame)
        }
        return sheets + dialogs.map(\.element)
    }

    /// Whether a window is a dialog and no window of the browser's own.
    static func isDialog(_ window: WindowService.Window) -> Bool {
        ["AXDialog", "AXSystemDialog"].contains(window.info.subrole ?? "") && AX.element(window.element, "AXMinimizeButton") == nil
    }

    /// Whether the middle of `dialog` lies in `window`.
    static func isOver(_ dialog: Rect, _ window: Rect) -> Bool {
        window.cgRect.contains(CGPoint(x: dialog.cgRect.midX, y: dialog.cgRect.midY))
    }
}
