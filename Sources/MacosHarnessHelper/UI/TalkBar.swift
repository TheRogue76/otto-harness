import AppKit
import HarnessClient
import HarnessCore
import HarnessHelperCore
import HarnessMac
import HarnessProtocol
import Observation
import SwiftUI

/// The talk bar's panel: it takes the keyboard without bringing Otto to the front, so the app the
/// request is for stays there.
private final class TalkPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { onCancel?() }

    /// Drops the keys this process sent, which are an agent's real input and not the user's.
    override func sendEvent(_ event: NSEvent) {
        if [.keyDown, .keyUp].contains(event.type), event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) { return }
        super.sendEvent(event)
    }
}

/// The practice page that requests go to, while the setup shows one.
@MainActor
final class Practising {
    var page: PracticePage?
}

/// Opens the talk bar with its shortcut while the user has it turned on, and closes it when what was
/// asked is done.
@MainActor
final class TalkBarController {
    private let settings: HelperSettings
    let model: TalkModel
    private let session: TalkSession
    private let queue = DispatchQueue(label: "otto.talk", qos: .userInitiated)
    private let panel: TalkPanel
    private let hosting: NSHostingView<TalkBarView>
    private let place = CardPlace()
    private var shortcut: (keys: TalkShortcut, hotkey: Hotkey)?
    private let practising: Practising
    private var closing: Task<Void, Never>?
    /// What a tester's Mac did each time the keys were held.
    let diagnosis = Diagnosis()
    private var press: (begun: ContinuousClock.Instant, kept: Diagnosis.Press)?
    private var speech: (any Listening)?
    private var holding: Task<Void, Never>?

    /// How long the shortcut is held before it means speaking and not a press.
    private static let hold: Duration = .milliseconds(250)

    /// How long the bar stays once a request is done.
    private static let lingers: Duration = .seconds(1.6)

