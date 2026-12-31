import HarnessHelperCore
import SwiftUI

/// The microphone to listen with, with a way to see that it hears.
struct MicrophoneRow: View {
    @Bindable var settings: HelperSettings
    @State private var microphones: [MicrophoneDevice] = []
    @State private var trying: Microphone?
    @State private var level: Float = 0
    @State private var isSilent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("Microphone").font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 8)
                if trying != nil { LevelBar(level: level).frame(width: 120) }
                Picker("Microphone", selection: $settings.talkMicrophone) {
                    Text("The one macOS uses").tag("")
                    ForEach(microphones) { Text($0.name).tag($0.id) }
                    if !settings.talkMicrophone.isEmpty, !microphones.contains(where: { $0.id == settings.talkMicrophone }) {
                        Text("Not connected").tag(settings.talkMicrophone)
                    }
                }
                .labelsHidden().fixedSize().controlSize(.small)
                Button(trying == nil ? "Try it" : "Stop") { trying == nil ? listen() : stop() }.buttonStyle(.tower(.outline))
            }
            if isSilent { Text("No sound comes from it. Pick another one.").font(.system(size: 13)).foregroundStyle(Theme.accentText) }
        }
        .onAppear { microphones = MicrophoneDevice.all }
        .onDisappear(perform: stop)
        .onChange(of: settings.talkMicrophone) { if trying != nil { listen() } }
    }

    private func listen() {
        stop()
        let microphone = Microphone(settings.talkMicrophone) { _ in }
        (trying, isSilent) = (microphone, false)
        Task {
            for turn in 0..<150 where trying === microphone {
                try? await Task.sleep(for: .milliseconds(60))
                level = microphone.now.level
                if turn > 50 { isSilent = microphone.now.peak == 0 }
            }
            if trying === microphone { stop() }
        }
    }

    private func stop() {
        trying?.stop()
        (trying, level) = (nil, 0)
    }
}

/// How loud a microphone is, from 0 to 1, as a bar.
struct LevelBar: View {
    var level: Float

    var body: some View {
        GeometryReader { room in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.inset)
                Capsule().fill(Theme.success).frame(width: max(0, min(1, CGFloat(level).squareRoot())) * room.size.width)
            }
        }
        .frame(height: 6).animation(.linear(duration: 0.06), value: level).accessibilityLabel("Microphone level")
    }
}
