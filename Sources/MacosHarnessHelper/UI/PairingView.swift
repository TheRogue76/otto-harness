import HarnessCore
import HarnessHelperCore
import HarnessMac
import SwiftUI

/// "New agent wants access": who it is, who signed it, what it can do, where it came from. For a
/// paired agent asking for live mode: who it is, what live mode changes and what it doesn't.
struct PairingView: View {
    var request: PairingCoordinator.Request
    var othersWaiting: Int
    var decide: (PairingCoordinator.Decision) -> Void

    private var caller: CallerIdentity { request.caller }

    @ViewBuilder var body: some View {
        switch request.kind {
        case .pairing: pairingCard
        case .live: liveCard
        }
    }

    private var pairingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("NEW AGENT WANTS ACCESS")

            HStack(spacing: 12) {
                Monogram(name: caller.displayName)
                VStack(alignment: .leading, spacing: 3) {
                    nameLine
                    signature
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Once allowed, it can").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                capability("eye", "See the windows it works in, one at a time")
                capability("list.bullet.rectangle", "Read buttons, text and menus")
                capability("cursorarrow.click", "Press, type and choose menu items")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))

            VStack(alignment: .leading, spacing: 6) {
                Text("Started from").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                startedFrom
            }

            buttons

            footer("Revoke any time from the gear menu. Pairing is a consent step; macOS permissions are the real lock.")
        }
    }

    private var liveCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("AGENT WANTS LIVE MODE")

            HStack(spacing: 12) {
                Monogram(name: caller.displayName)
                nameLine
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("In live mode it").font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                liveChange("paperplane", "Sends one short command at a time")
                liveChange("clock", "Gets each answer before the app has finished changing")
                liveChange("bolt", "Acts sooner and more often than through the usual tools")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))

            VStack(alignment: .leading, spacing: 6) {
                Text("Nothing extra is refused in live mode: it can still send any key and choose any menu item a paired agent may, including ones that delete.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Pairing, your policy file, Stop and the journal apply as before.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            buttons

            footer("Allow asks once for this agent; revoking its pairing takes it back.")
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(Theme.accentText)
    }

    private var nameLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(caller.displayName).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.textPrimary)
            if let folder = caller.folder {
                Text("in \(folder)").font(.system(size: 13)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button { decide(.deny) } label: { Text("Deny").padding(.horizontal, 6) }
                .buttonStyle(.tower(.outline, height: 34))
                .fixedSize()
            Button { decide(.session) } label: { Text("This session only").lineLimit(1) }
                .buttonStyle(.tower(.outline, height: 34))
                .fixedSize()
                .help("Allowed until \(caller.agentProcess?.name ?? "this agent") quits")
            Button { decide(.allow) } label: { Text("Allow").frame(maxWidth: .infinity) }
                .buttonStyle(.tower(.primary, height: 34))
                .keyboardShortcut(.defaultAction)
        }
        .padding(.top, 2)
    }

    /// The line under the buttons: how many requests wait after this one, else `otherwise`.
    private func footer(_ otherwise: String) -> some View {
        Text(othersWaiting > 0 ? "\(othersWaiting) more waiting after this one." : otherwise)
            .font(.system(size: 11))
            .foregroundStyle(Theme.textMuted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var signature: some View {
        let agent = caller.agentProcess
        if let team = agent?.teamIdentifier {
            label("checkmark.shield", Theme.success, "Signed by \(agent?.signer ?? "a developer") · team \(team)")
        } else if agent?.signer == "Apple" {
            label("checkmark.shield", Theme.success, "Signed by Apple")
        } else {
            label("exclamationmark.shield", Theme.accent, "Not signed by a developer; recognized by its path")
        }
    }

    private func label(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).foregroundStyle(Theme.textSecondary).lineLimit(1)
        }
        .font(.system(size: 12))
    }

    private func capability(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(Theme.textSecondary)
            Text(text).foregroundStyle(Theme.textPrimary)
        }
        .font(.system(size: 13))
    }

    /// A row like a capability's, whose text wraps onto more lines with the symbol by its first.
    private func liveChange(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(Theme.textSecondary)
            Text(text).foregroundStyle(Theme.textPrimary).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13))
    }

    /// Outermost process first, ending with the command that asked.
    private var startedFrom: some View {
        let ancestors = caller.chain.dropFirst().reversed().suffix(4).map(\.name)
        return FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(Array(ancestors.enumerated()), id: \.offset) { _, name in
                HStack(spacing: 6) {
                    Chip { Text(name) }
                    Text("›").foregroundStyle(Theme.textMuted).font(.system(size: 12))
                }
            }
            Chip(mono: true) { Text(caller.command).lineLimit(1) }
        }
    }
}
