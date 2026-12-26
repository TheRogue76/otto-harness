import Foundation
import HarnessCore
import HarnessProtocol

/// A browser's address bar, where a text put through accessibility only stands until something loads
/// it.
enum AddressBar {
    /// Whether `item` is the address bar of a browser, in the window at `window`: a text to edit in a
    /// toolbar of the browser's own, not in one that a page draws.
    static func holds(_ item: ATSPIItem, in window: String, of items: [ATSPIItem], pid: Int32) -> Bool {
        isInBrowsersBar(item, in: window, of: items) && LinuxBrowser.engine(of: pid) != nil
    }

    /// Whether `item` is a text to edit, with a toolbar around it in the window at `window` and no
    /// page.
    static func isInBrowsersBar(_ item: ATSPIItem, in window: String, of items: [ATSPIItem]) -> Bool {
        guard item.states.contains(.editable), ["AXComboBox", "AXTextField"].contains(ATSPIRoles.ax(item.role, states: item.states)?.role) else { return false }
        let byPath = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        guard let holders = AppWindows.holdersOutsidePages(of: item, byPath: byPath), holders.last?.path == window else { return false }
        return holders.contains { $0.role == toolbar }
    }

    /// The role of a toolbar.
    static let toolbar: UInt32 = 63

    /// The notice that what the bar holds, once `asked` was put in it, only stands there, and what
    /// loads it; nil for an empty bar.
    static func notLoaded(_ held: String, asked: String?) -> Notice? {
        AddressText.notLoaded(
            held, asked: asked, how: "the page isn't loaded until a press on the first row of the list below it, or key return, which brings the window forward."
        )
    }

    /// What the bar holds after `asked` was put in it, waiting a moment for the browser to complete it.
    static func held(by element: LinuxDesktop.Element, asked: String?) async -> String {
        let deadline = ContinuousClock.now + completing
        var held = await element.heldValue() ?? asked ?? ""
        while held == asked, !held.isEmpty, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
            held = await element.heldValue() ?? held
        }
        return held
    }

    /// How long a browser is given to complete an address.
    private static let completing = Duration.milliseconds(300)

    /// The error for a text put in the bar called `name`, which takes none through accessibility.
    static func refusal(of text: String, name: String) -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: "\(name) takes no text through accessibility, so nothing was changed. launch \(AddressText.address(in: text)) opens an address in a tab; key ctrl+l, key ctrl+a, type real \"<text>\" and key return load it in the one showing, with the real keyboard."
        )
    }
}

/// Text editors in web pages whose formatting a set would flatten.
enum FormattedEditor {
    /// Whether `item` is an editor of several lines in a web page that takes a text through
    /// accessibility; one of a toolkit's own holds nothing a set would flatten.
    static func canHold(_ item: ATSPIItem, in items: [ATSPIItem]) -> Bool {
        item.states.contains(.editable) && item.states.contains(.multiLine) && item.interfaces.contains(LinuxDesktop.Element.editableText)
            && OptionLists(items).isInPage(item.path)
    }

    /// Throws when setting the value of `item`, called `name`, would turn formatted text into plain
    /// text.
    static func check(_ item: ATSPIItem, name: String, in place: LinuxDesktop.Place) async throws {
        guard canHold(item, in: place.items),
              let read = try? await LinuxDesktop.tree(of: place, from: item.path, limit: 400, outOfView: true),
              let words = FormattedText.formatting(of: read).inWords else { return }
        throw FormattedText.refusal(name: name, holding: words, selectAll: "ctrl+a", typing: "type real")
    }
}
