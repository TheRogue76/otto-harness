import HarnessClient
import HarnessCore
import HarnessHelperCore
import HarnessProtocol
import SwiftUI

/// A group of settings on a card, under its title, with a note below.
struct CardSection<Content: View>: View {
    var title: String
    var note: String?
    @ViewBuilder var content: Content

    init(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) {
        (self.title, self.note) = (title, note)
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: title)
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            if let note {
                Text(note).font(.system(size: 12)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The line between two rows on a card.
struct RowDivider: View {
    var body: some View { Rectangle().fill(Theme.divider).frame(height: 1).padding(.leading, 12) }
}

/// A setting's name and what it does, with its switch.
struct SettingRow: View {
    var title: String
    var detail: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(isOn: $isOn) { Text(title) }
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .padding(12)
    }
}

/// One paired agent: its name, when the user allowed it and who signed it, and Revoke.
struct PairedAgentRow: View {
    var agent: PairingStore.Pairing
    var revoke: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Monogram(name: agent.displayName, size: 28, fill: Theme.control)
            VStack(alignment: .leading, spacing: 1) {
                Text(agent.displayName).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.textMuted).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Revoke", action: revoke)
                .buttonStyle(.tower(.outline))
                .accessibilityLabel("Revoke \(agent.displayName)")
        }
        .padding(.horizontal, 12)
    }

    /// "Allowed 12 Oct · team 2DC432GLL2", or "· not signed"; the year shows when it isn't this one.
    private var detail: String {
        let thisYear = Calendar.current.isDate(agent.approvedAt, equalTo: Date(), toGranularity: .year)
        let date = thisYear
            ? agent.approvedAt.formatted(.dateTime.day().month(.abbreviated))
            : agent.approvedAt.formatted(.dateTime.day().month(.abbreviated).year())
        let allowed = "Allowed \(date)"
        let parts = agent.key.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count >= 3 else { return allowed }
        return parts[1] == "unsigned" ? "\(allowed) · not signed" : "\(allowed) · team \(parts[1])"
    }
}

/// What works out the requests Otto doesn't know, and where the window's text goes with each.
struct ThinkerRow: View {
    @Bindable var settings: HelperSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("For other requests").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 8)
                Picker("For other requests", selection: $settings.talkThinker) {
                    Text("Nothing").tag(TalkThinkerKind.none)
                    Text("Claude Code").tag(TalkThinkerKind.claudeCode)
                    Text("A model").tag(TalkThinkerKind.model)
                }
                .labelsHidden().fixedSize().controlSize(.small)
            }
            Text(detail).font(.system(size: 12)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            if settings.talkThinker == .model { ModelFields(settings: settings) }
        }
        .padding(12)
    }

    private var detail: String {
        switch settings.talkThinker {
        case .none: "Only the requests \(HarnessProduct.displayName) knows are done."
        case .claudeCode where CodingAgentThinker.find() == nil: "Claude Code isn't on this Mac. Install it and sign in, then pick it again."
        case .claudeCode: "Your own Claude Code, signed in as you are. It gets the request and the text of the window, and writes the steps."
        case .model: "A company's model with your key, or a server of your own. It gets the request and the text of the window, and writes the steps."
        }
    }
}

/// Where a model is: its address, its name there and the key for it, which goes to the keychain.
struct ModelFields: View {
    @Bindable var settings: HelperSettings
    /// Addresses to pick from, by the name of who is there.
    var places: [(name: String, address: String)] = []
    var saved: () -> Void = {}
    @State private var address = ""
    @State private var name = ""
    @State private var key = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !places.isEmpty {
                HStack(spacing: 6) {
                    ForEach(places, id: \.name) { place in
                        Button(place.name) { address = place.address }.buttonStyle(.tower(address == place.address ? .primary : .outline))
                    }
                }
            }
            TextField("Address", text: $address, prompt: Text("https://api.anthropic.com/v1"))
            TextField("Model", text: $name, prompt: Text("Model"))
            SecureField("Key", text: $key, prompt: Text("Key, kept in your keychain"))
            HStack {
                Text(problem ?? "").font(.system(size: 12)).foregroundStyle(Theme.accentText).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Save", action: save).buttonStyle(.tower(.outline))
            }
        }
        .textFieldStyle(.roundedBorder).font(.system(size: 12))
        .onAppear { (address, name) = settings.talkModel }
    }

    /// Keeps the address, the model and a key that was typed, unless the address can't be used.
    private func save() {
        do {
            _ = try ModelThinker(address: address, key: key, model: name)
            if !key.isEmpty, !KeyStore.keep(key, for: address) {
                problem = "The key couldn't be kept in the keychain."
                return
            }
            key = ""
            settings.talkModel = (address, name)
            problem = "Saved."
            saved()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// What the user is asked about first: nothing, the kinds of step they pick, or every step.
struct AskRulesRows: View {
    @Bindable var settings: HelperSettings

    private static let names: [(AskKind, String)] = [
        (.send, "Sending a message or a post"), (.delete, "Deleting something"), (.pay, "Paying or buying"), (.signIn, "Signing in"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Ask me before", selection: $settings.askRules.mode) {
                Text("Nothing").tag(AskRules.Mode.nothing)
                Text("What I choose").tag(AskRules.Mode.chosen)
                Text("Every step").tag(AskRules.Mode.everything)
            }
            .pickerStyle(.segmented).labelsHidden()
            if settings.askRules.mode == .chosen {
                ForEach(Self.names, id: \.0) { kind, name in
                    Toggle(isOn: chosen(kind)) { Text(name).font(.system(size: 13)).foregroundStyle(Theme.textPrimary) }
                        .toggleStyle(.checkbox)
                }
            }
        }
        .padding(12)
    }

    private func chosen(_ kind: AskKind) -> Binding<Bool> {
        Binding(
            get: { settings.askRules.kinds.contains(kind) },
            set: { on in if on { settings.askRules.kinds.insert(kind) } else { settings.askRules.kinds.remove(kind) } }
        )
    }
}
