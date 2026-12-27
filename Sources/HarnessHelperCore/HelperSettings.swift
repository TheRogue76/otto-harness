import Foundation
import HarnessCore
import Observation

/// The user's settings as the panel shows and changes them, saved through the settings store.
@MainActor
@Observable
package final class HelperSettings {
    @ObservationIgnored private let store: SettingsStore

    /// Clicks and scrolls may go to a window in the background; off, they always use the real mouse.
    package var backgroundRoute: Bool {
        didSet { store.backgroundRoute = backgroundRoute }
    }

    /// The outline and tab on the window an agent acts in.
    package var windowOutline: Bool {
        didSet { store.windowOutline = windowOutline }
    }

    /// The outline also on windows agents only read or capture.
    package var outlineReads: Bool {
        didSet { store.outlineReads = outlineReads }
    }

    /// The "is driving" panel and the ripple where an agent clicks.
    package var drivingPanel: Bool {
        didSet { store.drivingPanel = drivingPanel }
    }

    /// The bar the user asks Otto things in, with its shortcut.
    package var talkBar: Bool {
        didSet { store.talkBar = talkBar }
    }

    /// Holding the talk bar's shortcut listens to the user.
    package var talkVoice: Bool {
        didSet { store.talkVoice = talkVoice }
    }

    /// Whether a press of the shortcut listens to one request after another until the next press.
    package var talkAlways: Bool {
        didSet { store.talkAlways = talkAlways }
    }

    /// The keys that open the talk bar.
    package var talkShortcut: TalkShortcut {
        didSet { store.talkShortcut = talkShortcut }
    }

    /// What works out the requests Otto doesn't know.
    package var talkThinker: TalkThinkerKind {
        didSet { store.talkThinker = talkThinker }
    }

    /// The address of the model that works them out, and its name there.
    package var talkModel: (address: String, name: String) {
        didSet { store.talkModel = talkModel }
    }

    /// Pictures leave out password fields and the windows of apps that keep passwords.
    package var hidesPasswords: Bool {
        didSet { store.hidesPasswords = hidesPasswords }
    }

    /// Every action says what it would do and does nothing.
    package var dryRun: Bool {
        didSet { store.dryRun = dryRun }
    }

    /// The app's window looks for a newer version.
    package var looksForUpdates: Bool {
        didSet { store.looksForUpdates = looksForUpdates }
    }

    /// The microphone to listen with; empty for the one the system uses.
    package var talkMicrophone: String {
        didSet { store.talkMicrophone = talkMicrophone }
    }

    /// The AI provider the user picked.
    package var talkProvider: String? {
        didSet { store.talkProvider = talkProvider }
    }

    /// The model the user's own tool is asked to use; empty for the one it uses anyway.
    package var talkToolModel: String {
        didSet { store.talkToolModel = talkToolModel }
    }

    /// Which steps the user is asked about first.
    package var askRules: AskRules {
        didSet { store.askRules = askRules }
    }

    package init(store: SettingsStore = .shared) {
        self.store = store
        backgroundRoute = store.backgroundRoute
        windowOutline = store.windowOutline
        outlineReads = store.outlineReads
        drivingPanel = store.drivingPanel
        talkBar = store.talkBar
        talkVoice = store.talkVoice
        talkAlways = store.talkAlways
        talkShortcut = store.talkShortcut
        talkThinker = store.talkThinker
        askRules = store.askRules
        talkProvider = store.talkProvider
        talkMicrophone = store.talkMicrophone
        talkToolModel = store.talkToolModel
        dryRun = store.dryRun
        looksForUpdates = store.looksForUpdates
        hidesPasswords = store.hidesPasswords
        talkModel = store.talkModel
    }
}