    init(settings: HelperSettings, socketPath: String, variant: HarnessVariant) {
        self.settings = settings
        let session = TalkSession(socketPath: socketPath, variant: variant, apps: { InstalledApps.shared.all })
        self.session = session
        let queue = queue
        let practising = Practising()
        self.practising = practising
        model = TalkModel { request, app, isCancelled in
            if let page = await practising.page { return await page.run(request) }
            return await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: session.run(request, app: app, isCancelled: isCancelled)) }
            }
        }
        model.apps = { await InstalledApps.shared.known() }
        model.hasCards = true
        model.front = { practising.page == nil ? Self.appInFront() : (nil, nil) }
        model.ended = { [diagnosis] in diagnosis.add(Diagnosis.Request(heard: $0.words, steps: $0.steps, told: $0.outcome)) }
        InstalledApps.shared.refresh()
        hosting = NSHostingView(rootView: TalkBarView(model: model, settings: settings, place: place))
        panel = TalkPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.contentView = hosting
        panel.title = "Ask \(HarnessProduct.displayName)"
        panel.onCancel = { [weak self] in self?.close() }
        watchSettings()
        watchThinker()
        watchPhase()
    }

    /// The page the shortcut and requests are for while the user practises, in place of the app in
    /// front; the bar itself then stays closed.
    var practice: PracticePage? {
        get { practising.page }
        set {
            guard newValue !== practising.page else { return }
            close()
            practising.page = newValue
            setShortcut()
            chooseThinker()
            if newValue != nil { openForPractice() }
        }
    }

    private func openForPractice() {
        model.open(app: "practice", named: "the practice page")
    }

    /// Opens the bar with `request` and does it, as if the user had typed it.
    func ask(_ request: String) {
        if !panel.isVisible { toggle() }
        model.text = request
        model.submit()
    }

    private func watchThinker() {
        withObservationTracking {
            _ = (settings.talkBar, settings.talkThinker, settings.talkModel, settings.talkToolModel)
            chooseThinker()
        } onChange: { [weak self] in
            Task { @MainActor in self?.watchThinker() }
        }
    }

    /// Sets up what the user picked to work out the requests Otto doesn't know.
    private func chooseThinker() {
        guard settings.talkBar, practice == nil, let thinker = Self.thinker(for: settings) else {
            session.use(nil)
            model.thinking = nil
            return
        }
        session.use(thinker)
        let (session, queue) = (session, queue)
        model.thinking = (thinker.name, { request, step, isCancelled in
            await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: session.think(request, step: step, isCancelled: isCancelled)) }
            }
        }, { session.cancelThinking() })
    }

    /// The thinker the settings ask for; nil for none, or for one that isn't there or isn't set up.
    private static func thinker(for settings: HelperSettings) -> (any Thinker)? {
        let folder = URL(fileURLWithPath: HarnessPaths.homeDirectory).appendingPathComponent("Library/Application Support/otto/talk", isDirectory: true)
        switch settings.talkThinker {
        case .none: return nil
        case .openCode: return OpenCodeThinker.find().map { OpenCodeThinker(program: $0, model: settings.talkToolModel, directory: folder) }
        case .codex: return CodexThinker.find().map { CodexThinker(program: $0, model: settings.talkToolModel, directory: folder) }
        case .claudeCode:
            return CodingAgentThinker.find().map { CodingAgentThinker(program: $0, model: "haiku", directory: folder) }
        case .model:
            let (address, name) = settings.talkModel
            return try? ModelThinker(address: address, key: KeyStore.key(for: address), model: name)
        }
    }

    /// Stops the request that is running.
    func stop() { model.stop() }

    /// Asks `request` in the bar for the test app in front, for checking the bar; says why when it
    /// can't.
    func demonstrate(_ request: String) -> String {
        let front = NSWorkspace.shared.frontmostApplication
        guard ["Harness Fixture", "Safari"].contains(front?.localizedName) || front?.processIdentifier == getpid() else { return "the bar is only tried in Harness Fixture, which isn't in front" }
        let named = SpokenRequest.understood(request)?.app
        let asksWhich = named.map { KnownApp.matching($0, in: InstalledApps.shared.all).count > 1 } ?? false
        guard named == nil || named == "Safari" || asksWhich else { return "the bar is only tried in Harness Fixture and Safari; that request names another app" }
        if !panel.isVisible { toggle() }
        model.text = request
        model.submit()
        return "asked “\(request)” from \(front?.localizedName ?? "?")"
    }

    private func watchSettings() {
        withObservationTracking {
            setShortcut()
            if settings.talkBar, settings.talkVoice { SpeechInput.warmUp() }
            _ = settings.talkAlways
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if !(self.settings.talkBar && self.settings.talkVoice && self.settings.talkAlways) { self.stopAlways() }
                self.watchSettings()
            }
        }
    }

    private func setShortcut() {
        let keys = settings.talkBar || practice != nil ? settings.talkShortcut : nil
        guard keys != shortcut?.keys else { return }
        shortcut?.hotkey.remove()
        shortcut = keys.map { ($0, Hotkey(.talk($0), released: { [weak self] in self?.letGo() }) { [weak self] in self?.pressed() }) }
        if keys == nil { close() }
    }

    /// Whether another app has the shortcut, so it doesn't reach this one.
    var isShortcutTaken: Bool { shortcut?.hotkey.isRegistered == false }

    /// Opens the bar or closes it, and when the user speaks to it starts listening, which holding
    /// the shortcut goes on with, also while a request is being done.
    private func pressed() {
        RealInput.shortcutIsHeld.withLock { $0 = true }
        if settings.talkVoice, practice == nil, !model.isWorking, SpeechFiles.isOffered, !SpeechFiles.shared.isReady { return askForSpeechModel() }
        if model.isAlwaysListening || settings.talkVoice && settings.talkAlways && practice == nil && SpeechInput.isOffered { return toggleAlways() }
        guard settings.talkVoice || practice != nil, let speech = SpeechInput.make() else { return toggle() }
        let wasOpen = panel.isVisible && panel.isKeyWindow
        comesForward = model.isWorking && !wasOpen
        if !wasOpen, !comesForward {
            if panel.isVisible, case .choosing = model.phase { panel.makeKeyAndOrderFront(nil) } else { toggle() }
        }
        self.speech = speech
        SpeechInput.expectNames()
        isHeld = false
        press = (ContinuousClock.now, Diagnosis.Press(at: Date()))
        DispatchQueue.main.async { [weak self] in self?.time { $0.barShown = $1 } }
        speech.start(from: .microphone(settings.talkMicrophone)) { [weak self] in self?.heard($0) }
        holding = Task { [weak self] in
            try? await Task.sleep(for: Self.hold)
            guard !Task.isCancelled, let self else { return }
            self.isHeld = true
            self.model.listen()
            if MicrophoneDevice.wanted(self.settings.talkMicrophone)?.kind == "bluetooth", !Self.hears(speech.state) { self.model.awaitSound(from: .headset) }
            self.awaiting = Task { [weak self] in await self?.awaitSound(from: { speech.state }, while: { self?.speech === speech }) }
            await self.watchForSilence(speech)
        }
        closesOnPress = wasOpen
    }

    /// Opens the bar for typing, and says what speaking still needs.
    private func askForSpeechModel() {
        toggle()
        guard panel.isVisible else { return }
        model.listen()
        let isComing = if case .getting = SpeechFiles.shared.standing { true } else { false }
        model.stopListening(because: isComing
            ? "The speech model is still being downloaded. You can type until then."
            : "To hear you, \(HarnessProduct.displayName) needs its speech model once: open \(HarnessProduct.displayName), go to Talk and press Download. You can type until then.")
    }

    /// Starts listening to one request after another, or stops it.
    private func toggleAlways() { model.isAlwaysListening ? stopAlways() : startAlways() }

    private func startAlways(playing recording: URL? = nil) {
        guard SpeechFiles.shared.isReady, !model.isWorking else { return }
        closing?.cancel()
        place.isAlone = false
        let front = Self.appInFront()
        model.open(app: front.app, named: front.name)
        model.listenAlways()
        guard model.isAlwaysListening else { return }
        let id = settings.talkMicrophone
        SpeechInput.expectNames()
        let listener = AlwaysListener { [weak self] in self?.heard($0) } paused: { [weak self] in
            self?.settling?.cancel()
            self?.model.submit(heard: $0)
        }
        if let recording { listener.start(playing: recording) } else { listener.start(microphone: id) }
        always = (listener, { listener.stop() })
        if recording == nil, MicrophoneDevice.wanted(id)?.kind == "bluetooth" { model.awaitSound(from: .headset) }
        awaiting = Task { [weak self] in
            await self?.awaitSound(from: { listener.state }, while: { self?.model.isAlwaysListening == true })
            try? await Task.sleep(for: Self.silence)
            guard !Task.isCancelled, let state = listener.state, state.pieces == 0 else { return }
            self?.stopAlways(because: SpeechProblem.noSound(from: state.device).localizedDescription)
        }
        escape = [
            NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == Self.escapeKey { Task { @MainActor in self?.escaped() } }
            },
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == Self.escapeKey { self?.escaped() }
                return event
            },
        ].compactMap { $0 }
        layout()
        panel.orderFrontRegardless()
        InstalledApps.shared.refresh()
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.prepare() }
    }

    /// Stops what is being done, or the listening when nothing is.
    private func escaped() { model.isWorking ? model.stop() : stopAlways() }

    /// Stops listening to one request after another, and says why when there is a reason.
    private func stopAlways(because reason: String? = nil) {
        guard model.isAlwaysListening else { return }
        escape.forEach(NSEvent.removeMonitor)
        escape = []
        awaiting?.cancel()
        settling?.cancel()
        always?.stop()
        always = nil
        model.stopAlwaysListening(because: reason)
        place.isAlone = reason == nil
        if reason == nil, model.card == nil { panel.orderOut(nil) }
    }

    /// The process of the app in front and its name; nothing for Otto itself.
    private static func appInFront() -> (app: String?, name: String?) {
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() else { return (nil, nil) }
        return (String(front.processIdentifier), front.localizedName)
    }

    /// What listens to one request after another, and how it is stopped.
    private var always: (listener: Any, stop: () -> Void)?
    /// What watches for Escape while it listens, which still reaches the app in front.
    private var escape: [Any] = []
    private static let escapeKey: UInt16 = 53

    /// Notes a time of the press, in seconds from its start.
    private func time(_ note: (inout Diagnosis.Press, Double) -> Void) {
        guard let begun = press?.begun else { return }
        note(&press!.kept, (ContinuousClock.now - begun) / .seconds(1))
    }

    /// Tells the model when the microphone can hear: at the first sound that isn't pure silence, or once it has
    /// given nothing but that for a while, as some headsets do when nobody speaks. One that takes long to give
    /// any is said to be turned on meanwhile.
    private func awaitSound(from state: () -> Microphone.State?, while isWanted: () -> Bool) async {
        let begun = ContinuousClock.now
        var silentSince: ContinuousClock.Instant?
        while !Task.isCancelled, isWanted() {
            let now = ContinuousClock.now
            if Self.hears(state()) { return model.soundCame() }
            if let state = state(), state.pieces > 0 { silentSince = silentSince ?? now }
            if let silentSince, now - silentSince > Self.mostSilence { return model.soundCame() }
            if now - begun > Self.slowStart { model.awaitSound(from: .microphone) }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    /// Whether anything but pure silence has come.
    private static func hears(_ state: Microphone.State?) -> Bool { (state?.peak ?? 0) > 0 }

    /// How long a microphone may take before the bar says that it's being turned on.
    private static let slowStart: Duration = .milliseconds(700)
    /// How long pure silence counts as a microphone that isn't on yet.
    private static let mostSilence: Duration = .milliseconds(2_500)
    private var awaiting: Task<Void, Never>?

    /// Ends the listening when the microphone still gives nothing after all its starts.
    private func watchForSilence(_ speech: any Listening) async {
        try? await Task.sleep(for: Self.silence)
        guard !Task.isCancelled, self.speech === speech, let state = speech.state, state.pieces == 0 else { return }
        self.speech = nil
        finish(speech, gaveUp: true)
    }

    /// How long a microphone may give nothing while the user speaks.
    private static let silence: Duration = .seconds(5)

    /// Whether a short press should close the bar, which was open already, or bring it forward, since it was left
    /// where it is in case the user speaks to what is being done.
    private var closesOnPress = false
    private var comesForward = false
    /// Whether the shortcut has been held long enough to be speaking.
    private var isHeld = false
    private var settling: Task<Void, Never>?

    /// How long no word changes before the words so far are taken: they come in bursts, in which a word
    /// is spelled out a few letters at a time.
    private static let settles: Duration = .milliseconds(60)

    /// Takes the words heard so far once a burst of them has ended.
    private func heard(_ words: String) {
        time { $0.firstWord = $0.firstWord ?? $1 }
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: Self.settles)
            if !Task.isCancelled { self?.model.hear(words) }
        }
    }

    /// Ends what was said while the shortcut was held; after a short press only the bar stays.
    private func letGo() {
        RealInput.shortcutIsHeld.withLock { $0 = false }
        guard let speech else { return }
        self.speech = nil
        holding?.cancel()
        awaiting?.cancel()
        time { $0.heldFor = $1 }
        guard isHeld else {
            settling?.cancel()
            speech.cancel()
            if closesOnPress { close() } else if comesForward { toggle() }
            return
        }
        finish(speech)
    }

    /// Has the rest of what was said turned into words and takes it. A microphone that gave nothing by then was
    /// let go of too early, unless Otto `gaveUp` on it.
    private func finish(_ speech: any Listening, gaveUp: Bool = false) {
        Task { [weak self] in
            do {
                let all = try await speech.finish()
                self?.settling?.cancel()
                self?.model.submit(heard: all)
                self?.keepPress(speech, words: all.split(separator: " ").count)
            } catch {
                if !gaveUp, case .awaited = self?.model.sound { self?.model.submit(heard: "") }
                self?.model.stopListening(because: error.localizedDescription)
                self?.keepPress(speech, failure: error.localizedDescription)
            }
        }
    }

    /// Keeps the times of the press for a tester's report.
    private func keepPress(_ speech: any Listening, words: Int = 0, failure: String? = nil) {
        time { kept, now in (kept.ended, kept.words, kept.failure) = (now, words, failure) }
        guard var kept = press?.kept else { return }
        if let state = speech.state { (kept.microphone, kept.peak, kept.events) = (state.device, state.peak, state.events) }
        diagnosis.add(kept)
        press = nil
    }

    /// Plays a recording to the bar as if it were said, for checking it in the test app; says why
    /// when it can't.
    func demonstrate(recording path: String) -> String {
        guard practice != nil || NSWorkspace.shared.frontmostApplication?.localizedName == "Harness Fixture" else {
            return "the bar is only tried in Harness Fixture, which isn't in front"
        }
        guard let speech = SpeechInput.make() else { return "there is no speech model" }
        if !panel.isVisible { toggle() }
        model.listen()
        speech.start(from: .file(URL(fileURLWithPath: path))) { [weak self] in self?.heard($0) }
        finish(speech)
        return "playing \(path) to the bar"
    }

    /// Plays a recording of several requests to the bar as if it always listened, for checking it in the test app,
    /// and stops after `seconds`; says why when it can't.
    func demonstrateAlways(recording path: String, for seconds: Double) -> String {
        let front = NSWorkspace.shared.frontmostApplication
        guard front?.localizedName == "Harness Fixture" || front?.processIdentifier == getpid() else {
            return "the bar is only tried in Harness Fixture and Otto's own window, neither of which is in front"
        }
        startAlways(playing: URL(fileURLWithPath: path))
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            self?.stopAlways()
        }
        return "playing \(path) to the bar, which always listens for \(seconds) s"
    }

    private func toggle() {
        guard practice == nil else { return openForPractice() }
        guard !model.isAlwaysListening else { return panel.orderFrontRegardless() }
        if panel.isVisible, panel.isKeyWindow { return close() }
        closing?.cancel()
        place.isAlone = false
        let front = NSWorkspace.shared.frontmostApplication
        let isOwn = front?.processIdentifier == getpid()
        model.open(app: isOwn ? nil : front.map { String($0.processIdentifier) }, named: isOwn ? nil : front?.localizedName)
        layout()
        panel.makeKeyAndOrderFront(nil)
        InstalledApps.shared.refresh()
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.prepare() }
    }

    private func close() {
        stopAlways()
        model.closeCard()
        closing?.cancel()
        holding?.cancel()
        speech?.cancel()
        speech = nil
        model.stopListening()
        model.stop()
        panel.orderOut(nil)
    }

    private func watchPhase() {
        withObservationTracking {
            _ = (model.phase, model.steps, model.sound, model.tooEarly, model.card, model.told, model.isAlwaysListening)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.phaseChanged()
                self?.watchPhase()
            }
        }
    }

    /// Gives the keyboard back to the app while a request runs, takes it again when there is
    /// something to put right, and closes the bar once a request is done.
    private func phaseChanged() {
        guard panel.isVisible else { return }
        layout()
        if model.isAlwaysListening { return showAlways() }
        switch model.phase {
        case .waiting: break
        case .listening, .working, .thinking:
            closing?.cancel()
            guard panel.isKeyWindow else { return }
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        case .failed, .unknown, .choosing: panel.makeKeyAndOrderFront(nil)
        case .done, .answered:
            var lingers = Self.lingers
            if case .answered(let said) = model.phase { lingers += .milliseconds(60 * said.count) }
            closing?.cancel()
            closing = Task { [weak self] in
                try? await Task.sleep(for: lingers)
                while !Task.isCancelled, self?.speech != nil { try? await Task.sleep(for: Self.lingers) }
                if !Task.isCancelled, self?.model.card == nil { self?.panel.orderOut(nil) }
            }
        }
    }

    /// Keeps the bar in sight while it always listens, without ever taking the keyboard, and shows that it listens
    /// again a while after a request.
    private func showAlways() {
        panel.orderFrontRegardless()
        closing?.cancel()
        let told: String? = switch model.phase {
        case .done: ""
        case .answered(let said), .failed(let said), .unknown(let said): said
        default: nil
        }
        guard let told else { return }
        closing = Task { [weak self] in
            try? await Task.sleep(for: Self.lingers + .milliseconds(60 * told.count))
            if !Task.isCancelled { self?.model.rest() }
        }
    }

    /// Puts the bar at the top of the screen in use, in the middle.
    private func layout() {
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        guard let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.maxY - 12 - size.height, width: size.width, height: size.height), display: true)
    }
}

