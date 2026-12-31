import AppKit
import HarnessClient
import HarnessCore
import HarnessHelperCore
import HarnessProtocol
import SwiftUI

/// The AI providers to pick from, each opening to how it is reached, and none at all.
struct ProviderPicker: View {
    @Bindable var settings: HelperSettings
    /// The one shown open at first; nil for the one in use.
    var shows: AIProvider?
    @State private var open: AIProvider?

    var body: some View {
        VStack(spacing: 6) {
            ForEach(AIProvider.allCases, id: \.self) { provider in
                ProviderRow(settings: settings, provider: provider, isInUse: Self.current(settings) == provider, isOpen: open == provider) {
                    open = open == provider ? nil : provider
                }
                .id(provider)
            }
            row(isInUse: settings.talkThinker == .none)
        }
        .onAppear { open = shows ?? Self.current(settings) }
    }

    private func row(isInUse: Bool) -> some View {
        Button {
            (settings.talkThinker, open) = (.none, nil)
        } label: {
            ProviderHead(name: "No AI", detail: "Only the commands \(HarnessProduct.displayName) knows", isInUse: isInUse) {
                Image(systemName: "nosign").font(.system(size: 17)).foregroundStyle(Theme.textMuted)
            }
        }
        .buttonStyle(.plain).background(ProviderCard(isInUse: isInUse)).accessibilityAddTraits(isInUse ? .isSelected : [])
    }

    /// The provider in use; nil for none.
    static func current(_ settings: HelperSettings) -> AIProvider? {
        let picked = settings.talkProvider.flatMap(AIProvider.init)
        switch settings.talkThinker {
        case .none: return nil
        case .claudeCode: return .claude
        case .openCode: return picked?.tool == .openCode ? picked : .openRouter
        case .codex: return .openAI
        case .model: return .at(settings.talkModel.address)
        }
    }

    /// Who gets what, for the one in use.
    static func note(for settings: HelperSettings) -> String {
        let what = "gets your request, the names of your open apps and the text of the window you’re in."
        switch settings.talkThinker {
        case .none: return "Nothing leaves this Mac."
        case .claudeCode: return "Claude Code \(what)"
        case .openCode: return "OpenCode, and the model it uses, \(what)"
        case .codex: return "Codex \(what)"
        case .model:
            let provider = AIProvider.at(settings.talkModel.address)
            return provider == .local ? "Your server \(what)" : "\(provider.name) \(what)"
        }
    }
}

/// The card a provider is on, with a stronger edge when it is in use.
private struct ProviderCard: View {
    var isInUse: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isInUse ? Theme.textPrimary : Theme.border, lineWidth: isInUse ? 2 : 1))
    }
}

/// A provider's logo, its name and how it is reached.
private struct ProviderHead<Logo: View>: View {
    var name: String
    var detail: String
    var isInUse: Bool
    @ViewBuilder var logo: Logo

    var body: some View {
        HStack(spacing: 14) {
            logo.frame(width: 20, height: 20).frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.inset)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 15, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
            }
            Spacer(minLength: 8)
            if isInUse { Text("✓ In use").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.successText) }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// A provider's logo, or a sign for a server of the user's own.
private struct ProviderLogo: View {
    var provider: AIProvider

    var body: some View {
        if provider == .local {
            Image(systemName: "server.rack").font(.system(size: 17))
        } else if let url = ["svg", "png"].lazy.compactMap({ Bundle.main.url(forResource: provider.rawValue.lowercased(), withExtension: $0, subdirectory: "providers") }).first,
                  let image = NSImage(contentsOf: url) {
            Image(nsImage: image).renderingMode(provider == .openAI ? .template : .original).resizable().scaledToFit()
        }
    }
}

/// One provider: closed, its name; open, its tool or a key, and the model.
private struct ProviderRow: View {
    /// How the provider is reached.
    private enum Way { case tool, key }

