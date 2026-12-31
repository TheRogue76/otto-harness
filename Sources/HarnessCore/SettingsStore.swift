import Foundation
import HarnessProtocol

/// The user's settings from the menu bar panel, kept in the helper's defaults (the dev and
/// release helpers have their own). Every setting but the talk bar's and what is asked about first is on until the user turns it off.
public final class SettingsStore: @unchecked Sendable {
    /// The defaults keys, kept stable across releases.
    public enum Key {
        public static let backgroundRoute = "backgroundRoute"
        public static let windowOutline = "showWindowOutline"
        public static let outlineReads = "showActivityOnScreen"
        public static let drivingPanel = "showDrivingPanel"
        public static let talkBar = "talkBar"
        public static let talkVoice = "talkVoice"
        public static let talkAlways = "talkAlways"
        public static let talkShortcut = "talkShortcut"
        public static let hidesPasswords = "hidePasswords"
        public static let dryRun = "dryRun"
        public static let looksForUpdates = "lookForUpdates"
        public static let askMode = "askBefore"
        public static let askKinds = "askBeforeKinds"
        public static let talkThinker = "talkThinker"
        public static let talkModelAddress = "talkModelAddress"
        public static let talkModelName = "talkModelName"
        public static let talkMicrophone = "talkMicrophone"
        public static let talkProvider = "talkProvider"
        public static let talkToolModel = "talkToolModel"
    }

    /// The helper's own settings.
    public static let shared = SettingsStore()

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Clicks and scrolls may go to a window in the background; off, they always use the real mouse.
    public var backgroundRoute: Bool {
        get { value(Key.backgroundRoute) }
        set {
            defaults.set(newValue, forKey: Key.backgroundRoute)
            defaults.persist()
        }
    }

    /// The outline and tab on the window an agent acts in.
    public var windowOutline: Bool {
        get { value(Key.windowOutline) }
        set {
            defaults.set(newValue, forKey: Key.windowOutline)
            defaults.persist()
        }
    }

    /// The outline also on windows agents only read or capture, while `windowOutline` is on.
    public var outlineReads: Bool {
        get { value(Key.outlineReads) }
        set {
            defaults.set(newValue, forKey: Key.outlineReads)
            defaults.persist()
        }
    }

    /// The "is driving" panel with Pause and Stop, and the ripple where an agent clicks.
    public var drivingPanel: Bool {
        get { value(Key.drivingPanel) }
        set {
            defaults.set(newValue, forKey: Key.drivingPanel)
            defaults.persist()
        }
    }

    /// The bar the user asks Otto things in, with its shortcut; off until the user turns it on.
    public var talkBar: Bool {
        get { defaults.bool(forKey: Key.talkBar) }
        set {
            defaults.set(newValue, forKey: Key.talkBar)
            defaults.persist()
        }
    }

    /// Holding the talk bar's shortcut listens to the user; off until the user turns it on.
    public var talkVoice: Bool {
        get { defaults.bool(forKey: Key.talkVoice) }
        set {
            defaults.set(newValue, forKey: Key.talkVoice)
            defaults.persist()
        }
    }

    /// Whether a press of the shortcut listens to one request after another until the next press.
    public var talkAlways: Bool {
        get { defaults.bool(forKey: Key.talkAlways) }
        set {
            defaults.set(newValue, forKey: Key.talkAlways)
            defaults.persist()
        }
    }

    /// The keys that open the talk bar.
    public var talkShortcut: TalkShortcut {
        get { defaults.string(forKey: Key.talkShortcut).flatMap(TalkShortcut.init) ?? .controlSpace }
        set {
            defaults.set(newValue.rawValue, forKey: Key.talkShortcut)
            defaults.persist()
        }
    }

    /// Pictures leave out password fields and the windows of apps that keep passwords.
    public var hidesPasswords: Bool {
        get { value(Key.hidesPasswords) }
        set {
            defaults.set(newValue, forKey: Key.hidesPasswords)
            defaults.persist()
        }
    }

    /// Every action says what it would do and does nothing; off until the user turns it on.
    public var dryRun: Bool {
        get { defaults.bool(forKey: Key.dryRun) }
        set {
            defaults.set(newValue, forKey: Key.dryRun)
            defaults.persist()
        }
    }

