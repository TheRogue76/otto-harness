#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore

/// The menus and popovers an app has open in a window's tree, which lie above the rest of it.
struct PopUps: Equatable {
    /// Where they are in the window.
    var frames: [CGRect] = []
    /// Whether the element asked about is in one.
    var holdElement = false

    /// Those in `tree`; `key` is the element asked about, and `isShowing` tells whether the app says that
    /// the element with a key shows.
    init(in tree: RawNode, around key: AnyHashable, isShowing: (AnyHashable) -> Bool) {
        collect(tree, below: nil, isInside: false, key, isShowing)
    }

    private mutating func collect(_ node: RawNode, below parent: RawNode?, isInside: Bool, _ key: AnyHashable, _ isShowing: (AnyHashable) -> Bool) {
        let opens = parent.map { Self.isOpen(node, from: $0) } == true && node.key.map(isShowing) != false
        if opens, let frame = node.frame { frames.append(frame) }
        let isInside = isInside || opens
        if node.key == key, isInside { holdElement = true }
        for child in node.children { collect(child, below: node, isInside: isInside, key, isShowing) }
    }

    /// Whether `node` is a menu that is open, or hangs out of the control that opens it.
    private static func isOpen(_ node: RawNode, from parent: RawNode) -> Bool {
        guard let frame = node.frame, frame.width > 1, frame.height > 1 else { return false }
        if node.role == "AXMenu" { return parent.role != "AXMenuBar" }
        guard openers.contains(parent.role), let button = parent.frame else { return false }
        return !button.insetBy(dx: -slack, dy: -slack).contains(frame)
    }

    private static let openers: Set<String> = ["AXButton", "AXMenuButton", "AXPopUpButton", "AXComboBox", "AXCheckBox"]
    /// How far what a button holds may reach over its edges.
    private static let slack = 6.0
}
