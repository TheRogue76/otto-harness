import AVFoundation
import HarnessClient
import HarnessCore
import HarnessHelperCore
import HarnessProtocol
import Observation
import SwiftUI

/// A list of made-up trails that moves when the user says so, since Otto doesn't act in its own
/// windows.
@MainActor
@Observable
final class PracticePage {
    static let trails: [(name: String, length: String)] = [
        ("Heron Pass", "6.1 km"), ("Copper Gorge", "11.4 km"), ("Lantern Ridge", "8.7 km"), ("Otter Falls", "3.2 km"), ("Juniper Loop", "14.9 km"),
        ("Granite Stair", "5.5 km"), ("Willow Bend", "7.8 km"), ("Marmot Saddle", "9.6 km"), ("Cinder Flats", "4.3 km"), ("Aspen Traverse", "12.2 km"),
        ("Kestrel Point", "2.9 km"), ("Silver Creek", "10.1 km"), ("Badger Hollow", "6.8 km"), ("Thistle Climb", "8.1 km"), ("Quarry Steps", "3.7 km"),
        ("Osprey Lake", "13.5 km"), ("Fern Tunnel", "5.0 km"), ("Slate Crossing", "9.2 km"), ("Wren Valley", "7.1 km"), ("Harbor View", "4.6 km"),
    ]

    /// The first trail that shows.
    private(set) var top = 0
    /// Whether it has moved.
    private(set) var hasMoved = false

    /// Does a scroll up or down; anything else isn't for this page.
    func run(_ request: SpokenRequest) -> TalkSession.Outcome {
        for line in request.lines {
            let words = line.split(separator: " ")
            guard words.count >= 2, words[0] == "scroll", ["up", "down"].contains(words[1]) else {
                return .init(succeeded: false, reply: "This page only scrolls. Say “scroll down” or “scroll up”.")
            }
            let rows = words.count > 2 ? max(1, (Int(words[2]) ?? 300) / 100) : 4
            top = min(max(top + (words[1] == "down" ? rows : -rows), 0), Self.trails.count - 8)
            hasMoved = true
        }
        return .init(succeeded: true, reply: "")
    }
}

/// The setup for talking: the voice on a practice page, the AI, the keys, and requests to try. Each
/// step can be left, and what was chosen until then stays.
struct TalkSetupView: View {
    var models: WindowModels
    var step: TalkSetupStep

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            switch step {
            case .voice: VoiceStep(models: models, go: go)
            case .thinker: ThinkerStep(models: models, go: go)
            case .shortcut: ShortcutStep(models: models, go: go)
            case .tryIt: TryStep(models: models, go: go)
            }
        }
        .padding(.horizontal, 40).padding(.top, 40).padding(.bottom, 28)
    }

    private var header: some View {
        HStack {
            HStack(spacing: 10) {
                AppMark(size: 28)
                Text("Talk to Otto").font(.system(size: 15, weight: .semibold))
            }
            .frame(width: 160, alignment: .leading)
            Spacer()
            HStack(spacing: 18) {
                ForEach(TalkSetupStep.allCases, id: \.self) { each in
                    Text(each.rawValue < step.rawValue ? "✓ \(each.title)" : "\(each.rawValue + 1) \(each.title)")
                        .fontWeight(each == step ? .semibold : .regular)
                        .foregroundStyle(each == step ? Theme.textPrimary : each.rawValue < step.rawValue ? Theme.successText : Theme.textMuted)
                }
            }
            .font(.system(size: 13))
            Spacer()
            Button(step == .tryIt ? "" : "Not now") { go(nil) }
                .buttonStyle(.plain).foregroundStyle(Theme.textSecondary).frame(width: 160, alignment: .trailing).disabled(step == .tryIt)
        }
    }

    /// Shows another step, or the page for talking once the setup is left.
    private func go(_ step: TalkSetupStep?) {
        models.navigation.setup = step
        if step == nil { models.navigation.page = models.settings.talkBar ? .talk : .home }
    }
}

