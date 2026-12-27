import Foundation

/// The pages of the app's window, in the order of its list.
public enum TowerPage: String, Codable, CaseIterable, Sendable {
    case home, agents, talk, rules, journal, settings

    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// What the app's window shows, read by it on Linux. Only a window the helper started may call it.
public enum TowerWindowMethod: RPCMethod {
    public static let name = "tower.window"
    public static let requiresPairing = false

    public typealias Params = TowerStateMethod.Params
    public typealias Result = TowerWindowState
}

/// Everything the app's window shows at one moment: what the panel does, and what only its pages have.
public struct TowerWindowState: Codable, Sendable, Equatable {
    /// A step an agent or the user's request took.
    public struct Step: Codable, Sendable, Equatable {
        public var time: Date
        public var agent: String
        public var summary: String
        public var failed: Bool

        public init(time: Date, agent: String, summary: String, failed: Bool) {
            self.time = time
            self.agent = agent
            self.summary = summary
            self.failed = failed
        }
    }

    /// The apps the policy keeps agents out of.
    public struct Apps: Codable, Sendable, Equatable {
        public var blocked: [String]
        public var readOnly: [String]
        /// Why the policy's file can't be read.
        public var problem: String?

        public init(blocked: [String] = [], readOnly: [String] = [], problem: String? = nil) {
            self.blocked = blocked
            self.readOnly = readOnly
            self.problem = problem
        }
    }

    /// What shows on screen while agents work.
    public struct OnScreen: Codable, Sendable, Equatable {
        public var outline: Bool
        /// Whether windows that are only read are outlined too.
        public var outlinesReads: Bool
        public var drivingPanel: Bool

        public init(outline: Bool, outlinesReads: Bool, drivingPanel: Bool) {
            self.outline = outline
            self.outlinesReads = outlinesReads
            self.drivingPanel = drivingPanel
        }
    }

    public var tower: TowerState
    /// The steps taken since midnight; nil until they have been counted.
    public var stepsToday: Int?
    /// The last steps, the newest first.
    public var steps: [Step]
    public var apps: Apps
    public var onScreen: OnScreen
    /// The page the user asked for since this was last read.
    public var page: TowerPage?

    public init(tower: TowerState, stepsToday: Int?, steps: [Step], apps: Apps, onScreen: OnScreen, page: TowerPage? = nil) {
        self.tower = tower
        self.stepsToday = stepsToday
        self.steps = steps
        self.apps = apps
        self.onScreen = onScreen
        self.page = page
    }
}

/// Changes what shows on screen while agents work. Only a window the helper started may call it.
public enum TowerOnScreenMethod: RPCMethod {
    public static let name = "tower.onscreen"
    public static let requiresPairing = false

    public struct Params: Codable, Sendable {
        public var token: String
        public var onScreen: TowerWindowState.OnScreen

        public init(token: String, onScreen: TowerWindowState.OnScreen) {
            self.token = token
            self.onScreen = onScreen
        }
    }

    public struct Result: Codable, Sendable {
        public init() {}
    }
}

/// Asks for the models at an address, with the key the user typed or the one kept for that address. A
/// typed key is kept once the address has taken it. Only a window the helper started may call it.
public enum TowerModelsMethod: RPCMethod {
    public static let name = "tower.models"
    public static let requiresPairing = false

    public struct Params: Codable, Sendable {
        public var token: String
        public var address: String
        /// The key as the user typed it; nil for the one that is kept.
        public var key: String?
        /// Whether the user pressed for it, so that a locked keyring may ask them.
        public var isAsked: Bool

        public init(token: String, address: String, key: String? = nil, isAsked: Bool) {
            self.token = token
            self.address = address
            self.key = key
            self.isAsked = isAsked
        }
    }

    public struct Result: Codable, Sendable, Equatable {
        public var models: [String]
        /// Why there are none, or why the key wasn't kept.
        public var problem: String?

        public init(models: [String] = [], problem: String? = nil) {
            self.models = models
            self.problem = problem
        }
    }
}

/// Opens the app's window when the user starts Otto a second time. An agent is refused.
public enum TowerOpenMethod: RPCMethod {
    public static let name = "tower.open"
    public static let requiresPairing = false

    public typealias Params = EmptyParams

    public struct Result: Codable, Sendable {
        public init() {}
    }
}
