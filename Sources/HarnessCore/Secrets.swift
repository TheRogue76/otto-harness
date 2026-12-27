import Foundation
import HarnessProtocol

/// What is left out of pictures: password fields, and the windows of apps that keep passwords.
public enum Secrets {
    /// The bundle IDs of apps that keep passwords, in lower case.
    private static let keepers: Set = [
        "com.apple.passwords", "com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7", "com.agilebits.onepassword-osx",
        "com.bitwarden.desktop", "com.lastpass.lastpass", "com.lastpass.lastpassmacdesktop", "com.dashlane.dashlanephonefinal", "org.keepassxc.keepassxc",
        "com.strongbox.mac.strongbox", "me.proton.pass.electron", "me.proton.pass.catalyst", "in.sinew.enpass-desktop", "com.nordpass.macos.nordpass",
        "com.callpod.keepermac.lite", "com.siber.roboform",
    ]

    /// Whether the app with `bundleIdentifier` keeps passwords.
    public static func isKept(by bundleIdentifier: String?) -> Bool {
        bundleIdentifier.map { keepers.contains($0.lowercased()) } ?? false
    }

    /// Whether an app on Linux that goes by `linuxNames`, in lower case, keeps passwords.
    public static func isKept(by linuxNames: Set<String>) -> Bool { !linuxNames.isDisjoint(with: KnownLinuxApps.keepers) }

    /// Where the password fields under `node` show, without what is scrolled out of view.
    public static func fields(in node: RawNode, visible: CGRect? = nil) -> [CGRect] {
        func shown(_ frame: CGRect) -> CGRect { visible.map(frame.intersection) ?? frame }
        let own = node.subrole == "AXSecureTextField" ? [node.frame.map(shown)].compactMap(\.self).filter { !$0.isNull && !$0.isEmpty } : []
        let inside = node.role == "AXScrollArea" ? node.frame.map(shown) ?? visible : visible
        return own + node.children.flatMap { fields(in: $0, visible: inside) }
    }

    /// Where `fields` are in a picture of `window`, `pixels` large, with a pixel to spare on each
    /// side; without those outside it.
    public static func areas(of fields: [CGRect], in window: CGRect, pixels: CGSize) -> [CGRect] {
        guard window.width > 0, window.height > 0 else { return [] }
        let (across, down) = (pixels.width / window.width, pixels.height / window.height)
        return fields.compactMap { field in
            let area = CGRect(
                x: (field.minX - window.minX) * across, y: (field.minY - window.minY) * down, width: field.width * across, height: field.height * down
            )
            let kept = area.integral.insetBy(dx: -1, dy: -1).intersection(CGRect(origin: .zero, size: pixels))
            return kept.isNull || kept.isEmpty ? nil : kept
        }
    }
}