/// A step's heading and the line under it.
private struct StepTitle: View {
    var title: String
    var detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 36, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(detail).font(.system(size: 16)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Back and on, at the bottom of a step.
private struct StepButtons: View {
    var step: TalkSetupStep
    var on: String
    var go: (TalkSetupStep?) -> Void
    var isReady = true
    var before: () -> Void = {}

    var body: some View {
        HStack(spacing: 18) {
            Spacer()
            if let previous = step.previous {
                Button("Back") { go(previous) }.buttonStyle(.plain).foregroundStyle(Theme.textSecondary)
            }
            Button(on) {
                before()
                go(step.next)
            }
            .buttonStyle(.tower(.primary, height: 40)).keyboardShortcut(.defaultAction).disabled(!isReady).opacity(isReady ? 1 : 0.4)
        }
    }
}

/// Saying “scroll down” to a page that moves, with no AI and no account.
private struct VoiceStep: View {
    var models: WindowModels
    var go: (TalkSetupStep?) -> Void
    @State private var practice = PracticePage()
    @State private var hears = SpeechInput.isOffered && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    @State private var isAsking = false
    @State private var problem: String?

    var body: some View {
        HStack(alignment: .top, spacing: 44) {
            VStack(alignment: .leading, spacing: 0) {
                StepTitle(
                    title: practice.hasMoved ? "That's it" : hears ? "Say “Scroll down”" : "Try it",
                    detail: hears ? "Hold \(models.settings.talkShortcut.display) and say it. The page on the right moves as you speak." : "Type “scroll down” on the right and press Return. The page moves."
                )
                VStack(alignment: .leading, spacing: 12) {
                    point(SpeechInput.isOffered ? "Your voice becomes text on this Mac. Nothing is sent anywhere." : "Speaking needs macOS 26. Typing works here.")
                    point("Commands like this one need no AI and no account.")
                }
                .padding(.top, 26)
                if SpeechInput.isOffered, !hears {
                    Button(isAsking ? "Getting ready…" : "Use my microphone", action: ask).buttonStyle(.tower(.outline, height: 38)).disabled(isAsking).padding(.top, 26)
                }
                if let problem { Text(problem).font(.system(size: 13)).foregroundStyle(Theme.accentText).fixedSize(horizontal: false, vertical: true).padding(.top, 12) }
                Spacer(minLength: 20)
                StepButtons(step: .voice, on: "Continue", go: go) {
                    models.settings.talkBar = true
                    models.settings.talkVoice = hears
                }
            }
            .frame(width: 400)
            page
        }
        .padding(.top, 34)
        .onAppear {
            models.talk.practice = practice
            if hears { SpeechInput.warmUp() }
        }
        .onDisappear { models.talk.practice = nil }
    }

    private func point(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Dot(color: Theme.success, size: 9)
            Text(text).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func ask() {
        isAsking = true
        Task {
            problem = await SpeechInput.getReady()
            (isAsking, hears) = (false, problem == nil)
        }
    }

    private var page: some View {
        VStack(spacing: 16) {
            TalkBarView(model: models.talk.model, settings: models.settings)
            VStack(alignment: .leading, spacing: 10) {
                Text("Trails · practice page").font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                GeometryReader { room in
                    VStack(spacing: 10) {
                        ForEach(PracticePage.trails, id: \.name) { trail in
                            HStack {
                                Text(trail.name)
                                Spacer()
                                Text(trail.length).foregroundStyle(Theme.textSecondary)
                            }
                            .padding(.horizontal, 14).frame(height: 42)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.control))
                        }
                    }
                    .offset(y: -CGFloat(practice.top) * 52)
                    .animation(.easeInOut(duration: 0.35), value: practice.top)
                    .frame(width: room.size.width, height: room.size.height, alignment: .top)
                    .clipped()
                }
            }
            .padding(.horizontal, 18).padding(.top, 16)
            .background(UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12, style: .continuous).fill(Theme.card))
        }
        .padding(.horizontal, 22).padding(.top, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.inset))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Choosing what works out the requests that aren't a simple command.
private struct ThinkerStep: View {
    /// What can be picked.
    private enum Choice { case agent, company, local, none }

    var models: WindowModels
    var go: (TalkSetupStep?) -> Void
    @State private var choice = Choice.none
    @State private var hasAgent = false
    @State private var hasModel = false

    private static let companies = [
        ("Anthropic", "https://api.anthropic.com/v1"), ("OpenAI", "https://api.openai.com/v1"),
        ("Google", "https://generativelanguage.googleapis.com/v1beta/openai"), ("OpenRouter", "https://openrouter.ai/api/v1"),
    ]
    private static let servers = [("Ollama", "http://localhost:11434/v1"), ("LM Studio", "http://localhost:1234/v1")]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepTitle(title: "Who does the thinking?", detail: "Only for requests that aren’t a simple command. You can switch any time.")
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 16) {
                    agent
                    VStack(spacing: 12) {
                        card(.company, "An API key", "Anthropic, OpenAI, Google or OpenRouter. You pay that company.", places: Self.companies)
                        card(.local, "A model on this Mac", "Ollama, LM Studio or your own server. Nothing leaves your computer.", places: Self.servers)
                        card(.none, "No AI", "Otto runs the commands it knows and nothing else.")
                    }
                    .frame(width: 440)
                }
                .padding(2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .padding(.top, 22)
            HStack(alignment: .center, spacing: 24) {
                Text(note).font(.system(size: 13)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                StepButtons(step: .thinker, on: button, go: go, isReady: isReady) {
                    models.settings.talkThinker = switch choice {
                    case .agent: .claudeCode
                    case .company, .local: .model
                    case .none: .none
                    }
                }
                .fixedSize()
            }
        }
        .padding(.top, 30)
        .onAppear {
            hasAgent = CodingAgentThinker.find() != nil
            let address = models.settings.talkModel.address
            hasModel = !address.isEmpty
            choice = switch models.settings.talkThinker {
            case .claudeCode: .agent
            case .model: address.contains("localhost") || address.contains("127.0.0.1") ? .local : .company
            case .none: hasAgent ? .agent : .none
            }
        }
    }

