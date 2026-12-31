import Foundation

/// What the Control Tower panel shows, read by the Linux panel app. Only the panel the helper
/// started may call it: it holds the token the helper gave it.
public enum TowerStateMethod: RPCMethod {
    public static let name = "tower.state"
    public static let requiresPairing = false

    public struct Params: Codable, Sendable {
        public var token: String

        public init(token: String) {
            self.token = token
        }
    }

    public typealias Result = TowerState
}

/// Something the user did in the panel: stop or resume agents, answer a pairing request,
/// revoke a pairing, clear the recent list or set up permissions. Only the panel the helper
/// started may call it, so agents can't do these things.
public enum TowerActionMethod: RPCMethod {
    public static let name = "tower.act"
    public static let requiresPairing = false

    public enum Action: String, Codable, Sendable {
        case stopAll, resumeAll, stop, resume, allow, allowSession, deny, revoke, clearRecent, setUp
        case startAtLogin, dontStartAtLogin, showJournal, quit
        /// Asks for one permission (the key is its id), showing the desktop's own dialog.
        case grant
        /// Says the setup window the helper asked for is open.
        case setupShown
        /// Opens the app's window, at the page the key names.
        case openWindow
        /// Opens the file with the apps agents are kept out of.
        case editPolicy
    }

    public struct Params: Codable, Sendable {
        public var token: String
        public var action: Action
        /// The session, pairing request or pairing it's for.
        public var key: String?

        public init(token: String, action: Action, key: String? = nil) {
            self.token = token
            self.action = action
            self.key = key
        }
    }

    public struct Result: Codable, Sendable {
        public init() {}
    }
}

/// The next step for the marker app, which shows the "is driving" panel, and draws window markers
/// on desktops whose compositor can't draw them itself (KDE and Sway). The helper answers once it
/// has one, or with none after a while; only the marker app the helper started may call it.
public enum TowerMarkMethod: RPCMethod {
    public static let name = "tower.mark"
    public static let requiresPairing = false

    /// How far the glow reaches outside the window's edge, in points.
    public static let glow = 7.0
    /// The room the tab takes above the window, in points.
    public static let tabHeight = 20.0
    /// The marker window's title, which the helper finds it by.
    public static let markerTitle = "Window marker"
    /// The driving panel's title, which the helper finds it by.
    public static let drivingTitle = "Driving panel"

    public struct Params: Codable, Sendable {
        public var token: String

        public init(token: String) {
            self.token = token
        }
    }

    /// A marker: first to lay out, still clear, while the helper puts its window round the
    /// agent's; then, with the same `id` and `placed`, to show and fade. It has the ring and tab
    /// with a caption, a ripple where the agent clicked or pressed, or both.
    public struct Mark: Codable, Sendable, Equatable {
        public var id: Int
        /// The tab's text, or nil for no ring.
        public var caption: String?
        /// Whether the tab goes inside the window's top edge, when there's no room above it.
        public var tabInside: Bool
        public var placed: Bool
        /// Where the ripple goes, in the marker window's points.
        public var ripple: Point?

        public init(id: Int, caption: String?, tabInside: Bool, placed: Bool, ripple: Point? = nil) {
            self.id = id
            self.caption = caption
            self.tabInside = tabInside
            self.placed = placed
            self.ripple = ripple
        }
    }

    /// The "<agent> is driving" panel, as on the Mac: bottom right, with Pause (stop this agent)
    /// and Stop (stop every agent), hidden 8 s after the agent's last step. First to lay out, still
    /// clear, while the helper puts it in place; then, with the same `id` and `placed`, to show.
    public struct Driving: Codable, Sendable, Equatable {
        public var id: Int
        /// The agent's name, with its session's folder after ` · ` when it has one.
        public var agent: String
        /// The session's key, for Pause.
        public var key: String
        public var detail: String
        /// Seconds since the session started.
        public var runningFor: Double
        /// Sessions waiting for the mouse and keyboard, in order.
        public var queue: [String]
        /// The stop shortcut, as the desktop writes it, when it's bound.
        public var stopShortcut: String?
        public var placed: Bool

