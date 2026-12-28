import FluidAudio
import Foundation

/// Turns sound into words with the speech model, which it loads once and lets go of when it hasn't been used
/// for a while.
actor Recognizer {
    static let shared = Recognizer()

    /// The sound of one request as it grows, so that what was heard of it already isn't worked out again.
    final class Hearing: @unchecked Sendable {
        fileprivate let reuse = BatchWindowReuseContext()
    }

    private var loading: Task<AsrManager, any Error>?
    private var layers = 2
    private var lastUse = ContinuousClock.now
    private var idling: Task<Void, Never>?
    private var names: [String] = []

    /// How long the model stays loaded without being used.
    private static let stays: Duration = .seconds(600)
    /// The least sound the model takes, in samples.
    private static let least = 4_800
    /// How strongly a name is preferred to what sounds like it, which gave most names right without putting them
    /// where they don't belong.
    private static let weight: Float = 6

    /// Loads the model before it is needed.
    nonisolated func warmUp() { Task { _ = try? await self.manager() } }

    /// Lets go of the model.
    func forget() {
        loading = nil
        idling?.cancel()
    }

    private func manager() async throws -> AsrManager {
        lastUse = .now
        if let loading { return try await loading.value }
        let task = Task.detached(priority: .userInitiated) {
            AsrManager(config: .default, models: try AsrModels.loadLocal(from: SpeechFiles.folder, version: .ultra))
        }
        loading = task
        do {
            let manager = try await task.value
            layers = AsrModelVersion.ultra.decoderLayers
            await manager.setCustomVocabulary(names.map { CustomVocabularyTerm(text: $0, weight: Self.weight) })
            letGoLater()
            return manager
        } catch {
            loading = nil
            throw error
        }
    }

    private func letGoLater() {
        idling?.cancel()
        idling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self, !Task.isCancelled else { return }
                if await self.isIdle { return await self.forget() }
            }
        }
    }

    private var isIdle: Bool { ContinuousClock.now - lastUse > Self.stays }

    /// Sets the names it is to expect, such as those of the apps.
    func expect(_ names: [String]) async {
        guard names != self.names else { return }
        self.names = names
        guard let manager = try? await loading?.value else { return }
        await manager.setCustomVocabulary(names.map { CustomVocabularyTerm(text: $0, weight: Self.weight) })
    }

    /// The words in `samples`, 16,000 a second; none in less than a third of one.
    func words(in samples: [Float], of hearing: Hearing) async throws -> String {
        guard samples.count >= Self.least else { return "" }
        let manager = try await manager()
        var state = TdtDecoderState.make(decoderLayers: layers)
        let result = try await manager.transcribe(samples, decoderState: &state, language: .english, reuse: hearing.reuse)
        lastUse = .now
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
