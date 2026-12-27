import AppKit
import HarnessCore
import HarnessHelperCore
import HarnessProtocol
import SwiftUI

/// The agents at work, one card each, and those that are stopped.
struct SessionList: View {
    var activity: ActivityCenter
    var thumbnails: WindowThumbnails

    @ViewBuilder var body: some View {
        let idleStopped = activity.stoppedAgents
            .filter { key, _ in !activity.sessions.contains { $0.agentKey == key } }
            .sorted { $0.value < $1.value }
        if activity.sessions.isEmpty && idleStopped.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("No agent is working right now").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                Text("Agents connect through the \(HarnessProduct.commandName) command. Their sessions show up here as they work.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
        }
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 8) {
                ForEach(activity.sessions) { session in
                    SessionCard(
                        session: session,
                        thumbnail: session.lastWindowID.flatMap { thumbnails.images[$0] },
                        stopped: activity.isStopped(session.agentKey),
                        now: context.date,
                        siblings: activity.sessionCount(of: session.kindKey) - 1,
                        toggle: {
                            if activity.isStopped(session.agentKey) {
                                activity.resume(key: session.agentKey)
                            } else {
                                activity.stop(key: session.agentKey, name: activity.fullName(of: session))
                            }
                        },
                        stopAll: { activity.stopSessions(of: session.kindKey) }
                    )
                }
            }
        }
        ForEach(idleStopped, id: \.key) { key, name in
            HStack {
                Dot(color: Theme.accent)
                Text("\(name) is stopped").foregroundStyle(Theme.textPrimary)
                Spacer()
                Button("Resume") { activity.resume(key: key) }.buttonStyle(.tower(.outline))
            }
            .font(.system(size: 13))
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
        }
    }
}

/// The last steps agents took: when, who and what.
struct RecentSteps: View {
    var activity: ActivityCenter
    var most: Int

    @ViewBuilder var body: some View {
        if activity.recent.isEmpty {
            Text("Nothing yet").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
        } else {
            let rows = Array(activity.recent.prefix(most))
            let names = rows.map(recentName)
            let nameWidth: CGFloat = names.contains { $0.contains(" · ") } ? 164 : 88
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
                ForEach(Array(zip(rows, names)), id: \.0.id) { entry, name in
                    GridRow {
                        Text(entry.date, format: .dateTime.hour().minute())
                            .monospacedDigit()
                            .foregroundStyle(Theme.textMuted)
                            .frame(width: 40, alignment: .leading)
                        Text(name)
                            .foregroundStyle(Theme.textSecondary).lineLimit(1).truncationMode(.middle)
                            .frame(width: nameWidth, alignment: .leading)
                        Text(entry.shortSummary)
                            .foregroundStyle(entry.failed ? Theme.accentText : Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
            .font(.system(size: 12))
        }
    }

    /// "Claude Code", or "Claude Code · macos-harness" while another session of the agent is active.
    private func recentName(_ entry: ActivityEntry) -> String {
        activity.label(agentKey: entry.agentKey, agentName: entry.agentName, instance: entry.instance)
    }
}

/// Stops every agent, or lets them go on.
struct StopAllButton: View {
    var activity: ActivityCenter

    @ViewBuilder var body: some View {
        if activity.allStopped {
            Button { activity.resumeAll() } label: { Text("Resume all agents").frame(maxWidth: .infinity) }
                .buttonStyle(.tower(.primary, height: 36))
        } else {
            Button { activity.stopAll() } label: {
                HStack(spacing: 10) {
                    Text("Stop all agents")
                    Text("⌃⌥⌘.").fontWeight(.medium).opacity(0.85)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.tower(.accent, height: 36))
        }
    }
}

private struct SessionCard: View {
    var session: AgentSession
    var thumbnail: NSImage?
    var stopped: Bool
    var now: Date
    /// How many other sessions of the same agent are active.
    var siblings: Int
    var toggle: () -> Void
    var stopAll: () -> Void

    /// Whether the agent acted in the last 10 seconds and isn't stopped.
    private var live: Bool { now.timeIntervalSince(session.lastActivity) < 10 && !stopped }

    var body: some View {
        HStack(spacing: 12) {
            preview
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(session.agentName).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    if let detail = nameDetail {
                        Text(detail).font(.system(size: namedApart ? 12 : 13)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                }
                Text(stopped ? "stopped by you" : session.last.shortSummary)
                    .foregroundStyle(stopped ? Theme.accentText : Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 6) {
                    if live {
                        Dot(color: Theme.accent, size: 6)
                    }
                    Text(metaLine).lineLimit(1)
                }
                .font(.system(size: 12))
                .foregroundStyle(Theme.textMuted)
            }
            .font(.system(size: 13))
            Spacer(minLength: 0)
            Button(stopped ? "Resume" : "Stop", action: toggle)
                .buttonStyle(.tower(.outline))
                .contextMenu {
                    if siblings > 0 {
                        Button("Stop All \(session.agentName) Sessions", action: stopAll)
                    }
                }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
    }

    /// Whether other sessions of the same agent are active and this one has a name to tell it
    /// apart, such as its folder.
    private var namedApart: Bool { siblings > 0 && !(session.instance ?? "").isEmpty }

    /// Beside the agent's name: the session's folder while other sessions of the agent are
    /// active, else the app it works in.
    private var nameDetail: String? {
        namedApart ? session.instance : session.lastApp.map { "in \($0)" }
    }

    /// "now · step 4 · 00:31", or "now · step 4 · TextEdit" when the app gave way to the folder.
    private var metaLine: String {
        let last = namedApart ? (session.lastApp ?? elapsedText(since: session.startedAt, now: now)) : elapsedText(since: session.startedAt, now: now)
        return [sessionAge(of: session.lastActivity, now: now, live: live), "step \(session.steps)", last].joined(separator: " · ")
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.inset)
            if let thumbnail {
                Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit).padding(3)
            } else {
                Image(systemName: "macwindow").font(.system(size: 20)).foregroundStyle(Theme.textMuted)
            }
        }
        .frame(width: 84, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(live ? Theme.accent : Theme.border, lineWidth: live ? 2 : 1)
        )
    }
}

/// How long ago an agent last acted: "now" while it's live, else "38 s ago" or "4 min ago".
func sessionAge(of last: Date, now: Date, live: Bool) -> String {
    if live { return "now" }
    let seconds = max(0, Int(now.timeIntervalSince(last)))
    return seconds < 60 ? "\(seconds) s ago" : "\(seconds / 60) min ago"
}