        public init(
            id: Int, agent: String, key: String, detail: String, runningFor: Double, queue: [String], stopShortcut: String?, placed: Bool
        ) {
            self.id = id
            self.agent = agent
            self.key = key
            self.detail = detail
            self.runningFor = runningFor
            self.queue = queue
            self.stopShortcut = stopShortcut
            self.placed = placed
        }
    }

    public struct Result: Codable, Sendable {
        public var mark: Mark?
        public var driving: Driving?
        public var ask: Ask?
        public var pointing: Pointing?

        public init(mark: Mark? = nil, driving: Driving? = nil, ask: Ask? = nil, pointing: Pointing? = nil) {
            self.mark = mark
            self.driving = driving
            self.ask = ask
            self.pointing = pointing
        }
    }
}

/// Makes a connection one of the talk bar's: the first with the token the helper started the bar with,
/// the others with a ticket from `TowerBarTicketMethod`. Each is good for one connection, and only from
/// the bar the helper started.
public enum TowerBarJoinMethod: RPCMethod {
    public static let name = "tower.bar.join"
    public static let requiresPairing = false

    /// What a connection is for.
    public enum Part: String, Codable, Sendable {
        /// The bar's first connection, which gives out tickets and tells the helper what the bar needs.
        case control
        /// The one that waits for what the bar has to do.
        case listening
        /// One that carries the person's requests, and is theirs from now on.
        case person
    }

    public struct Params: Codable, Sendable {
        /// The token or ticket, which is used up.
        public var secret: String
        public var part: Part

        public init(secret: String, part: Part) {
            self.secret = secret
            self.part = part
        }
    }

    public struct Result: Codable, Sendable {
        public init() {}
    }
}

/// A ticket for one more connection of the talk bar's, given over its first one.
public enum TowerBarTicketMethod: RPCMethod {
    public static let name = "tower.bar.ticket"
    public static let requiresPairing = false

    public typealias Params = EmptyParams

    public struct Result: Codable, Sendable {
        public var ticket: String

        public init(ticket: String) {
            self.ticket = ticket
        }
    }
}

/// What the talk bar should do next, over its listening connection. The helper answers once there is
/// something, or with nothing after a while.
public enum TowerBarMethod: RPCMethod {
    public static let name = "tower.bar.next"
    public static let requiresPairing = false

    /// The bar window's title.
    public static let title = "Ask \(HarnessProduct.displayName)"

    public typealias Params = EmptyParams

    /// The window the bar opens over.
    public struct Opening: Codable, Sendable, Equatable {
        public var id: Int
        /// The process of the app in front; nil when there is none or it is one of Otto's.
        public var app: String?
        public var name: String?
        /// Whether requests are only told, and nothing is done.
        public var isDryRun: Bool?
        /// A request to do at once, which the user picked in the app's window.
        public var request: String?
        /// The shortcut's keys as people write them; nil when they aren't known.
        public var keys: String?
        /// How far the files are that turn speech into text, for a user who wants to speak and can't without them.
        public var lacks: TowerState.Talk.Speech.Standing?

        public init(
            id: Int, app: String? = nil, name: String? = nil, isDryRun: Bool? = nil, request: String? = nil, keys: String? = nil,
            lacks: TowerState.Talk.Speech.Standing? = nil
        ) {
            self.lacks = lacks
            self.keys = keys
            self.request = request
            self.id = id
            self.app = app
            self.name = name
            self.isDryRun = isDryRun
        }
    }

    /// An app on this computer.
    public struct App: Codable, Sendable, Equatable {
        public var name: String
        /// Its desktop entry's ID, or the name it runs under where it has none.
        public var id: String
        public var isRunning: Bool

        public init(name: String, id: String, isRunning: Bool) {
            self.name = name
            self.id = id
            self.isRunning = isRunning
        }
    }

    /// What works out the requests Otto doesn't know.
    public struct Thinker: Codable, Sendable, Equatable {
        /// Its name in the settings, and for a model at an address, where that is, with the user's key.
        public var kind: String
        public var address: String
        /// The model at the address, or the one the user's tool is asked to use.
        public var model: String
        public var key: String
        /// Why it can't answer now, such as a keyring that stayed locked.
        public var problem: String?

