import HarnessCore
import HarnessHelperCore
import HarnessMac
import HarnessProtocol
import SwiftUI

/// Things the panel asks the app to do.
struct TowerActions {
    var openWindow: (WindowPage) -> Void
    var openSetup: () -> Void
    var editPolicy: () -> Void
    var showJournal: () -> Void
    var restart: () -> Void
    var quit: () -> Void
}

/// The menu bar panel: who's driving what, permissions, recent activity, and the big stop button.
/// While a pairing request waits, it shows that instead. It scrolls when the
/// screen is too short for it.
struct ControlTowerView: View {
    var activity: ActivityCenter
    var pairing: PairingCoordinator
    var permissions: PermissionsModel
    var thumbnails: WindowThumbnails
    var title: String
    var actions: TowerActions

    var body: some View {
        ScrollView(.vertical) {
            Group {
                if let request = pairing.pending.first {
                    PairingView(request: request, othersWaiting: pairing.pending.count - 1) { decision in
                        pairing.resolve(request.id, decision)
                    }
                } else {
                    dashboard
                }
            }
            .padding(16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 400)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var dashboard: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            SessionList(activity: activity, thumbnails: thumbnails)
            turnsLine
            readiness
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "Recent")
                RecentSteps(activity: activity, most: 5)
            }
            .padding(.top, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(Theme.divider).frame(height: 1) }
            StopAllButton(activity: activity)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            AppMark()
            Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 8)
            statusPill
            settingsMenu
        }
        .frame(height: 28)
    }

    private var settingsMenu: some View {
        Menu {
            Button("Open \(title)") { actions.openWindow(.home) }
            Button("Settings…") { actions.openWindow(.settings) }
            Button("Set Up Permissions…", action: actions.openSetup)
            Divider()
            Button("Edit Policy…", action: actions.editPolicy)
            Button("Show Journal", action: actions.showJournal)
            Divider()
            Button("Restart Helper", action: actions.restart)
            Button("Quit \(title)", action: actions.quit)
        } label: {
            IconButtonFace(systemName: "gearshape")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Settings")
        .help("Settings")
    }

    @ViewBuilder private var statusPill: some View {
        if activity.allStopped {
            pill("Stopped", accent: true)
        } else if !activity.sessions.isEmpty {
            pill("\(activity.sessions.count) driving", accent: true)
        } else {
            pill("Idle", accent: false)
        }
    }

    private func pill(_ text: String, accent: Bool) -> some View {
        HStack(spacing: 6) {
            if accent {
                Dot(color: Theme.accent, size: 6)
            }
            Text(text)
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(accent ? Theme.accentText : Theme.textSecondary)
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(Capsule().fill(accent ? Theme.accentTint : Theme.chip))
    }

    /// Who has the mouse and keyboard while other sessions wait for them.
    @ViewBuilder private var turnsLine: some View {
        if let holder = activity.turns.holder, !activity.turns.waiting.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "cursorarrow.rays").foregroundStyle(Theme.accentText)
                Text("\(holder) has the mouse and keyboard; \(activity.turns.waiting.joined(separator: ", ")) waiting")
                    .foregroundStyle(Theme.textSecondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 12))
        }
    }

    @ViewBuilder private var readiness: some View {
        HStack(spacing: 8) {
            if permissions.screenRecording && permissions.accessibility {
                Dot(color: Theme.success)
                Text("Screen Recording and Accessibility are on").foregroundStyle(Theme.textSecondary).lineLimit(1)
            } else {
                permissionChip("Screen Recording", granted: permissions.screenRecording)
                permissionChip("Accessibility", granted: permissions.accessibility)
            }
            Spacer(minLength: 8)
            Text(pairedText).foregroundStyle(Theme.textMuted).lineLimit(1)
        }
        .font(.system(size: 12))
    }

    private var pairedText: String {
        switch pairing.paired.count {
        case 0: "No agents paired"
        case 1: "1 agent paired"
        case let count: "\(count) agents paired"
        }
    }

    private func permissionChip(_ name: String, granted: Bool) -> some View {
        Button(action: actions.openSetup) {
            Chip {
                Dot(color: granted ? Theme.success : Theme.accent)
                Text(name)
            }
        }
        .buttonStyle(.plain)
        .help(granted ? "\(name) is granted" : "\(name) is missing; click to set it up")
    }
}
