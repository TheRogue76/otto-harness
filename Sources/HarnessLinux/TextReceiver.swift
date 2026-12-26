import Foundation

/// What gets the text the keyboard types or pastes, as far as the app's tree tells.
enum TextReceiver: Equatable {
    /// An element that isn't a password field.
    case plain
    case password
    /// The tree doesn't say, and it could be a password field.
    case unknown

    /// The receiver in the app's items on `bus`: the focused element, whichever one was named, when
    /// it's in the `window` the text goes to. When none can be told, a `named` element that isn't
    /// a password field counts if the app shows no password field at all.
    init(items: [ATSPIItem], bus: String, window: String, named: String?) {
        let windows = AppWindows(items: items, bus: bus)
        if let focus = windows.focus, windows.focusWindow == window {
            self = LinuxDesktop.isSecure(focus, in: items) ? .password : .plain
        } else if let named, LinuxDesktop.isSecure(named, in: items) {
            self = .password
        } else {
            let isPasswordShown = items.contains { $0.role == ATSPIRoles.password }
            self = named != nil && !items.isEmpty && !isPasswordShown ? .plain : .unknown
        }
    }

    /// Whether the text may be repeated in a reply.
    var showsText: Bool { self == .plain }

    /// What was done, for a result's `performed`, with `text`, cut to 40 characters, when it may be
    /// shown.
    func performed(_ verb: String, _ text: String) -> String {
        switch self {
        case .plain: "\(verb) “\(text.count > 40 ? String(text.prefix(40)) + "…" : text)” with the keyboard"
        case .password: "\(verb) into a password field with the keyboard"
        case .unknown: "\(verb) with the keyboard; the text is left out, as the app doesn't say whether it went into a password field"
        }
    }
}
