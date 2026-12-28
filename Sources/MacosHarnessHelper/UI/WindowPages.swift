import AppKit
import HarnessCore
import HarnessHelperCore
import HarnessProtocol
import SwiftUI

/// A page's title with a line under it.
private struct PageTitle: View {
    var title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 26, weight: .semibold)).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

/// Who is at work, whether Otto can work, and the offer to talk to it.
struct HomePage: View {
    var models: WindowModels
    @State private var stepsToday: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    PageTitle(title: models.permissions.allGranted ? "Otto is ready" : "Otto needs two switches")
                    HStack(spacing: 8) {
                        Dot(color: models.permissions.allGranted ? Theme.success : Theme.accent, size: 9)
                        Text(models.permissions.allGranted ? "Screen Recording and Accessibility are on" : "Screen Recording and Accessibility, in System Settings")
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
                if !models.permissions.allGranted {
                    Button("Set up", action: models.actions.openSetup).buttonStyle(.tower(.primary, height: 36))
                } else if !models.activity.sessions.isEmpty {
                    HStack(spacing: 6) {
                        Dot(color: Theme.accent, size: 8)
                        Text("\(models.activity.sessions.count) driving").fontWeight(.semibold)
                    }
                    .foregroundStyle(Theme.accentText).padding(.horizontal, 14).frame(height: 32).background(Capsule().fill(Theme.accentTint))
                }
            }
            if let newer = models.update.newer {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Otto \(newer.version) is ready").fontWeight(.semibold)
                        Text("You have \(HarnessVersion.string)").font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                    }
                    Spacer()
                    Button("See it") { NSWorkspace.shared.open(newer.page) }.buttonStyle(.tower(.primary, height: 34))
                }
                .padding(.horizontal, 18).padding(.vertical, 14).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            }
            if models.settings.dryRun {
                HStack {
                    Text("Dry run is on: every step says what it would do, and does nothing.").foregroundStyle(Theme.accentText)
                    Spacer()
                    Button("Turn it off") { models.settings.dryRun = false }.buttonStyle(.tower(.outline, height: 32))
                }
                .padding(.horizontal, 18).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            }
            SessionList(activity: models.activity, thumbnails: models.thumbnails)
            HStack(spacing: 14) {
                tile("Paired agents", models.pairing.paired.count.formatted(), .agents)
                tile("Steps today", stepsToday?.formatted() ?? "–", .journal)
                tile("Rules", rules, .rules)
            }
            if !models.settings.talkBar { offer }
        }
        .task {
            let directory = models.journalDirectory
            stepsToday = await Task.detached { Journal.steps(in: directory) }.value
        }
    }

    private var rules: String {
        let asks = switch models.settings.askRules.mode {
        case .nothing: 0
        case .chosen: models.settings.askRules.kinds.count
        case .everything: 1
        }
        let apps = (try? models.policy.current().get()).map { $0.blocked.count + $0.readOnly.count } ?? 0
        return asks + apps == 0 ? "None" : (asks + apps).formatted()
    }

    private func tile(_ title: String, _ value: String, _ page: WindowPage) -> some View {
        Button { models.navigation.page = page } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                Text(value).font(.system(size: 22, weight: .semibold)).monospacedDigit()
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var offer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Also in Otto, if you want it").font(.system(size: 13)).foregroundStyle(Theme.textMuted)
            TalkOffer(navigation: models.navigation)
            Text("Skip it and nothing changes.").font(.system(size: 13)).foregroundStyle(Theme.textMuted)
        }
    }
}

/// What talking to Otto is, with the way to set it up.
private struct TalkOffer: View {
    var navigation: WindowNavigation

    var body: some View {
        HStack(spacing: 20) {
            Image(systemName: "mic").font(.system(size: 22)).frame(width: 56, height: 56).background(Circle().fill(Theme.inset)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text("Talk to Otto").font(.system(size: 18, weight: .semibold))
                Text("Hold a key and say what you want. Simple commands need no AI. For the rest, Otto uses the AI you pick.")
                    .foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("Set up") { navigation.setup = .voice }.buttonStyle(.tower(.primary, height: 38))
        }
        .padding(.horizontal, 22).padding(.vertical, 20)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.border))
    }
}