        public init(kind: String, address: String = "", model: String = "", key: String = "", problem: String? = nil) {
            self.kind = kind
            self.address = address
            self.model = model
            self.key = key
            self.problem = problem
        }
    }

    /// The shortcut has gone down for a user who speaks to the bar.
    public struct Press: Codable, Sendable, Equatable {
        /// Counts the presses.
        public var number: Int
        /// How many milliseconds ago that was.
        public var ago: Double
        /// Whether the bar was up and had the keyboard, so that a short press closes it.
        public var wasOpen: Bool
        /// Whether a request was being done, which goes on: the bar listens where it is, without the keyboard.
        public var isAside: Bool
        /// The microphone the user picked; empty for the desktop's own.
        public var microphone: String
        /// Where the files are that turn speech into text.
        public var folder: String

        public init(number: Int, ago: Double, wasOpen: Bool, isAside: Bool = false, microphone: String, folder: String) {
            self.isAside = isAside
            self.number = number
            self.ago = ago
            self.wasOpen = wasOpen
            self.microphone = microphone
            self.folder = folder
        }
    }

    /// Listen to one request after another, until told to stop.
    public struct Listening: Codable, Sendable, Equatable {
        /// The microphone the user picked; empty for the desktop's own.
        public var microphone: String
        /// Where the files are that turn speech into text.
        public var folder: String
        /// The keys that stop it, as people write them; nil when they aren't known.
        public var keys: String?

        public init(microphone: String, folder: String, keys: String? = nil) {
            self.microphone = microphone
            self.folder = folder
            self.keys = keys
        }
    }

    public struct Result: Codable, Sendable, Equatable {
        /// Get ready and come up, still clear while the helper puts the window in place.
        public var opening: Opening?
        /// The opening whose window is in place, so it can be seen.
        public var placed: Int?
        public var closes: Bool
        /// Stop the request that is running, as the stop shortcut does.
        public var stops: Bool
        public var thinker: Thinker?
        public var apps: [App]?
        /// Listen, once the bar shows.
        public var press: Press?
        /// The press whose keys have come up again.
        public var released: Int?
        /// The short names of what the window in front shows, to hear them right when one is said. They come
        /// once they are read, and are kept nowhere.
        public var labels: [String]?
        /// Whether what was asked waits for the user to let go of the keys, which would get into it.
        public var awaitsKeys: Bool?
        /// Start listening to one request after another, once the bar shows.
        public var listens: Listening?
        /// Stop that again.
        public var stopsListening: Bool
        /// Do what Escape does while it listens to one request after another.
        public var escapes: Bool?

        public init(
            opening: Opening? = nil, placed: Int? = nil, closes: Bool = false, stops: Bool = false, thinker: Thinker? = nil, apps: [App]? = nil,
            press: Press? = nil, released: Int? = nil, labels: [String]? = nil, listens: Listening? = nil, stopsListening: Bool = false, awaitsKeys: Bool? = nil, escapes: Bool? = nil
        ) {
            self.escapes = escapes
            self.awaitsKeys = awaitsKeys
            self.labels = labels
            self.listens = listens
            self.stopsListening = stopsListening
            self.opening = opening
            self.placed = placed
            self.closes = closes
            self.stops = stops
            self.thinker = thinker
            self.apps = apps
            self.press = press
            self.released = released
        }
    }
}

/// What the talk bar tells the helper, over its first connection.
public enum TowerBarSayMethod: RPCMethod {
    public static let name = "tower.bar.say"
    public static let requiresPairing = false

    public enum Event: String, Codable, Sendable {
        /// A request is about to run: the window that was in front gets the focus back first.
        case working
        /// Nothing is being done any more.
        case rests
        /// There is something to put right, so the bar needs the focus again.
        case needsFocus
        case gotFocus, lostFocus
        /// The user stopped the request.
        case stopped
        /// Its window is gone.
        case closed
        /// The user begins to say something while the bar is only beside their window: tell which one they are in,
        /// and then what it shows to be pressed.
        case speaks
        /// Tell which window the user is in now, for what is to be done next.
        case looks
        /// It doesn't always listen any more.
        case stoppedListening
        /// The user has clicked in the bar and is done with it, so their window gets the focus back.
        case handsBack
    }

