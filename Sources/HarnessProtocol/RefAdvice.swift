import Foundation

/// The messages for a ref that can't be used, and their fixed parts: a ref the helper doesn't
/// know, one from before the helper restarted, and one whose element is gone. Each closes by
/// telling the reader to take a new snapshot.
public enum RefAdvice {
    /// The advice each message closes with.
    public static let takeSnapshot = "take a new snapshot"
    /// The end of the messages for an unknown ref and for one whose element is gone.
    public static let ending = "; \(takeSnapshot)."
    /// The start of the message for a ref the helper doesn't know.
    public static let unknownStart = "Unknown ref "
    /// Where an app's refs come from, in the message for an unknown ref.
    public static let appSource = "Refs come from snapshot or find on the same app and end when the app quits"
    /// Where a device's refs come from, in the message for an unknown ref.
    public static let deviceSource = "Refs come from snapshot or find on the same device"
    /// What the message for a ref from before the helper restarted says between the ref and the
    /// name of its app or device.
    public static let staleMiddle = " is from before the helper restarted; \(takeSnapshot) of "
    /// What the message for a ref whose element is gone says between the ref and its app's name.
    public static let goneMiddle = " no longer exists in "
    /// What the message for a ref whose element is gone from an Android screen says between the ref
    /// and its device's name.
    public static let offScreenMiddle = " is no longer on "

    /// Whether `message` is one for a ref whose element is gone, on this computer or a device.
    public static func saysGone(_ message: String) -> Bool {
        message.hasSuffix(ending) && (message.contains(goneMiddle) || message.contains(offScreenMiddle))
    }

    /// The message for `ref`, whose element is no longer on the screen of the device `name`.
    public static func offScreen(_ ref: String, of name: String) -> String {
        "\(ref)\(offScreenMiddle)\(name)'s screen\(ending)"
    }

    /// The message for `ref`, which the helper doesn't know for the app or device `name`;
    /// `device` says it is an Android device.
    public static func unknown(_ ref: String, for name: String, device: Bool = false) -> String {
        "\(unknownStart)\(ref) for \(name). \(device ? deviceSource : appSource)\(ending)"
    }

    /// The message for `ref`, handed out before the helper restarted, used with `name`.
    public static func stale(_ ref: String, of name: String) -> String {
        "\(ref)\(staleMiddle)\(name)."
    }

    /// The message for `ref`, whose element is no longer in the app `name`.
    public static func gone(_ ref: String, in name: String) -> String {
        "\(ref)\(goneMiddle)\(name)\(ending)"
    }
}
