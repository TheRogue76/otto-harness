import HarnessClient
import HarnessCore
import HarnessHelperCore
import HarnessMac
import HarnessProtocol
import SwiftUI

/// The panel's settings page: how agents' clicks reach windows, what the helper draws on screen,
/// the recent activity list, the paired agents, and starting at login.
struct SettingsView: View {
    @Bindable var settings: HelperSettings
    var activity: ActivityCenter
    var pairing: PairingCoordinator
    var back: () -> Void

    /// How many paired agents the list shows before it scrolls.
    private static let visiblePairings = 5
    private static let pairingRowHeight: CGFloat = 48

    /// Whether macOS opens the helper at login, as a login item.
    @State private var startsAtLogin = LoginItem.isEnabled

    /// Why speaking couldn't be turned on.
    @State private var voiceProblem: String?

    private var voiceNote: String {
        voiceProblem ?? "Hold ⌃Space and say it: it is done as you speak. What you say becomes text on this Mac, and the microphone is on only while you hold it."
    }

    /// The helper's name, "Otto" or "Otto Dev".
    private static var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? HarnessProduct.displayName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            section("General") {
                SettingRow(
                    title: "Start at login",
                    detail: "Open \(Self.appName) when you log in, so its icon is in the menu bar from the start.",
                    isOn: $startsAtLogin
                )
            }
            section("Talk to \(HarnessProduct.displayName)") {
                SettingRow(
                    title: "Ask with ⌃Space",
                    detail: "A small bar for requests such as “scroll down” or “press Save”, done in the app in front. No AI, and nothing leaves this Mac.",
                    isOn: $settings.talkBar
                )
                if SpeechInput.isOffered {
                    rowDivider
                    SettingRow(title: "Hold it to speak", detail: voiceNote, isOn: $settings.talkVoice)
                        .disabled(!settings.talkBar)
                        .opacity(settings.talkBar ? 1 : 0.5)
                }
                rowDivider
                ThinkerRow(settings: settings).disabled(!settings.talkBar).opacity(settings.talkBar ? 1 : 0.5)
            }
            .onChange(of: settings.talkVoice) { _, on in
                guard on else { return }
                Task {
                    voiceProblem = await SpeechInput.getReady()
                    if voiceProblem != nil { settings.talkVoice = false }
                }
            }
            section("Ask me before", note: "For your agents and for what you ask the bar. Buttons are known by their names in English.") {
                AskRulesRows(settings: settings)
            }
            section("Input") {
                SettingRow(
                    title: "Clicks and scrolls in the background",
                    detail: "Agents click and scroll windows without your mouse. Off, they always use the real mouse, which waits until you're idle and brings the app to the front.",
                    isOn: $settings.backgroundRoute
                )
            }
            section("On screen", note: "These change only what you see; agents can do the same things, and ⌃⌥⌘. still stops them.") {
                SettingRow(title: "Window outline", detail: "An orange ring and tab on the window an agent acts in.", isOn: $settings.windowOutline)
                rowDivider
                SettingRow(title: "Also when agents read", detail: "Outline windows agents read or capture, too.", isOn: $settings.outlineReads)
                    .disabled(!settings.windowOutline)
                    .opacity(settings.windowOutline ? 1 : 0.5)
                rowDivider
                SettingRow(
                    title: "Driving panel and click ripple",
                    detail: "“Agent is driving” with Pause and Stop, and a ripple where it clicks.",
                    isOn: $settings.drivingPanel
                )
            }
            section("Recent activity") {
                recentRow
            }
            section("Paired agents", note: pairing.paired.isEmpty ? nil : "A revoked agent asks again the next time it acts.") {
                pairedList
            }
        }
        .onAppear { startsAtLogin = LoginItem.isEnabled }
        .onChange(of: startsAtLogin) { _, on in
            guard on != LoginItem.isEnabled else { return }
            do {
                try LoginItem.setEnabled(on)
            } catch {
                startsAtLogin = LoginItem.isEnabled
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: back) {
                IconButtonFace(systemName: "chevron.left")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            .help("Back")
            Text("Settings").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 8)
        }
        .frame(height: 28)
    }

    private func section<Content: View>(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: title)
            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            if let note {
                Text(note).font(.system(size: 12)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var rowDivider: some View {
        Rectangle().fill(Theme.divider).frame(height: 1).padding(.leading, 12)
    }

    private var recentRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(recentCount).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                Text("Clears the list in this panel; the journal keeps its own record.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Clear") { activity.clearRecent() }
                .buttonStyle(.tower(.outline))
                .disabled(activity.recent.isEmpty)
                .opacity(activity.recent.isEmpty ? 0.5 : 1)
                .accessibilityLabel("Clear recent activity")
        }
        .padding(12)
    }

    private var recentCount: String {
        switch activity.recent.count {
        case 0: "Nothing in the list"
        case 1: "1 entry in the list"
        case let count: "\(count) entries in the list"
        }
    }

    @ViewBuilder private var pairedList: some View {
        if pairing.paired.isEmpty {
            Text("No agents paired. An agent asks the first time it acts.")
                .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                .padding(12)
        } else if pairing.paired.count > Self.visiblePairings {
            ScrollView { pairedRows }
                .frame(height: CGFloat(Self.visiblePairings) * Self.pairingRowHeight)
        } else {
            pairedRows
        }
    }

    private var pairedRows: some View {
        VStack(spacing: 0) {
            ForEach(Array(pairing.paired.enumerated()), id: \.element.key) { index, agent in
                if index > 0 { rowDivider }
                PairedAgentRow(agent: agent) { pairing.revoke(key: agent.key) }
                    .frame(height: Self.pairingRowHeight)
            }
        }
    }
}

/// A setting's name and what it does, with its switch.
private struct SettingRow: View {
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
private struct PairedAgentRow: View {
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
private struct ThinkerRow: View {
    @Bindable var settings: HelperSettings
    @State private var address = ""
    @State private var name = ""
    @State private var key = ""
    @State private var problem: String?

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
            if settings.talkThinker == .model { fields }
        }
        .padding(12)
        .onAppear { (address, name) = settings.talkModel }
    }

    private var detail: String {
        switch settings.talkThinker {
        case .none: "Only the requests \(HarnessProduct.displayName) knows are done."
        case .claudeCode where CodingAgentThinker.find() == nil: "Claude Code isn't on this Mac. Install it and sign in, then pick it again."
        case .claudeCode: "Your own Claude Code, signed in as you are. It gets the request and the text of the window, and writes the steps."
        case .model: "A company's model with your key, or a server of your own. It gets the request and the text of the window, and writes the steps."
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 6) {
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
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// What the user is asked about first: nothing, the kinds of step they pick, or every step.
private struct AskRulesRows: View {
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