    public struct Params: Codable, Sendable {
        public var event: Event
        /// The opening it is about.
        public var opening: Int

        public init(event: Event, opening: Int) {
            self.event = event
            self.opening = opening
        }
    }

    public struct Result: Codable, Sendable {
        /// Whether agents' keys are kept out for the bar, so that it can take what is typed.
        public var isGuarded: Bool
        /// The app in front and what the user calls it, when the bar asked.
        public var app: String?
        public var name: String?

        public init(isGuarded: Bool, app: String? = nil, name: String? = nil) {
            self.isGuarded = isGuarded
            self.app = app
            self.name = name
        }
    }
}

/// Changes the talk bar's settings or opens it, from the panel or the app's window. Only those the helper
/// started may call it.
public enum TowerTalkMethod: RPCMethod {
    public static let name = "tower.talk"
    public static let requiresPairing = false

    public struct Params: Codable, Sendable {
        public var token: String
        /// Turns the bar on or off.
        public var isOn: Bool?
        /// What works out other requests.
        public var pick: Pick?
        /// The address whose key is to be forgotten.
        public var forgets: String?
        /// Opens the bar.
        public var opens: Bool
        /// Turns speaking to the bar on or off.
        public var speaks: Bool?
        /// Turns listening to one request after another on or off.
        public var always: Bool?
        /// The microphone to use; empty for the desktop's own.
        public var microphone: String?
        /// What to do about the files that turn speech into text.
        public var speech: SpeechStep?
        /// Whether the desktop is asked for the shortcut: nil for when the bar is turned on without one.
        public var asksForKeys: Bool?
        /// A request to do in the bar, as if the user had typed it there.
        public var asks: String?

        public enum SpeechStep: String, Codable, Sendable {
            /// Fetch them, as the user has said they want.
            case get
            /// Stop fetching them and throw away what came.
            case cancel
            /// Remove them, which turns speaking off.
            case remove
        }

        /// What the user picked to work out the requests Otto doesn't know.
        public struct Pick: Codable, Sendable, Equatable {
            /// How it is reached: `none`, `claudeCode`, `openCode`, `codex` or `model`.
            public var thinker: String
            /// The provider, by its name in the settings; nil for none.
            public var provider: String?
            /// Where the model is, for `model`.
            public var address: String
            /// The model there, or the one the tool is asked to use; empty for the tool's own choice.
            public var model: String

            public init(thinker: String, provider: String? = nil, address: String = "", model: String = "") {
                self.thinker = thinker
                self.provider = provider
                self.address = address
                self.model = model
            }
        }

        public init(
            token: String, isOn: Bool? = nil, pick: Pick? = nil, forgets: String? = nil, opens: Bool = false, speaks: Bool? = nil, microphone: String? = nil,
            speech: SpeechStep? = nil, asksForKeys: Bool? = nil, asks: String? = nil, always: Bool? = nil
        ) {
            self.always = always
            self.speaks = speaks
            self.microphone = microphone
            self.speech = speech
            self.asksForKeys = asksForKeys
            self.asks = asks
            self.token = token
            self.isOn = isOn
            self.pick = pick
            self.forgets = forgets
            self.opens = opens
        }
    }

    public struct Result: Codable, Sendable {
        /// Why the change wasn't made whole, for the panel to show.
        public var problem: String?

        public init(problem: String? = nil) {
            self.problem = problem
        }
    }
}

/// Opens the talk bar, as its shortcut does, for a compositor that starts a command for a key. Only the
/// user may: an agent is refused.
public enum TalkOpenMethod: RPCMethod {
    public static let name = "talk.open"
    public static let requiresPairing = false

    /// What has happened to the key, for a compositor that tells both.
    public enum Key: String, Codable, Sendable { case pressed, released }

    public struct Params: Codable, Sendable {
        /// Nil for a key that is only pressed.
        public var key: Key?
        /// When that was, in milliseconds of the computer's clock that only goes on.
        public var at: Double?

        public init(key: Key? = nil, at: Double? = nil) {
            self.key = key
            self.at = at
        }
    }

    public struct Result: Codable, Sendable {
        public init() {}
    }
}