/// Whether the bar's window shows a longer answer and nothing else, once listening has been stopped.
@MainActor
@Observable
final class CardPlace {
    var isAlone = false
}

/// The bar: a field to ask in, the lines while they run, and what came of them.
struct TalkBarView: View {
    @Bindable var model: TalkModel
    var settings: HelperSettings
    var place = CardPlace()
    @FocusState private var isAsking: Bool

    private static let surface = Color(nsColor: NSColor(hex: 0x111111))
    private static let text = Color(nsColor: NSColor(hex: 0xF4F4F4))
    private static let quiet = Color(nsColor: NSColor(hex: 0xA3A3A3))
    private static let good = Color(nsColor: NSColor(hex: 0x81C784))
    private static let wrong = Color(nsColor: NSColor(hex: 0xFF8866))

    var body: some View {
        VStack(spacing: 8) {
            if !isInCard { bar }
            if let card = model.card { AnswerCard(card: card, hint: model.isAlwaysListening ? "Go on talking to ask more" : "\(settings.talkShortcut.display) to ask more", close: model.closeCard) }
        }
        .fixedSize()
    }

    /// Whether the card says all that the bar would.
    private var isInCard: Bool {
        guard model.card != nil, !model.isAlwaysListening else { return false }
        return if case .answered = model.phase { true } else { place.isAlone }
    }

