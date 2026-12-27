import AppKit
import HarnessClient
import SwiftUI

/// A longer answer under the talk bar: what sums it up, its points, and a button to copy it. It stays until
/// the user closes it.
struct AnswerCard: View {
    var card: LongAnswer
    /// How to ask more, beside the button.
    var hint: String
    var close: () -> Void
    @State private var isCopied = false

    private static let surface = Color(nsColor: NSColor(hex: 0x111111))
    private static let text = Color(nsColor: NSColor(hex: 0xF4F4F4))
    private static let quiet = Color(nsColor: NSColor(hex: 0xA3A3A3))

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Text(Self.styled(card.headline)).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 28, height: 28) }
                    .buttonStyle(CardButtonStyle(radius: 14)).accessibilityLabel("Close")
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(card.points.enumerated()), id: \.offset) { index, point in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(index + 1)").monospacedDigit().foregroundStyle(Self.quiet).frame(minWidth: 12, alignment: .leading)
                        Text(Self.styled(point)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            HStack(spacing: 12) {
                Text(hint).font(.system(size: 12)).foregroundStyle(Self.quiet)
                Spacer(minLength: 0)
                Button(action: copy) {
                    HStack(spacing: 6) {
                        Image(systemName: isCopied ? "checkmark" : "doc.on.doc").font(.system(size: 12))
                        Text(isCopied ? "Copied" : "Copy").font(.system(size: 13))
                    }
                    .padding(.horizontal, 12).frame(height: 28)
                }
                .buttonStyle(CardButtonStyle(radius: 7))
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(Self.text)
        .environment(\.colorScheme, .dark)
        .padding(16)
        .frame(width: 420)
        .background(RoundedRectangle(cornerRadius: 21, style: .continuous).fill(Self.surface))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(Color.white.opacity(0.2)))
        .onChange(of: card) { isCopied = false }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(card.text, forType: .string)
        isCopied = true
    }

    /// A line with the bold and code an AI may write in it.
    static func styled(_ line: String) -> AttributedString {
        (try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(line)
    }
}

/// A quiet button on a dark card, with the measures of the app's other buttons.
private struct CardButtonStyle: ButtonStyle {
    var radius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.white.opacity(configuration.isPressed ? 0.18 : 0)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.16)))
            .contentShape(Rectangle())
    }
}
