import CryptoKit
import Foundation
import HarnessCore
import HarnessProtocol
import Observation

/// The speech model on this Mac: Parakeet Ultra, which is fetched once when the user asks for it.
@MainActor
@Observable
final class SpeechFiles {
    static let shared = SpeechFiles()

    /// Where getting the model stands.
    enum Standing: Equatable {
        case absent
        /// Being fetched, from 0 to 1.
        case getting(Double)
        case ready
        case failed(String)
    }

    /// One file of the model, as it was when it was tried.
    struct File: Sendable {
        var path: String
        var size: Int
        var sha256: String
    }

    private(set) var standing: Standing
    @ObservationIgnored private var work: Task<Void, Never>?

    var isReady: Bool { standing == .ready }

    /// Whether this Mac can run it, which takes Apple silicon.
    nonisolated static var isOffered: Bool {
        #if arch(arm64)
        true
        #else
        false
        #endif
    }

    /// The folder the model is in.
    nonisolated static var folder: URL {
        URL(fileURLWithPath: HarnessPaths.homeDirectory).appendingPathComponent("Library/Application Support/otto/speech/parakeet-ultra-\(revision.prefix(8))", isDirectory: true)
    }

    /// What the user is told about where it comes from.
    nonisolated static let credit = "Speech model: Parakeet Ultra by Moondream, from NVIDIA's Parakeet, CC BY 4.0. Run by FluidAudio."

    /// How much is fetched, in words.
    nonisolated static var size: String { "about \(files.reduce(0) { $0 + $1.size } / 10_000_000 * 10) MB" }

    private nonisolated static let revision = "95eaa59a39d4394f047a4dc5cce480388a60d1b6"
    private nonisolated static let source = "https://huggingface.co/FluidInference/parakeet-ultra-coreml/resolve"

