import Foundation

/// Who can work out the requests Otto doesn't know, as the user picks them.
public enum AIProvider: String, CaseIterable, Sendable {
    case claude, openAI, gemini, openRouter, deepSeek, local

    /// A program of the user's own that reaches a provider with their sign-in.
    /// Its raw value is what the settings call it.
    public enum Tool: String, CaseIterable, Sendable {
        case claudeCode, openCode, codex

        public var name: String {
            switch self {
            case .claudeCode: "Claude Code"
            case .openCode: "OpenCode"
            case .codex: "Codex"
            }
        }

        /// Whether the user picks which of its models answers.
        public var hasModels: Bool { self != .claudeCode }

        /// The models it can use, asked of the program at `program`.
        public func models(of program: URL) throws -> [String] {
            switch self {
            case .claudeCode: []
            case .openCode: try OpenCodeThinker.models(of: program)
            case .codex: try CodexThinker.models(of: program)
            }
        }

        /// The program, when it is on this computer.
        public func find() -> URL? {
            switch self {
            case .claudeCode: CodingAgentThinker.find()
            case .openCode: OpenCodeThinker.find()
            case .codex: CodexThinker.find()
            }
        }
    }

    public var name: String {
        switch self {
        case .claude: "Claude"
        case .openAI: "OpenAI"
        case .gemini: "Gemini"
        case .openRouter: "OpenRouter"
        case .deepSeek: "DeepSeek"
        case .local: "Local model"
        }
    }

    /// How it can be reached, in a few words.
    public var detail: String {
        switch self {
        case .claude: "Claude Code or an API key"
        case .openAI: "Codex or an API key"
        case .gemini: "An API key"
        case .openRouter, .deepSeek: "OpenCode or an API key"
        case .local: "Private and free. On this computer or your network"
        }
    }

    /// The tool that reaches it, if Otto can use one.
    public var tool: Tool? {
        switch self {
        case .claude: .claudeCode
        case .openAI: .codex
        case .openRouter, .deepSeek: .openCode
        case .gemini, .local: nil
        }
    }

    /// What to call having its tool choose the model; nil where one has to be picked or none can be.
    public var usualModel: String? {
        guard self != .deepSeek, let tool, tool.hasModels else { return nil }
        return "The model \(tool.name) uses"
    }

    /// Where its models answer; nil for a server of the user's own.
    public var address: String? {
        switch self {
        case .claude: "https://api.anthropic.com/v1"
        case .openAI: "https://api.openai.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openRouter: "https://openrouter.ai/api/v1"
        case .deepSeek: "https://api.deepseek.com/v1"
        case .local: nil
        }
    }

    /// The servers people run themselves, with the address each has unless it was changed.
    public static let servers: [(name: String, address: String)] = [("Ollama", "http://localhost:11434/v1"), ("LM Studio", "http://localhost:1234/v1")]

    /// The provider whose models answer at `address`.
    public static func at(_ address: String) -> AIProvider {
        allCases.first { $0.address == address } ?? .local
    }

    /// Those of a tool's `models` that are this provider's; all of them for OpenRouter, which stands
    /// for everything the tool reaches.
    public func own(_ models: [String]) -> [String] {
        self == .deepSeek ? models.filter { $0.lowercased().contains("deepseek") } : models
    }
}
