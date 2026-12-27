/// What the marker app did with a step of pointing something out. Only the marker app the helper started
/// may call it.
public enum TowerPointedMethod: RPCMethod {
    public static let name = "tower.pointed"
    public static let requiresPairing = false

    public struct Params: Codable, Sendable, Equatable {
        public var token: String
        /// What was pointed out.
        public var id: Int
        /// The step that is done, and on the screen.
        public var stage: TowerMarkMethod.Pointing.Stage
        /// How large the note is, in points; nil without one.
        public var note: Size?

        public init(token: String, id: Int, stage: TowerMarkMethod.Pointing.Stage, note: Size? = nil) {
            self.token = token
            self.id = id
            self.stage = stage
            self.note = note
        }
    }

    public struct Result: Codable, Sendable {
        public init() {}
    }
}

extension TowerMarkMethod {
    /// The title of the window with the ring and its note, which the helper finds it by.
    public static let pointingTitle = "Pointing"

    /// The titles of the windows that clicks go through and that hide nothing.
    public static let seeThroughTitles: Set<String> = [markerTitle, pointingTitle]

    /// A ring round something the user is shown, with a note beside it, as the steps in which its window
    /// comes up.
    public struct Pointing: Codable, Sendable, Equatable {
        public enum Stage: String, Codable, Sendable {
            /// Brings the window up, still clear, and says how large the note is.
            case lay
            /// Gives the clear window the size of `window`.
            case size
            /// Shows the ring and the note where they go in the window.
            case show
            /// Makes the window clear for a moment.
            case clear
            /// Takes the window away.
            case end
        }

        public var id: Int
        public var stage: Stage
        public var note: String
        public var window: Size?
        /// Where the ring goes in the window.
        public var ring: Rect?
        /// Where the note goes in the window.
        public var label: Rect?
        /// How long it shows, in seconds.
        public var seconds: Double

        public init(id: Int, stage: Stage, note: String = "", window: Size? = nil, ring: Rect? = nil, label: Rect? = nil, seconds: Double = 0) {
            self.id = id
            self.stage = stage
            self.note = note
            self.window = window
            self.ring = ring
            self.label = label
            self.seconds = seconds
        }
    }
}
