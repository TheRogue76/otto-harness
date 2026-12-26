import Foundation

/// How an action's `performed` says what an element holds after a set, when that isn't written
/// the way it was asked.
public enum HeldValue {
    /// What stands between the action and the value.
    public static let marker = "; it now holds "

    /// The addition to `performed` for an element that holds `held`: `; it now holds “123-45”`.
    public static func addition(_ held: String) -> String {
        "\(marker)“\(held)”"
    }

    /// The addition at the end of `performed`, without its separator; nil when it has none.
    public static func stated(in performed: String) -> String? {
        performed.range(of: marker, options: .backwards).map { String(performed[$0.lowerBound...].dropFirst(2)) }
    }
}