    private nonisolated static let files = [
        File(path: "Decoder.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "fe92b6cfaa012abd5248c0bc877832f19807015abffc60d87b8ccc8ccb48b3b5"),
        File(path: "Decoder.mlmodelc/coremldata.bin", size: 560, sha256: "3b06e66768f0df7e21795f50e2b29300e33eeb1a2579dc42c695279c2d308497"),
        File(path: "Decoder.mlmodelc/model.mil", size: 13_110, sha256: "956f600207f88396017ca5c96cfa3acd5bfee60835a5b44b762e033a8fb28955"),
        File(path: "Decoder.mlmodelc/weights/weight.bin", size: 23_604_992, sha256: "02a0d219f281b9665bc10c8768649403b2eebbbf4b44c627041d948e0de11bb4"),
        File(path: "Encoder.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "d87101d824d6723cf95304da33755c3c60e762663b9ef2b0c4bd0aa166a09a0d"),
        File(path: "Encoder.mlmodelc/coremldata.bin", size: 514, sha256: "397a84a4062f563cbc5f56077c674f09a61d85be5090f61d2f1932afb92ac0fe"),
        File(path: "Encoder.mlmodelc/model.mil", size: 1_002_653, sha256: "f5d601568a4171d99a314c0fe3f6bc67715da2623732a3fb566e050ea83e5848"),
        File(path: "Encoder.mlmodelc/weights/weight.bin", size: 594_211_328, sha256: "315ba01f33cadbf601d43ac7f5c86208b7aa75fdaa34705c9869d5abe3521c9b"),
        File(path: "JointDecisionv3.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "68d38ca646aebafa7a9329e2efda50f5767c49e89fdb5f77f212072bb66f97c4"),
        File(path: "JointDecisionv3.mlmodelc/coremldata.bin", size: 592, sha256: "5e3af5a4ce686f6c237cadbd9284e10d333bc0e1546633cd0e430e6194044bc4"),
        File(path: "JointDecisionv3.mlmodelc/model.mil", size: 11_777, sha256: "791b3c3cf3eb2079c84623fc880f6bba008d1366e5f8b03e9a8ed8bd4d7194a0"),
        File(path: "JointDecisionv3.mlmodelc/weights/weight.bin", size: 12_642_764, sha256: "3f310b85b82341c53ec383025ab094a4e462ee1c592e1ad7c6bfe39cff66ca25"),
        File(path: "Preprocessor.mlmodelc/analytics/coremldata.bin", size: 243, sha256: "c9beeb989c8d66f8be11df59bc6df277ec76cee404f6865b46243835ef562f6d"),
        File(path: "Preprocessor.mlmodelc/coremldata.bin", size: 486, sha256: "dbde3f2300842c1fd51ef3ff948a0bcffe65ffd2dca10707f2509f32c1d65b1d"),
        File(path: "Preprocessor.mlmodelc/metadata.json", size: 2_841, sha256: "2a98699e22d279dd37fa1d238aeb1c6db1df0d6fad687775324157689d8f3acf"),
        File(path: "Preprocessor.mlmodelc/model.mil", size: 28_181, sha256: "4b8518a956450fec57f06c2a21bdffc26973f7f1fa6842fb38fe917f896b6b93"),
        File(path: "Preprocessor.mlmodelc/weights/weight.bin", size: 491_072, sha256: "129b76e3aeafa8afa3ea76d995b964b145fe83700d579f6ff42c4c38fa0968ea"),
        File(path: "parakeet_vocab.json", size: 151_122, sha256: "7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735"),
    ]

    private init() { standing = Self.isComplete(in: Self.folder) ? .ready : .absent }

    /// Whether every file is there in its full size. Their checksums were checked as they came.
    private nonisolated static func isComplete(in folder: URL) -> Bool {
        files.allSatisfy { file in
            (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(file.path).path)[.size] as? Int) == file.size
        }
    }

    /// Fetches what is missing.
    func get() {
        guard Self.isOffered, work == nil, !isReady else { return }
        standing = .getting(0)
        work = Task { [weak self] in
            do {
                try await Self.fetch { done in Task { @MainActor in self?.progress(done) } }
                self?.standing = .ready
                Recognizer.shared.warmUp()
            } catch is CancellationError {
                self?.standing = .absent
            } catch {
                self?.standing = (error as? URLError)?.code == .cancelled ? .absent : .failed(error.localizedDescription)
            }
            self?.work = nil
        }
    }

    private func progress(_ done: Double) {
        if case .getting = standing { standing = .getting(done) }
    }

    /// Stops fetching. What has come stays, for the next time.
    func cancel() { work?.cancel() }

    /// Takes the model off this Mac.
    func remove() {
        work?.cancel()
        Task {
            await Recognizer.shared.forget()
            try? FileManager.default.removeItem(at: Self.folder)
            standing = .absent
        }
    }

    private nonisolated static func fetch(_ progress: @escaping @Sendable (Double) -> Void) async throws {
        let whole = Double(files.reduce(0) { $0 + $1.size })
        var before = 0.0
        for file in files {
            let place = folder.appendingPathComponent(file.path)
            if (try? FileManager.default.attributesOfItem(atPath: place.path)[.size] as? Int) != file.size {
                try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
                let start = before
                let watch = DownloadWatch { progress((start + Double($0)) / whole) }
                let (temporary, response) = try await URLSession.shared.download(from: URL(string: "\(source)/\(revision)/\(file.path)")!, delegate: watch)
                defer { try? FileManager.default.removeItem(at: temporary) }
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SpeechProblem.download("The server didn't give the speech model. Try again later.") }
                guard try checksum(of: temporary) == file.sha256 else {
                    throw SpeechProblem.download("What was downloaded isn't what was expected, so it was thrown away. Try again.")
                }
                try? FileManager.default.removeItem(at: place)
                try FileManager.default.moveItem(at: temporary, to: place)
            }
            try Task.checkCancellation()
            before += Double(file.size)
            progress(before / whole)
        }
    }

    private nonisolated static func checksum(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let part = try handle.read(upToCount: 4_194_304), !part.isEmpty { hash.update(data: part) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Tells how much of a download has come.
private final class DownloadWatch: NSObject, URLSessionDownloadDelegate {
    private let came: @Sendable (Int64) -> Void

    init(came: @escaping @Sendable (Int64) -> Void) { self.came = came }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let came = came
        Task.detached {
            while task.state != .completed, task.state != .canceling {
                try? await Task.sleep(for: .milliseconds(200))
                came(task.countOfBytesReceived)
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
