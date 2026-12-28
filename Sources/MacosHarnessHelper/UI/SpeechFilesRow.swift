import SwiftUI

/// The speech model: how large it is, getting it, and taking it off again.
struct SpeechFilesRow: View {
    var files: SpeechFiles

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Speech model").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                Text(detail).font(.system(size: 12)).foregroundStyle(isWrong ? Theme.accentText : Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                if case .getting(let done) = files.standing {
                    ProgressView(value: done).progressViewStyle(.linear).tint(Theme.accent).frame(maxWidth: 260).padding(.top, 6).accessibilityLabel("Downloading the speech model")
                }
            }
            Spacer(minLength: 8)
            switch files.standing {
            case .absent, .failed: Button("Download", action: files.get).buttonStyle(.tower(.primary))
            case .getting: Button("Cancel", action: files.cancel).buttonStyle(.tower(.outline))
            case .ready: Button("Remove", action: files.remove).buttonStyle(.tower(.outline)).accessibilityLabel("Remove the speech model")
            }
        }
    }

    private var isWrong: Bool { if case .failed = files.standing { true } else { false } }

    private var detail: String {
        switch files.standing {
        case .absent: "To hear you, Otto needs it once: \(SpeechFiles.size) from Hugging Face. After that nothing leaves this Mac. \(SpeechFiles.credit)"
        case .getting(let done): "\(Int(done * 100))% of \(SpeechFiles.size). You can go on meanwhile."
        case .ready: SpeechFiles.credit
        case .failed(let why): why
        }
    }
}
