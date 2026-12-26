import AppKit
import HarnessClient
import HarnessHelperCore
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

/// Opens the talk bar with its shortcut while the user has it turned on, and closes it when what was
/// asked is done.
@MainActor
final class TalkBarController {
    private let settings: HelperSettings
    private let model: TalkModel
    private let panel: TalkPanel
    private let hosting: NSHostingView<TalkBarView>
    private var shortcut: Hotkey?
    private var closing: Task<Void, Never>?

    /// How long the bar stays once a request is done.
    private static let lingers: Duration = .seconds(1.6)

    init(settings: HelperSettings, socketPath: String, variant: HarnessVariant) {
        self.settings = settings
        let session = TalkSession(socketPath: socketPath, variant: variant)
        let queue = DispatchQueue(label: "otto.talk", qos: .userInitiated)
        model = TalkModel { request, app, isCancelled in
            await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: session.run(request, app: app, isCancelled: isCancelled)) }
            }
        }
        hosting = NSHostingView(rootView: TalkBarView(model: model))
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
        watchPhase()
    }

    /// Stops the request that is running.
    func stop() { model.stop() }

    /// Asks `request` in the bar for the test app in front, for checking the bar; says why when it
    /// can't.
    func demonstrate(_ request: String) -> String {
        let front = NSWorkspace.shared.frontmostApplication
        guard front?.localizedName == "Harness Fixture" else { return "the bar is only tried in Harness Fixture, which isn't in front" }
        guard SpokenRequest.understood(request)?.app == nil else { return "the bar is only tried in Harness Fixture; that request names an app" }
        if !panel.isVisible { toggle() }
        model.text = request
        model.submit()
        return "asked “\(request)” in Harness Fixture"
    }

    private func watchSettings() {
        withObservationTracking {
            setShortcut(on: settings.talkBar)
        } onChange: { [weak self] in
            Task { @MainActor in self?.watchSettings() }
        }
    }

    private func setShortcut(on: Bool) {
        guard on != (shortcut != nil) else { return }
        if on {
            shortcut = Hotkey(.talk) { [weak self] in self?.toggle() }
        } else {
            shortcut?.remove()
            shortcut = nil
            close()
        }
    }

    private func toggle() {
        if panel.isVisible, panel.isKeyWindow { return close() }
        closing?.cancel()
        let front = NSWorkspace.shared.frontmostApplication
        let isOwn = front?.processIdentifier == getpid()
        model.open(app: isOwn ? nil : front.map { String($0.processIdentifier) }, named: isOwn ? nil : front?.localizedName)
        layout()
        panel.makeKeyAndOrderFront(nil)
    }

    private func close() {
        closing?.cancel()
        model.stop()
        panel.orderOut(nil)
    }

    private func watchPhase() {
        withObservationTracking {
            _ = model.phase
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
        switch model.phase {
        case .waiting: break
        case .working:
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        case .failed, .unknown: panel.makeKeyAndOrderFront(nil)
        case .done:
            closing?.cancel()
            closing = Task { [weak self] in
                try? await Task.sleep(for: Self.lingers)
                if !Task.isCancelled { self?.panel.orderOut(nil) }
            }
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

/// The bar: a field to ask in, the lines while they run, and what came of them.
struct TalkBarView: View {
    @Bindable var model: TalkModel
    @FocusState private var isAsking: Bool

    private static let surface = Color(nsColor: NSColor(hex: 0x111111))
    private static let text = Color(nsColor: NSColor(hex: 0xF4F4F4))
    private static let quiet = Color(nsColor: NSColor(hex: 0xA3A3A3))
    private static let good = Color(nsColor: NSColor(hex: 0x81C784))
    private static let wrong = Color(nsColor: NSColor(hex: 0xFF8866))

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch model.phase {
            case .waiting: field
            case .working(let lines):
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).tint(Self.text).environment(\.colorScheme, .dark)
                    Text(lines.joined(separator: ", ")).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Button(action: model.stop) {
                        RoundedRectangle(cornerRadius: 2).fill(Self.surface).frame(width: 9, height: 9)
                            .frame(width: 26, height: 26).background(Circle().fill(Self.text))
                    }
                    .buttonStyle(.plain).accessibilityLabel("Stop")
                }
            case .done(let lines, let seconds):
                HStack(spacing: 10) {
                    Image(systemName: "checkmark").foregroundStyle(Self.good).accessibilityLabel("Done")
                    Text(lines.joined(separator: ", ")).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text("\(seconds.formatted(.number.precision(.fractionLength(1)))) s").font(.system(size: 12)).foregroundStyle(Self.quiet)
                }
                .frame(height: 26)
            case .failed(let why):
                field
                note(why)
            case .unknown:
                field
                note("\(HarnessProduct.displayName) doesn't know that one. It knows ones like \(SpokenRequest.examples.prefix(4).joined(separator: ", ")).")
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(Self.text)
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: 380)
        .background(RoundedRectangle(cornerRadius: 21, style: .continuous).fill(Self.surface))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(Color.white.opacity(0.2)))
        .fixedSize()
    }

    private var field: some View {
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
        model.appName.map { "Ask \(HarnessProduct.displayName), in \($0)" } ?? "Ask \(HarnessProduct.displayName)"
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Self.wrong).fixedSize(horizontal: false, vertical: true).padding(.bottom, 4)
    }
}
