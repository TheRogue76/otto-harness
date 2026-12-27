/// The user's answer to the question the marker app shows, or that the question came up. Only the
/// marker app the helper started may call it.
public enum TowerAnswerMethod: RPCMethod {
    public static let name = "tower.answer"
    public static let requiresPairing = false

    /// The title of the window with the question, which the helper finds it by.
    public static let title = "Question"
    /// How long after a question shows the clicks on it count for nothing, in milliseconds.
    public static let deaf = 500

    public struct Params: Codable, Sendable {
        public var token: String
        /// The question it is about.
        public var id: Int
        public var isYes: Bool

        public init(token: String, id: Int, isYes: Bool) {
            self.token = token
            self.id = id
            self.isYes = isYes
        }
    }

    public struct Result: Codable, Sendable {
        public init() {}
    }
}

/// Changes what the user is asked about first, whether steps are only told and what is left out of
/// pictures. Only the panel the helper started may call it.
public enum TowerRulesMethod: RPCMethod {
    public static let name = "tower.rules"
    public static let requiresPairing = false

    public struct Params: Codable, Sendable {
        public var token: String
        public var rules: TowerState.Rules

        public init(token: String, rules: TowerState.Rules) {
            self.token = token
            self.rules = rules
        }
    }

    public struct Result: Codable, Sendable {
        public init() {}
    }
}

extension TowerMarkMethod {
    /// A question for the user before a step: first to lay out, still clear, while the helper puts its
    /// window in place; then, with the same `id` and `placed`, to show. Without `question` the card goes.
    public struct Ask: Codable, Sendable, Equatable {
        public var id: Int
        /// Who wants to do the step.
        public var asker: String
        public var question: String?
        /// The text about to be typed.
        public var detail: String?
        /// The room to leave above the card in its window, where the window can't be put lower itself.
        public var space: Double
        public var placed: Bool

        public init(id: Int, asker: String = "", question: String? = nil, detail: String? = nil, space: Double = 0, placed: Bool = false) {
            self.id = id
            self.asker = asker
            self.question = question
            self.detail = detail
            self.space = space
            self.placed = placed
        }
    }
}

extension TowerState {
    /// The user's rules for what is done on their computer, as the panel's settings show them.
    public struct Rules: Codable, Sendable, Equatable {
        /// How much the user is asked about first: `nothing`, `chosen` or `everything`.
        public var mode: String
        /// The kinds of step they are asked about when the mode is `chosen`.
        public var kinds: [String]
        public var dryRun: Bool
        public var hidesPasswords: Bool

        public init(mode: String, kinds: [String], dryRun: Bool, hidesPasswords: Bool) {
            self.mode = mode
            self.kinds = kinds
            self.dryRun = dryRun
            self.hidesPasswords = hidesPasswords
        }
    }
}