/// The shortcut's keys while the user practises on the page of the setup: the window's app asks for the next
/// thing that happens to them, and gets it in place of the bar. The helper answers with nothing after a while.
public enum TowerPracticeMethod: RPCMethod {
    public static let name = "tower.practice"
    public static let requiresPairing = false

    public struct Params: Codable, Sendable {
        public var token: String
        /// Whether the practice is over, so that the keys open the bar again.
        public var isOver: Bool

        public init(token: String, isOver: Bool = false) {
            self.token = token
            self.isOver = isOver
        }
    }

    public struct Result: Codable, Sendable, Equatable {
        /// Nil when nothing has happened.
        public var key: TalkOpenMethod.Key?

        public init(key: TalkOpenMethod.Key? = nil) {
            self.key = key
        }
    }
}

/// Everything the Control Tower panel shows at one moment.
public struct TowerState: Codable, Sendable, Equatable {
    public struct Session: Codable, Sendable, Equatable {
        public var key: String
        public var name: String
        public var app: String?
        public var steps: Int
        public var lastStep: String
        /// Seconds since its last step.
        public var quietFor: Double
        /// Seconds since it started.
        public var runningFor: Double
        public var stopped: Bool

        public init(
            key: String, name: String, app: String?, steps: Int, lastStep: String, quietFor: Double, runningFor: Double, stopped: Bool
        ) {
            self.key = key
            self.name = name
            self.app = app
            self.steps = steps
            self.lastStep = lastStep
            self.quietFor = quietFor
            self.runningFor = runningFor
            self.stopped = stopped
        }
    }

    /// A stopped agent with nothing running.
    public struct Stopped: Codable, Sendable, Equatable {
        public var key: String
        public var name: String

        public init(key: String, name: String) {
            self.key = key
            self.name = name
        }
    }

    public struct Activity: Codable, Sendable, Equatable {
        public var agent: String
        public var summary: String
        public var secondsAgo: Double

        public init(agent: String, summary: String, secondsAgo: Double) {
            self.agent = agent
            self.summary = summary
            self.secondsAgo = secondsAgo
        }
    }

    /// An agent waiting for the user to allow it.
    public struct Request: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        public var folder: String?
        /// The processes it was started from, the agent's own first.
        public var chain: [String]
        public var command: String

