import AppKit
import HarnessCore
import HarnessHelperCore
import HarnessProtocol
import Observation
import SwiftUI

/// What the window shows and changes.
struct WindowModels {
    var activity: ActivityCenter
    var pairing: PairingCoordinator
    var permissions: PermissionsModel
    var settings: HelperSettings
    var navigation: WindowNavigation
    var thumbnails: WindowThumbnails
    var policy: PolicyStore
    var journalDirectory: String
    var talk: TalkBarController
    var update: UpdateNotice
    var title: String
    var actions: TowerActions
}

/// The app's window: its pages beside a list of them, or the setup for talking.
struct MainWindowView: View {
    var models: WindowModels

    static let size = CGSize(width: 1040, height: 680)

    private var navigation: WindowNavigation { models.navigation }

    var body: some View {
        Group {
            if let step = navigation.setup {
                TalkSetupView(models: models, step: step)
            } else {
                HStack(spacing: 0) {
                    sidebar
                    ScrollView(.vertical) {
                        page.padding(.horizontal, 34).padding(.top, 34).padding(.bottom, 30).frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(Theme.textPrimary)
        .frame(minWidth: Self.size.width, minHeight: Self.size.height)
        .background(Theme.surface)
        .ignoresSafeArea()
    }

    @ViewBuilder private var page: some View {
        switch navigation.page {
        case .home: HomePage(models: models)
        case .agents: AgentsPage(models: models)
        case .talk: TalkPage(models: models)
        case .rules: RulesPage(models: models)
        case .journal: JournalPage(models: models)
        case .settings: SettingsPage(models: models)
        case .diagnosis: DiagnosisPage(diagnosis: models.talk.diagnosis, settings: models.settings)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                AppMark(size: 32)
                Text(models.title).font(.system(size: 18, weight: .semibold))
            }
            .padding(.horizontal, 4).padding(.top, 36).padding(.bottom, 14)
            ForEach(WindowPage.shown, id: \.self) { page in
                Button { navigation.page = page } label: {
                    HStack {
                        Text(page.title).fontWeight(page == navigation.page ? .semibold : .regular)
                            .foregroundStyle(page == navigation.page ? Theme.textPrimary : Theme.textSecondary)
                        Spacer(minLength: 4)
                        if page == .talk, !models.settings.talkBar {
                            Text("Not set up").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                        }
                    }
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(page == navigation.page ? Theme.control : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(page == navigation.page ? .isSelected : [])
            }
            Spacer(minLength: 12)
            StopAllButton(activity: models.activity)
        }
        .padding(.horizontal, 12).padding(.bottom, 16)
        .frame(width: 208)
        .background(Theme.inset)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.divider).frame(width: 1) }
    }
}

/// The app's window, which gives the app a place in the Dock while it is open.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private let models: WindowModels
    private var window: NSWindow?
    private var poll: Timer?

    init(models: WindowModels) {
        self.models = models
    }

    func show(_ page: WindowPage? = nil, setup: TalkSetupStep? = nil) {
        if let page { models.navigation.page = page }
        if page != nil || setup != nil { models.navigation.setup = setup }
        let window = window ?? make()
        self.window = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        models.update.look()
        refresh()
        poll?.invalidate()
        poll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func windowWillClose(_ notification: Notification) {
        poll?.invalidate()
        poll = nil
        models.navigation.setup = nil
        models.talk.practice = nil
        NSApp.setActivationPolicy(.accessory)
    }

    private func make() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: MainWindowView.size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.title = models.title
        window.contentView = NSHostingView(rootView: MainWindowView(models: models))
        window.contentMinSize = MainWindowView.size
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("main")
        return window
    }

    private func refresh() {
        guard window?.isVisible == true else { return }
        models.permissions.refresh()
        models.activity.refresh()
        let (activity, thumbnails) = (models.activity, models.thumbnails)
        Task { await thumbnails.refresh(for: activity.sessions) }
    }
}