/// The agents at work and those that may work.
struct AgentsPage: View {
    var models: WindowModels

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(title: "Agents")
            SessionList(activity: models.activity, thumbnails: models.thumbnails)
            CardSection("Paired", note: models.pairing.paired.isEmpty ? nil : "A revoked agent asks again the next time it acts.") {
                if models.pairing.paired.isEmpty {
                    Text("None yet. An agent asks the first time it acts.").foregroundStyle(Theme.textMuted).padding(12)
                }
                ForEach(Array(models.pairing.paired.enumerated()), id: \.element.key) { index, agent in
                    if index > 0 { RowDivider() }
                    PairedAgentRow(agent: agent) { models.pairing.revoke(key: agent.key) }.frame(height: 52)
                }
            }
        }
    }
}

/// The settings of the talk bar, or the offer to set it up.
struct TalkPage: View {
    var models: WindowModels

    /// How to ask, with the settings as they are.
    static func howTo(_ settings: HelperSettings) -> String {
        let keys = settings.talkShortcut.display
        guard settings.talkVoice, SpeechFiles.shared.isReady else { return "Press \(keys) and type what you want." }
        return settings.talkAlways ? "Press \(keys) and say what you want, one request after another." : "Hold \(keys) and say what you want, or press it and type."
    }

    @State private var voiceProblem: String?

    var body: some View {
        @Bindable var settings = models.settings
        let keys = settings.talkShortcut.display
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(title: "Talk", detail: settings.talkBar ? Self.howTo(settings) : nil)
            if settings.talkBar {
                CardSection("The bar") {
                    SettingRow(title: "Ask with \(keys)", detail: "Off, Otto works for your agents only.", isOn: $settings.talkBar)
                    if SpeechInput.isOffered {
                        RowDivider()
                        SettingRow(
                            title: "Speak to it", detail: voiceProblem ?? "What you say becomes text on this Mac.", isOn: $settings.talkVoice
                        )
                        if settings.talkVoice || SpeechFiles.shared.standing != .absent {
                            RowDivider()
                            SpeechFilesRow(files: .shared).padding(12)
                        }
                    }
                    if SpeechInput.isOffered, settings.talkVoice {
                        RowDivider()
                        SettingRow(
                            title: "Always listening",
                            detail: settings.talkAlways
                                ? "Press \(keys) to start and again to stop. The microphone stays on in between, and all you say that isn't a simple request goes to your AI. With a Bluetooth headset, music plays in call quality meanwhile."
                                : "Off, the microphone is on only while you hold \(keys).",
                            isOn: $settings.talkAlways
                        )
                        RowDivider()
                        MicrophoneRow(settings: settings).padding(12)
                    }
                    RowDivider()
                    ShortcutRow(settings: settings, talk: models.talk).padding(12)
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(text: "Your AI")
                    ProviderPicker(settings: settings)
                    Text(ProviderPicker.note(for: settings)).font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                }
                Button("Go through the setup again") { models.navigation.setup = .voice }.buttonStyle(.tower(.outline, height: 32))
            } else {
                TalkOffer(navigation: models.navigation)
            }
        }
        .onChange(of: settings.talkVoice) { _, on in
            guard on else { return }
            Task {
                voiceProblem = await SpeechInput.getReady()
                if voiceProblem != nil { settings.talkVoice = false } else { SpeechInput.warmUp() }
            }
        }
    }
}

/// The keys to pick from for the talk bar, with what is wrong with the picked ones.
struct ShortcutRow: View {
    @Bindable var settings: HelperSettings
    var talk: TalkBarController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ForEach(TalkShortcut.allCases, id: \.self) { keys in
                    Button(keys.display) { settings.talkShortcut = keys }
                        .buttonStyle(.tower(settings.talkShortcut == keys ? .primary : .outline, height: 34))
                        .accessibilityAddTraits(settings.talkShortcut == keys ? .isSelected : [])
                }
            }
            if let problem { Text(problem).font(.system(size: 13)).foregroundStyle(Theme.accentText).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private var problem: String? {
        let keys = settings.talkShortcut
        if Hotkey.Shortcut.talk(keys).isTakenByMacOS { return "macOS uses \(keys.display) too, as it does to switch keyboards. Pick another, or turn that one off in System Settings." }
        return talk.isShortcutTaken ? "Another app has \(keys.display). Pick another." : nil
    }
}

