import HarnessClient
import HarnessProtocol

/// What the window says about the bar and the AI it uses, worked out from the helper's state.
enum TalkTexts {
    /// How a provider is reached.
    enum Way: Equatable { case tool, key }

    /// What the bar's switch is called: with the keys the bar has, or those it would be asked for with
    /// while it is off.
    static func title(of talk: TowerState.Talk) -> String {
        let keys = talk.isOn ? talk.keys : talk.suggestedKeys
        return "Ask \(HarnessProduct.displayName)\(keys.map { " with \($0)" } ?? "")"
    }

    /// What is under the switch.
    static func detail(of talk: TowerState.Talk) -> String {
        "Opens a bar to type what you want done, such as \(SpokenRequest.examples.prefix(3).joined(separator: ", ")). Off, \(HarnessProduct.displayName) works for your agents only."
    }

    /// What the offer to set it up says.
    static func offer(speaks: Bool) -> String {
        "\(speaks ? "Hold a shortcut and say what you want, or press it and type" : "Press a shortcut and type what you want"). Simple commands need no AI. For the rest, \(HarnessProduct.displayName) uses the AI you pick."
    }

    /// What is wrong with the bar or its keys, and what to do about it.
    static func problem(of talk: TowerState.Talk) -> String? {
        if talk.unavailable == nil, talk.isOn, talk.canAskForKeys == false {
            return "This desktop gives apps no shortcuts, so a key has to be set in its own settings. Go through the setup again to see how. The Ask \(HarnessProduct.displayName) button in the panel opens the bar too."
        }
        return talk.unavailable ?? talk.shortcutProblem.map { "\($0) The Ask \(HarnessProduct.displayName) button in the panel opens the bar too." }
    }

    /// The provider that was picked; nil for none.
    static func current(_ talk: TowerState.Talk) -> AIProvider? {
        let picked = talk.provider.flatMap(AIProvider.init)
        switch talk.thinker {
        case "claudeCode": return .claude
        case "openCode": return picked?.tool == .openCode ? picked : .openRouter
        case "codex": return .openAI
        case "model": return .at(talk.address)
        default: return nil
        }
    }

    /// How the provider that was picked is reached; nil for none.
    static func way(_ talk: TowerState.Talk) -> Way? {
        switch talk.thinker {
        case "claudeCode", "openCode", "codex": .tool
        case "model": .key
        default: nil
        }
    }

    /// Whether `provider` is the one in use, reached `way`.
    static func isInUse(_ provider: AIProvider, _ way: Way, _ talk: TowerState.Talk) -> Bool {
        current(talk) == provider && self.way(talk) == way
    }

    /// Who gets what, for the one in use, or why what was picked isn't used. `isThere` says whether a tool
    /// is on this computer.
    static func note(_ talk: TowerState.Talk, isThere: (AIProvider.Tool) -> Bool) -> String {
        let what = "gets your request, the names of your open apps and the text of the window you’re in."
        guard let provider = current(talk) else { return "Nothing leaves this computer." }
        if way(talk) == .tool, let tool = provider.tool {
            guard isThere(tool) else {
                return "\(tool.name) was picked and isn’t on this computer, so only the commands \(HarnessProduct.displayName) knows work. Your choice is kept until you pick another."
            }
            return tool == .openCode ? "OpenCode, and the model it uses, \(what)" : "\(tool.name) \(what)"
        }
        return provider == .local ? "Your server \(what)" : "\(provider.name) \(what)"
    }

    /// What the field for a key says while it is empty.
    static func keyHint(_ provider: AIProvider, hasKey: Bool) -> String {
        if hasKey { return "Key kept in your keyring. Type to change it" }
        return provider == .local ? "Key, only if your server needs one" : "Key, kept in your keyring"
    }

    /// What to tell a user whose desktop has no keyring, beside what is wrong with it.
    static func withoutKeyring(_ provider: AIProvider, _ problem: String) -> String {
        if provider == .local { return "\(problem) A server that needs no key works all the same." }
        return "\(problem) " + (provider.tool.map { "Use \($0.name), or a local model that needs no key." } ?? "Use one of the tools, or a local model that needs no key.")
    }
}

/// A list of models that typing narrows.
enum ModelSearch {
    /// How many show at once.
    static let most = 6

    /// The models that have all the words in `wanted`, the one in use first while nothing is typed.
    static func shown(_ models: [String], chosen: String?, wanted: String) -> [String] {
        let words = wanted.lowercased().split(separator: " ")
        let found = models.filter { model in words.allSatisfy { model.lowercased().contains($0) } }
        let first = words.isEmpty ? [chosen].compactMap(\.self).filter { !$0.isEmpty } : []
        return Array((first + found.filter { !first.contains($0) }).prefix(most))
    }
}
