import HarnessCore
import HarnessHelperCore
import HarnessProtocol
import SwiftUI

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

/// Checks a tester runs on their own microphones, and a report to send.
struct DiagnosisPage: View {
    @Bindable var diagnosis: Diagnosis
    var settings: HelperSettings
    @State private var microphones: [MicrophoneDevice] = []
    @State private var asked = Self.sentences[0]
    @State private var filtersNoise = false
    @State private var withRecordings = false

    private static let sentences = ["Scroll down", "Open the chat with Kourosh", "Open Safari and go to example.com"]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Tester's checks").font(.system(size: 26, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text("Only in early versions. Nothing leaves this Mac: you save a file and send it yourself.").foregroundStyle(Theme.textSecondary)
            }
            CardSection("1. Test each microphone", note: "Press Test, then say the sentence. It listens for six seconds.") {
                HStack(spacing: 8) {
                    Text("Say").foregroundStyle(Theme.textMuted)
                    TextField("Sentence", text: $asked).textFieldStyle(.roundedBorder)
                    Menu("Others") { ForEach(Self.sentences, id: \.self) { sentence in Button(sentence) { asked = sentence } } }.fixedSize()
                }
                .padding(12)
                RowDivider()
                Toggle("Use the Mac's noise filter", isOn: $filtersNoise).padding(12)
                ForEach(microphones) { device in
                    RowDivider()
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.name).fontWeight(.semibold)
                            Text(device.kind).font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                        }
                        Spacer()
                        if isTesting(device) {
                            Text(diagnosis.running?.heard ?? "").lineLimit(1).truncationMode(.head).foregroundStyle(Theme.textSecondary)
                            LevelBar(level: diagnosis.level).frame(width: 120)
                        }
                        Button(isTesting(device) ? "Speak now" : "Test") { Task { await diagnosis.check(device, saying: asked, filtersNoise: filtersNoise) } }
                            .buttonStyle(.tower(isTesting(device) ? .accent : .outline)).disabled(diagnosis.running != nil)
                    }
                    .padding(12)
                }
            }
            if !diagnosis.checks.isEmpty {
                CardSection("What came of it") {
                    ForEach(diagnosis.checks) { check in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(check.failure == nil && !check.heard.isEmpty ? "✓" : "✗").fontWeight(.bold)
                                .foregroundStyle(check.failure == nil && !check.heard.isEmpty ? Theme.successText : Theme.accentText)
                            Text(check.microphone + (check.filtersNoise ? ", noise filter" : "")).foregroundStyle(Theme.textMuted)
                            Spacer(minLength: 8)
                            Text(check.failure ?? (check.heard.isEmpty ? "No words" : "“\(check.heard)”")).multilineTextAlignment(.trailing)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                    }
                }
            }
            CardSection("2. Use Otto as usual", note: "The times are kept, and what Otto heard until you quit it. The words only leave with the report if you say so below.") {
                Text(diagnosis.presses.isEmpty ? "Hold \(settings.talkShortcut.display) a few times and come back." : "\(diagnosis.presses.count) times you held \(settings.talkShortcut.display) are in the report.")
                    .foregroundStyle(Theme.textSecondary).padding(12)
            }
            CardSection("3. Send the report", note: "It has your Mac's model, its macOS version, the names of your microphones, the times and what failed.") {
                TextField("What went wrong?", text: $diagnosis.notes, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder).padding(12)
                RowDivider()
                Toggle("Include what you said to Otto, and the recordings of the tests", isOn: $withRecordings).padding(12)
                RowDivider()
                HStack {
                    Button("Export…") { diagnosis.export(settings: settings, withRecordings: withRecordings) }.buttonStyle(.tower(.primary, height: 34))
                        .disabled(diagnosis.checks.isEmpty && diagnosis.presses.isEmpty && diagnosis.requests.isEmpty)
                    Button("Start over") { diagnosis.clear() }.buttonStyle(.tower(.outline, height: 34))
                }
                .padding(12)
            }
        }
        .font(.system(size: 13))
        .task {
            while !Task.isCancelled {
                microphones = MicrophoneDevice.all
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func isTesting(_ device: MicrophoneDevice) -> Bool { diagnosis.running?.microphone == device.name }
}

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