/// What the user is asked about first, and the apps agents are kept out of.
struct RulesPage: View {
    var models: WindowModels

    var body: some View {
        @Bindable var settings = models.settings
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(title: "Rules", detail: "Otto has none unless you add them. They hold for your AI and for every agent.")
            CardSection("Ask me before", note: "Buttons are known by their names in English.") { AskRulesRows(settings: models.settings) }
            CardSection("Dry run") {
                SettingRow(title: "Only say what would be done", detail: "Each step says what it would do, and does nothing. For your AI and for agents.", isOn: $settings.dryRun)
            }
            CardSection("Pictures") {
                SettingRow(
                    title: "Hide passwords in pictures", detail: "Password fields and password managers are blacked out. Films leave out password managers only.",
                    isOn: $settings.hidesPasswords
                )
            }
            CardSection("Apps") {
                switch models.policy.current() {
                case .success(let policy):
                    let apps = policy.blocked.map { ($0, "Hidden from agents") } + policy.readOnly.map { ($0, "Read only") }
                    if apps.isEmpty { Text("Agents may use every app.").foregroundStyle(Theme.textSecondary).padding(12) }
                    ForEach(Array(apps.enumerated()), id: \.offset) { index, app in
                        if index > 0 { RowDivider() }
                        HStack {
                            Text(app.0)
                            Spacer()
                            Text(app.1).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                        }
                        .padding(12)
                    }
                case .failure(let error):
                    Text(error.message).foregroundStyle(Theme.accentText).padding(12)
                }
                RowDivider()
                Button("Edit the list…", action: models.actions.editPolicy).buttonStyle(.tower(.outline)).padding(12)
            }
        }
    }
}

/// The steps taken lately, and the files with all of them.
struct JournalPage: View {
    var models: WindowModels

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                PageTitle(title: "Journal", detail: "Every step is kept on this Mac for 30 days, without the text that was typed.")
                Spacer()
                Button("Clear this list") { models.activity.clearRecent() }.buttonStyle(.tower(.outline, height: 32)).disabled(models.activity.recent.isEmpty)
                Button("Show the files", action: models.actions.showJournal).buttonStyle(.tower(.outline, height: 32))
            }
            RecentSteps(activity: models.activity, most: 200)
        }
    }
}

/// How the app starts, how agents work and what shows on screen.
struct SettingsPage: View {
    var models: WindowModels
    @State private var startsAtLogin = LoginItem.isEnabled

    var body: some View {
        @Bindable var settings = models.settings
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(title: "Settings")
            CardSection("General") {
                SettingRow(title: "Start at login", detail: "Open \(models.title) when you log in, so its icon is in the menu bar from the start.", isOn: $startsAtLogin)
                RowDivider()
                SettingRow(
                    title: "Look for a newer version", detail: "Asks GitHub when this window opens, once a day at most, and tells you here. Nothing about you is sent.",
                    isOn: $settings.looksForUpdates
                )
            }
            CardSection("Input") {
                SettingRow(
                    title: "Clicks and scrolls in the background",
                    detail: "Agents click and scroll windows without your mouse. Off, they always use the real mouse, which waits until you're idle and brings the app to the front.",
                    isOn: $settings.backgroundRoute
                )
            }
            CardSection("On screen", note: "These change only what you see; agents can do the same things, and ⌃⌥⌘. still stops them.") {
                SettingRow(title: "Window outline", detail: "An orange ring and tab on the window an agent acts in.", isOn: $settings.windowOutline)
                RowDivider()
                SettingRow(title: "Also when agents read", detail: "Outline windows agents read or capture, too.", isOn: $settings.outlineReads)
                    .disabled(!settings.windowOutline).opacity(settings.windowOutline ? 1 : 0.5)
                RowDivider()
                SettingRow(
                    title: "Driving panel and click ripple", detail: "“Agent is driving” with Pause and Stop, and a ripple where it clicks.", isOn: $settings.drivingPanel
                )
            }
        }
        .onChange(of: startsAtLogin) { _, on in
            guard on != LoginItem.isEnabled else { return }
            do { try LoginItem.setEnabled(on) } catch { startsAtLogin = LoginItem.isEnabled }
        }
    }
}