    private var button: String {
        switch choice {
        case .agent: "Use Claude Code"
        case .company, .local: "Use this model"
        case .none: "Go on without"
        }
    }

    private var isReady: Bool {
        switch choice {
        case .agent: hasAgent
        case .company, .local: hasModel
        case .none: true
        }
    }

    private var note: String {
        switch choice {
        case .agent: "Claude Code gets your request, the names of your open apps and the text of the window you’re in."
        case .company: "The company gets your request, the names of your open apps and the text of the window you’re in. The key stays in your keychain."
        case .local: "The model gets your request, the names of your open apps and the text of the window you’re in."
        case .none: "Nothing leaves this Mac."
        }
    }

    private var agent: some View {
        Button { choice = .agent } label: {
            VStack(alignment: .leading, spacing: 8) {
                if hasAgent {
                    Text("Suggested").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.primaryText)
                        .padding(.horizontal, 12).frame(height: 26).background(Capsule().fill(Theme.primaryFill)).padding(.bottom, 8)
                }
                Text("Your coding agent").font(.system(size: 24, weight: .bold))
                Text("It uses the plan you already pay for. No API bill.").font(.system(size: 15)).foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 20)
                HStack {
                    Text("Claude Code").fontWeight(.semibold)
                    Spacer()
                    Text(hasAgent ? "✓ Found on this Mac" : "Not on this Mac").foregroundStyle(hasAgent ? Theme.successText : Theme.textMuted)
                }
                .padding(.horizontal, 14).frame(height: 44).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.inset))
            }
            .padding(24)
            .frame(maxWidth: .infinity, minHeight: 300, maxHeight: 300, alignment: .leading)
            .background(outline(.agent))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(choice == .agent ? .isSelected : [])
    }

    private func card(_ kind: Choice, _ title: String, _ detail: String, places: [(name: String, address: String)] = []) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { choice = kind } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(size: 17, weight: .semibold))
                    Text(detail).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(choice == kind ? .isSelected : [])
            if choice == kind, !places.isEmpty { ModelFields(settings: models.settings, places: places) { hasModel = true } }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .background(outline(kind))
    }

    private func outline(_ kind: Choice) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(choice == kind ? Theme.textPrimary : Theme.border, lineWidth: choice == kind ? 2 : 1))
    }
}

/// Picking the keys.
private struct ShortcutStep: View {
    var models: WindowModels
    var go: (TalkSetupStep?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepTitle(title: "Which keys?", detail: "Hold them to speak. Press them once to type.")
            ShortcutRow(settings: models.settings, talk: models.talk).padding(.top, 30)
            Text(models.settings.talkShortcut.display)
                .font(.system(size: 64, weight: .semibold)).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.inset)).padding(.vertical, 30).accessibilityHidden(true)
            StepButtons(step: .shortcut, on: "Continue", go: go)
        }
        .padding(.top, 30)
    }
}

/// A few requests to try, by voice or with a click.
private struct TryStep: View {
    var models: WindowModels
    var go: (TalkSetupStep?) -> Void

    private var requests: [(said: String, what: String)] {
        let known = [("Open Safari", "No AI"), ("Open Safari and go to example.com", "No AI")]
        return models.settings.talkThinker == .none ? known : known + [("Open Maps and find a coffee place in Cupertino", "Your AI works this one out")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepTitle(title: "Try one", detail: models.settings.talkVoice ? "Hold \(models.settings.talkShortcut.display) and say it, or click it." : "Press \(models.settings.talkShortcut.display) and type it, or click it.")
            VStack(spacing: 12) {
                ForEach(requests, id: \.said) { request in
                    Button { models.talk.ask(request.said) } label: {
                        HStack {
                            Text("“\(request.said)”").font(.system(size: 18, weight: .semibold))
                            Spacer()
                            Text(request.what).foregroundStyle(Theme.textMuted)
                        }
                        .padding(.horizontal, 22).frame(height: 68)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 30)
            Spacer(minLength: 20)
            HStack {
                Text("Otto asks nothing before it acts unless you turn that on under Rules.").font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                StepButtons(step: .tryIt, on: "Done", go: go)
            }
        }
        .padding(.top, 30)
    }
}