    /// The app's window looks for a newer version, once a day at most.
    public var looksForUpdates: Bool {
        get { value(Key.looksForUpdates) }
        set {
            defaults.set(newValue, forKey: Key.looksForUpdates)
            defaults.persist()
        }
    }

    /// Which steps the user is asked about first: none until they say so.
    public var askRules: AskRules {
        get {
            let mode = defaults.string(forKey: Key.askMode).flatMap(AskRules.Mode.init) ?? .nothing
            let kinds = defaults.stringArray(forKey: Key.askKinds)?.compactMap(AskKind.init) ?? AskKind.allCases
            return AskRules(mode: mode, kinds: Set(kinds))
        }
        set {
            defaults.set(newValue.mode.rawValue, forKey: Key.askMode)
            defaults.set(newValue.kinds.map(\.rawValue).sorted(), forKey: Key.askKinds)
            defaults.persist()
        }
    }

    /// What works out the requests Otto doesn't know: `none` until the user picks another.
    public var talkThinker: TalkThinkerKind {
        get { defaults.string(forKey: Key.talkThinker).flatMap(TalkThinkerKind.init) ?? .none }
        set {
            defaults.set(newValue.rawValue, forKey: Key.talkThinker)
            defaults.persist()
        }
    }

    /// The address of the model that works them out, and its name there.
    public var talkModel: (address: String, name: String) {
        get { (defaults.string(forKey: Key.talkModelAddress) ?? "", defaults.string(forKey: Key.talkModelName) ?? "") }
        set {
            defaults.set(newValue.address, forKey: Key.talkModelAddress)
            defaults.set(newValue.name, forKey: Key.talkModelName)
            defaults.persist()
        }
    }

    /// The microphone to listen with, by its lasting name; empty for the one the system uses.
    public var talkMicrophone: String {
        get { defaults.string(forKey: Key.talkMicrophone) ?? "" }
        set {
            defaults.set(newValue, forKey: Key.talkMicrophone)
            defaults.persist()
        }
    }

    /// The AI provider the user picked, by its name in the settings; nil before they picked one.
    public var talkProvider: String? {
        get { defaults.string(forKey: Key.talkProvider) }
        set {
            defaults.set(newValue, forKey: Key.talkProvider)
            defaults.persist()
        }
    }

    /// The model the user's own tool is asked to use; empty for the one it uses anyway.
    public var talkToolModel: String {
        get { defaults.string(forKey: Key.talkToolModel) ?? "" }
        set {
            defaults.set(newValue, forKey: Key.talkToolModel)
            defaults.persist()
        }
    }

    /// The settings as `doctor` reports them.
    public var summary: DoctorMethod.Settings {
        DoctorMethod.Settings(
            backgroundRoute: backgroundRoute, windowOutline: windowOutline, outlineReads: outlineReads, drivingPanel: drivingPanel
        )
    }

    private func value(_ key: String) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }
}

extension UserDefaults {
    /// Writes what was just set to disk now, so it outlives the helper being killed. Linux's
    /// Foundation saves only when asked; macOS saves by itself.
    package func persist() {
        #if os(Linux)
        synchronize()
        #endif
    }
}

/// What works out the requests of the talk bar that Otto doesn't know.
public enum TalkThinkerKind: String, Sendable, CaseIterable {
    /// Nothing: only the requests Otto knows are done.
    case none
    /// The user's own Claude Code.
    case claudeCode
    /// The user's own OpenCode.
    case openCode
    /// The user's own Codex.
    case codex
    /// A model at an address, with the user's key or on their own computer.
    case model
}

/// The keys that can open the talk bar.
public enum TalkShortcut: String, CaseIterable, Sendable {
    case controlSpace, optionSpace, controlOptionSpace, shiftCommandSpace

    /// The keys as macOS writes them.
    public var display: String {
        switch self {
        case .controlSpace: "⌃Space"
        case .optionSpace: "⌥Space"
        case .controlOptionSpace: "⌃⌥Space"
        case .shiftCommandSpace: "⇧⌘Space"
        }
    }
}