    @Bindable var settings: HelperSettings
    var provider: AIProvider
    var isInUse: Bool
    var isOpen: Bool
    var toggle: () -> Void
    @State private var way = Way.key

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                ProviderHead(name: provider.name, detail: provider.detail, isInUse: isInUse) { ProviderLogo(provider: provider) }
            }
            .buttonStyle(.plain).accessibilityAddTraits(isInUse ? .isSelected : [])
            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    if let tool = provider.tool {
                        Picker("How", selection: $way) {
                            Text(tool.name).tag(Way.tool)
                            Text("API key").tag(Way.key)
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 260)
                        if way == .tool { ToolFields(settings: settings, provider: provider, tool: tool) }
                    }
                    if way == .key { KeyFields(settings: settings, provider: provider) }
                }
                .padding(.leading, 60).padding(.trailing, 14).padding(.bottom, 12)
            }
        }
        .background(ProviderCard(isInUse: isInUse))
        .onAppear { way = provider.tool == nil || (isInUse && settings.talkThinker == .model) ? .key : .tool }
    }
}

/// Using a provider through the user's own tool.
private struct ToolFields: View {
    @Bindable var settings: HelperSettings
    var provider: AIProvider
    var tool: AIProvider.Tool
    @State private var program: URL?
    @State private var models: [String]?

    private var kind: TalkThinkerKind {
        switch tool {
        case .claudeCode: .claudeCode
        case .openCode: .openCode
        case .codex: .codex
        }
    }
    private var isInUse: Bool { settings.talkThinker == kind && ProviderPicker.current(settings) == provider }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                if program != nil {
                    Text("✓ Found on this Mac").fontWeight(.semibold).foregroundStyle(Theme.successText)
                    Text(tool == .claudeCode ? "Uses the plan you already pay for" : "Signed in as you are").foregroundStyle(Theme.textMuted)
                    Spacer(minLength: 8)
                    if !isInUse { Button("Use \(tool.name)") { use(model: "") }.buttonStyle(.tower(.primary)) }
                } else {
                    Text("Not on this Mac. Install \(tool.name) and sign in, then come back.").foregroundStyle(Theme.textMuted)
                }
            }
            if tool.hasModels, program != nil {
                if let models, provider == .deepSeek, models.isEmpty {
                    Text("OpenCode has no DeepSeek model yet. Sign in to one there first.").foregroundStyle(Theme.accentText)
                } else {
                    ModelChooser(models: models ?? [], chosen: isInUse ? settings.talkToolModel : nil, usual: provider.usualModel, choose: use)
                }
            }
        }
        .font(.system(size: 13))
        .task {
            program = tool.find()
            guard tool.hasModels, let program else { return }
            let all = await Task.detached { [tool] in (try? tool.models(of: program)) ?? [] }.value
            models = provider.own(all)
        }
    }

    private func use(model: String) {
        settings.talkToolModel = model.isEmpty && provider == .deepSeek ? models?.first ?? "" : model
        (settings.talkProvider, settings.talkThinker) = (provider.rawValue, kind)
    }
}

/// Using a provider with a key, or a server of the user's own: the address, the key and the model.
private struct KeyFields: View {
    @Bindable var settings: HelperSettings
    var provider: AIProvider
    @State private var address = ""
    /// The address that the key and the models are for.
    @State private var current = ""
    @State private var key = ""
    @State private var hasKey = false
    @State private var models: [String] = []
    @State private var isLooking = false
    @State private var problem: String?