    /// What the bar shows: the phase, but not a sentence that the card has too.
    private var shown: TalkModel.Phase {
        if let card = model.card, model.isAlwaysListening, model.phase == .answered(card.headline) { .listening("") } else { model.phase }
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch shown {
            case .waiting: field
            case .listening(let heard):
                HStack(spacing: 10) {
                    Image(systemName: "waveform").symbolEffect(.variableColor.iterative).accessibilityHidden(true)
                    Text(heard.isEmpty ? listeningPrompt : heard).lineLimit(1).truncationMode(.head)
                    Spacer(minLength: 8)
                    if model.isAlwaysListening { Text("\(settings.talkShortcut.display) to stop").font(.system(size: 12)).foregroundStyle(Self.quiet).lineLimit(1).fixedSize() }
                }
                .frame(height: 26)
                stepLines
            case .choosing(let apps):
                Text("Which one?").fontWeight(.semibold).padding(.top, 4)
                if let tooEarly = model.tooEarly { note(tooEarly.tooEarly) }
                ForEach(Array(apps.enumerated()), id: \.element) { index, app in
                    Button { model.choose(app) } label: {
                        HStack(spacing: 10) {
                            Text("\(index + 1)").foregroundStyle(Self.quiet).monospacedDigit()
                            Text(app.name).lineLimit(1)
                            Spacer(minLength: 8)
                        }
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.1)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                field
            case .working(let lines):
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).tint(Self.text)
                    Text(lines.joined(separator: ", ")).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    stopButton
                }
            case .thinking(let name):
                HStack(spacing: 10) {
                    Circle().fill(Theme.accent).frame(width: 9, height: 9)
                    Text(name).fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength: 8)
                    stopButton
                }
                stepLines
            case .answered(let said):
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "checkmark").foregroundStyle(Self.good).accessibilityLabel("Done")
                    Text(said.isEmpty ? "Done" : said).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 26)
            case .done(let lines, let seconds):
                HStack(spacing: 10) {
                    Image(systemName: "checkmark").foregroundStyle(Self.good).accessibilityLabel("Done")
                    Text(lines.joined(separator: ", ")).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(settings.dryRun ? "Dry run, nothing done" : "\(seconds.formatted(.number.precision(.fractionLength(1)))) s").font(.system(size: 12)).foregroundStyle(Self.quiet)
                }
                .frame(height: 26)
            case .failed(let why):
                field
                note(why)
            case .unknown:
                field
                note("\(HarnessProduct.displayName) doesn't know that one. It knows ones like \(SpokenRequest.examples.prefix(4).joined(separator: ", ")).")
            }
            if let told = model.told, model.phase != .answered(told) { Text(told).fixedSize(horizontal: false, vertical: true) }
        }
        .font(.system(size: 14))
        .foregroundStyle(Self.text)
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: 380)
        .background(RoundedRectangle(cornerRadius: 21, style: .continuous).fill(Self.surface))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(isThinking ? Theme.accent : Color.white.opacity(0.2)))
        .fixedSize()
    }

    /// The last of the steps done for the request.
    @ViewBuilder private var stepLines: some View {
        ForEach(Array(model.steps.suffix(4).enumerated()), id: \.offset) { _, line in
            Text(line).font(.system(size: 13)).foregroundStyle(Self.quiet).lineLimit(1).truncationMode(.middle)
        }
    }

    private var stopButton: some View {
        Button(action: model.stop) {
            RoundedRectangle(cornerRadius: 2).fill(Self.surface).frame(width: 9, height: 9)
                .frame(width: 26, height: 26).background(Circle().fill(Self.text))
        }
        .buttonStyle(.plain).accessibilityLabel("Stop")
    }

    private var isThinking: Bool {
        if case .thinking = model.phase { true } else { false }
    }

    /// What the bar says before any words have come.
    private var listeningPrompt: String {
        if model.isAlwaysListening, model.sound == .expected || model.sound == .arrived { return "Always listening" }
        return model.sound.prompt
    }

    /// Where the user types, which they can't while it always listens and the keyboard is their app's.
    @ViewBuilder private var field: some View {
        if !model.isAlwaysListening { typing }
    }

    private var typing: some View {
        HStack(spacing: 10) {
            Image(nsImage: Glyphs.statusItem()).accessibilityHidden(true)
            TextField(prompt, text: $model.text, prompt: Text(verbatim: ""))
                .textFieldStyle(.plain)
                .background(alignment: .leading) {
                    if model.text.isEmpty { Text(prompt).foregroundStyle(Self.quiet).lineLimit(1).accessibilityHidden(true) }
                }
                .focused($isAsking)
                .onSubmit(model.submit)
                .onAppear { isAsking = true }
        }
        .frame(height: 26)
    }

    private var prompt: String {
        if case .choosing = model.phase { return "Say or type which one" }
        return model.appName.map { "Ask \(HarnessProduct.displayName), in \($0)" } ?? "Ask \(HarnessProduct.displayName)"
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Self.wrong).fixedSize(horizontal: false, vertical: true).padding(.bottom, 4)
    }
}
