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
        let inFront = Self.inFront(of: window, app: app)
        known = Set((inFront.isEmpty ? [Self.message(in: window.element)].compactMap(\.self) : inFront).map { ElementKey($0) })
    }

    /// The first dialog that is over the window now, or only one that has come since. What stands in
    /// place of the page is looked for last, since a page that waits for an answer to a dialog in
    /// front of it answers nothing for seconds.
    func first(onlyNew: Bool) -> Dialog? {
        func isWanted(_ element: AXUIElement) -> Bool { !onlyNew || !known.contains(ElementKey(element)) }
        let found = Self.inFront(of: window, app: app).first(where: isWanted) ?? Self.message(in: window.element).flatMap { isWanted($0) ? $0 : nil }
        return found.map { Dialog(element: ElementKey($0), words: Self.words(of: $0)) }
    }

    /// What a dialog says, with its buttons. Safari gives what a page's script said as a text area.
    private static func words(of dialog: AXUIElement) -> String {
        let said = AX.string(dialog, "AXIdentifier") == safaris ? descendant(of: dialog, with: "AXTextArea").flatMap(AX.value) : nil
        return (said.map { "“\($0)” " } ?? "") + (Notices.words(of: dialog) ?? "it says nothing")
    }

    private static func descendant(of element: AXUIElement, with role: String, depth: Int = 0) -> AXUIElement? {
        if AX.role(element) == role { return element }
        guard depth < 8 else { return nil }
        return AX.children(element).lazy.compactMap { descendant(of: $0, with: role, depth: depth + 1) }.first
    }

    /// Safari's identifier for what it shows in place of a page whose script has a message.
    private static let safaris = "AXSafariModalDialog"

    /// The message Safari shows in place of the page in `window`; nil without one.
    private static func message(in window: AXUIElement) -> AXUIElement? {
        var queue = AX.children(window)
        var next = 0
        while next < min(queue.count, 60) {
            let element = queue[next]
            next += 1
            if AX.string(element, "AXIdentifier") == safaris { return element }
            if !["AXToolbar", "AXWebArea"].contains(AX.role(element)) { queue += AX.children(element) }
        }
        return nil
    }

    /// The sheets of the window and the app's dialogs that lie over it. While Chrome shows one it calls
    /// all its windows dialogs, but only its real ones have no button to minimize them.
    private static func inFront(of window: WindowService.Window, app: AppRef) -> [AXUIElement] {
        let sheets = AX.children(window.element).filter { AX.role($0) == "AXSheet" }
        let windows: [WindowService.Window] = (try? WindowService.windows(of: app)) ?? []
        let frame = window.info.frame
        let dialogs = windows.filter { other in
            other.info.id != window.info.id && isDialog(other) && isOver(other.info.frame, frame)
        }
        return sheets + dialogs.map(\.element)
    }

    /// Whether a window is a dialog and no window of the browser's own: one that says so, or as Chrome
    /// draws a page's message, one of no kind that has the keys.
    static func isDialog(_ window: WindowService.Window) -> Bool {
        isDialog(subrole: window.info.subrole, isFocused: window.info.focused) && AX.element(window.element, "AXMinimizeButton") == nil
    }

    static func isDialog(subrole: String?, isFocused: Bool) -> Bool {
        ["AXDialog", "AXSystemDialog"].contains(subrole ?? "") || (subrole == "AXUnknown" && isFocused)
    }

    /// Whether the middle of `dialog` lies in `window`.
    static func isOver(_ dialog: Rect, _ window: Rect) -> Bool {
        window.cgRect.contains(CGPoint(x: dialog.cgRect.midX, y: dialog.cgRect.midY))
    }
}