    private var isInUse: Bool { settings.talkThinker == .model && AIProvider.at(settings.talkModel.address) == provider }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if provider == .local {
                HStack(spacing: 6) {
                    ForEach(AIProvider.servers, id: \.name) { server in
                        Button(server.name) {
                            go(to: server.address)
                            connect()
                        }
                        .buttonStyle(.tower(address == server.address ? .primary : .outline))
                    }
                }
                TextField("Address", text: $address, prompt: Text("http://192.168.1.20:8000/v1")).onSubmit(connect)
            }
            HStack(spacing: 8) {
                SecureField("Key", text: $key, prompt: Text(hasKey ? "Key kept in your keychain. Type to change it" : provider == .local ? "Key, only if your server needs one" : "Key, kept in your keychain"))
                    .onSubmit(connect)
                Button(isLooking ? "Looking…" : "Connect", action: connect).buttonStyle(.tower(.outline)).disabled(isLooking || address.isEmpty || (provider != .local && key.isEmpty && !hasKey))
                if hasKey {
                    Button("Forget the key") {
                        KeyStore.keep("", for: address)
                        (hasKey, models) = (false, [])
                        if isInUse { settings.talkThinker = .none }
                    }
                    .buttonStyle(.tower(.outline))
                }
            }
            if let problem { Text(problem).foregroundStyle(Theme.accentText).fixedSize(horizontal: false, vertical: true) }
            if !models.isEmpty || isInUse { ModelChooser(models: models, chosen: isInUse ? settings.talkModel.name : nil, usual: nil, choose: use) }
        }
        .textFieldStyle(.roundedBorder).font(.system(size: 13))
        .onChange(of: address) { go(to: address) }
        .onAppear {
            go(to: provider.address ?? (AIProvider.at(settings.talkModel.address) == .local ? settings.talkModel.address : ""))
            if hasKey || (isInUse && provider == .local) { connect() }
        }
    }

    /// Turns to another address, without what was typed or found for the one before: a key is only for the
    /// address it was typed for.
    private func go(to new: String) {
        guard new != current else { return }
        (address, current, key, models, problem) = (new, new, "", [], nil)
        hasKey = !new.isEmpty && !KeyStore.key(for: new).isEmpty
    }

    /// Asks for the models at the address, which says whether the key is right, and keeps the key.
    private func connect() {
        guard !address.isEmpty else { return }
        let typed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let used = typed.isEmpty ? KeyStore.key(for: address) : typed
        (isLooking, problem) = (true, nil)
        let asked = address
        Task {
            defer { isLooking = false }
            do {
                let found = try await ModelThinker.models(address: asked, key: used)
                guard asked == address else { return }
                if !typed.isEmpty, !KeyStore.keep(typed, for: asked) {
                    problem = "The key couldn’t be kept in the keychain."
                    return
                }
                (models, key, hasKey) = (found, "", !used.isEmpty)
                if isInUse, !typed.isEmpty { settings.talkModel = settings.talkModel }
            } catch {
                if asked == address { (models, problem) = ([], error.localizedDescription) }
            }
        }
    }

    private func use(model: String) {
        settings.talkModel = (address, model)
        (settings.talkProvider, settings.talkThinker) = (provider.rawValue, .model)
    }
}

/// A list of models that typing narrows.
private struct ModelChooser: View {
    var models: [String]
    /// The one in use; nil when none of these is.
    var chosen: String?
    /// What to call having the tool choose; nil when one has to be picked.
    var usual: String?
    var choose: (String) -> Void
    @State private var wanted = ""

    private static let most = 6

    private var shown: [String] {
        let words = wanted.lowercased().split(separator: " ")
        let found = models.filter { model in words.allSatisfy { model.lowercased().contains($0) } }
        let first = chosen.map { mine in mine.isEmpty || !words.isEmpty ? [] : [mine] } ?? []
        return Array((first + found.filter { $0 != first.first }).prefix(Self.most))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if models.count > Self.most { TextField("Search models", text: $wanted, prompt: Text("Search \(models.count) models")).padding(.bottom, 4) }
            if let usual, wanted.isEmpty { line(usual, "") }
            ForEach(shown, id: \.self) { line($0, $0) }
        }
        .textFieldStyle(.roundedBorder).font(.system(size: 13))
    }

    private func line(_ name: String, _ model: String) -> some View {
        Button { choose(model) } label: {
            HStack {
                Text(name).lineLimit(1).truncationMode(.middle).foregroundStyle(chosen == model ? Theme.textPrimary : Theme.textSecondary)
                Spacer(minLength: 8)
                if chosen == model { Text("✓").fontWeight(.semibold).foregroundStyle(Theme.successText) }
            }
            .padding(.horizontal, 10).frame(height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(chosen == model ? .isSelected : [])
    }
}