        public init(id: String, name: String, folder: String?, chain: [String], command: String) {
            self.id = id
            self.name = name
            self.folder = folder
            self.chain = chain
            self.command = command
        }
    }

    public struct Paired: Codable, Sendable, Equatable {
        public var key: String
        public var name: String
        public var allowedAt: Date

        public init(key: String, name: String, allowedAt: Date) {
            self.key = key
            self.name = name
            self.allowedAt = allowedAt
        }
    }

    /// The talk bar as the window shows it.
    public struct Talk: Codable, Sendable, Equatable {
        /// Speaking to the bar, on a computer that can turn speech into text.
        public struct Speech: Codable, Sendable, Equatable {
            /// How far the files are that it takes.
            public enum Standing: String, Codable, Sendable { case absent, getting, checking, unpacking, ready }

            public var isOn: Bool
            /// Whether the shortcut starts and stops listening to one request after another; nil from a helper that
            /// can't do that.
            public var isAlways: Bool?
            /// Whether Escape stops that only once the user has logged out and in.
            public var escapeWaitsForLogin: Bool?
            /// The microphone that was picked; empty for the desktop's own.
            public var microphone: String
            public var standing: Standing
            /// From 0 to 1, while they are fetched or unpacked.
            public var progress: Double
            /// How many bytes are fetched, and how many the files take up.
            public var download: Int
            public var room: Int
            /// Where they are once they are there.
            public var folder: String
            /// Why the last try to fetch or remove them came to nothing.
            public var problem: String?
            /// How many bytes files take up that an earlier version used and this one doesn't; nil without any.
            public var older: Int?

            /// A size as it is said to the user, to the nearest ten megabytes, or with `up` the next ones.
            public static func about(_ bytes: Int, up: Bool = false) -> String {
                let rule: FloatingPointRoundingRule = up ? .up : .toNearestOrAwayFromZero
                let megabytes = (Double(bytes) / 10_485_760).rounded(rule) * 10
                return megabytes < 1_000 ? "about \(Int(megabytes)) MB" : "about \((megabytes / 102.4).rounded(rule) / 10) GB"
            }

            public init(
                isOn: Bool = false, microphone: String = "", standing: Standing = .absent, progress: Double = 0, download: Int = 0, room: Int = 0,
                folder: String = "", problem: String? = nil, isAlways: Bool? = nil, older: Int? = nil
            ) {
                self.older = older
                self.isAlways = isAlways
                self.isOn = isOn
                self.microphone = microphone
                self.standing = standing
                self.progress = progress
                self.download = download
                self.room = room
                self.folder = folder
                self.problem = problem
            }
        }

        public var isOn: Bool
        /// The shortcut's keys as people write them, when it is bound and has any.
        public var keys: String?
        /// The keys the shortcut is asked for with.
        public var suggestedKeys: String
        /// Why this desktop can't open the bar at all.
        public var unavailable: String?
        /// What works out the requests Otto doesn't know, by its name in the settings.
        public var thinker: String
        /// The AI provider that was picked, by its name in the settings.
        public var provider: String?
        /// Where the model is, for one that was picked by its address.
        public var address: String
        /// The model there, or the one the user's tool is asked to use.
        public var model: String
        /// The addresses a key is kept for, never the keys.
        public var keptKeys: [String]
        /// Why a key can't be kept here.
        public var keyProblem: String?
        /// What is wrong with the shortcut of a bar that is on, and what to do about it.
        public var shortcutProblem: String?
        /// Speaking to the bar; nil where that isn't offered.
        public var speech: Speech?
        /// Whether the desktop gives apps shortcuts, once it has asked the user.
        public var canAskForKeys: Bool?

        public init(
            isOn: Bool, keys: String? = nil, suggestedKeys: String, unavailable: String? = nil, thinker: String = "none", provider: String? = nil,
            address: String = "", model: String = "", keptKeys: [String] = [], keyProblem: String? = nil, shortcutProblem: String? = nil,
            speech: Speech? = nil, canAskForKeys: Bool? = nil
        ) {
            self.canAskForKeys = canAskForKeys
            self.speech = speech
            self.isOn = isOn
            self.keys = keys
            self.suggestedKeys = suggestedKeys
            self.unavailable = unavailable
            self.thinker = thinker
            self.provider = provider
            self.address = address
            self.model = model
            self.keptKeys = keptKeys
            self.keyProblem = keyProblem
            self.shortcutProblem = shortcutProblem
        }
    }

    public var appName: String
    public var allStopped: Bool
    public var sessions: [Session]
    public var stopped: [Stopped]
    public var recent: [Activity]
    public var requests: [Request]
    public var paired: [Paired]
    /// Permissions still to set up.
    public var missing: [PermissionsMethod.Item]
    /// The stop shortcut, as the desktop writes it, when it's bound.
    public var stopShortcut: String?
    /// Whether the helper has put the panel under the tray icon, so it can show itself.
    public var placed: Bool
    /// Whether the helper starts when the user logs in.
    public var startsAtLogin: Bool
    /// Every permission, for the setup window.
    public var permissions: [PermissionsMethod.Item]
    /// Whether the helper asks the panel app to open the setup window.
    public var showSetup: Bool
    /// The talk bar.
    public var talk: Talk?
    /// The user's rules; nil from a helper that has none.
    public var rules: Rules?

    public init(
        appName: String, allStopped: Bool, sessions: [Session], stopped: [Stopped], recent: [Activity], requests: [Request],
        paired: [Paired], missing: [PermissionsMethod.Item], stopShortcut: String?, placed: Bool = true, startsAtLogin: Bool = false,
        permissions: [PermissionsMethod.Item] = [], showSetup: Bool = false, talk: Talk? = nil, rules: Rules? = nil
    ) {
        self.appName = appName
        self.allStopped = allStopped
        self.sessions = sessions
        self.stopped = stopped
        self.recent = recent
        self.requests = requests
        self.paired = paired
        self.missing = missing
        self.stopShortcut = stopShortcut
        self.placed = placed
        self.startsAtLogin = startsAtLogin
        self.permissions = permissions
        self.talk = talk
        self.rules = rules
        self.showSetup = showSetup
    }
}
