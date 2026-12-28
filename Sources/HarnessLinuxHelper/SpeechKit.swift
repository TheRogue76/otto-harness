import Foundation
import HarnessProtocol

/// What turns speech into text and isn't part of Otto: which archives, from where, and what of them is kept.
struct SpeechKit: Codable, Equatable, Sendable {
    /// One archive, packed with tar and bzip2.
    struct Archive: Codable, Equatable, Sendable {
        var address: URL
        /// How many bytes it has, and their SHA-256.
        var size: Int
        var sha256: String
        /// The files that are taken out of it, by their place below its one folder, and their names here.
        /// Everything else in it is left there.
        var files: [String: String]
        /// How many bytes those have together.
        var unpacked: Int
    }

    var archives: [Archive]

    var download: Int { archives.reduce(0) { $0 + $1.size } }
    var room: Int { archives.reduce(0) { $0 + $1.unpacked } }

    /// Tells one kit from another, so that the files of an earlier one aren't taken for this one's.
    var mark: String { archives.map(\.sha256).joined(separator: "\n") }

    /// What is written beside the model.
    static let notice = """
        Speech model: Parakeet Ultra by Moondream, from NVIDIA's Parakeet, CC BY 4.0
        https://huggingface.co/moondream/parakeet-ultra
        https://creativecommons.org/licenses/by/4.0/
        Converted to ONNX and to smaller numbers by the sherpa-onnx project.

        Speech engine: sherpa-onnx 2.0.4, under the Apache License 2.0
        https://github.com/k2-fsa/sherpa-onnx/blob/v2.0.4/LICENSE

        """

    private static let releases = "https://github.com/k2-fsa/sherpa-onnx/releases/download"
    private static let libraries = ["lib/libonnxruntime.so": "libonnxruntime.so", "lib/libsherpa-onnx-c-api.so": "libsherpa-onnx-c-api.so"]

    private static let model = Archive(
        address: URL(string: "\(releases)/asr-models/sherpa-onnx-nemo-parakeet-tdt-0.6b-ultra-int8.tar.bz2")!,
        size: 487_805_035, sha256: "daf0c8a415d98707b4d0815387d9fce02449725710f7447062578a5dd823d50b",
        files: Dictionary(uniqueKeysWithValues: ["encoder.int8.onnx", "encoder.int8.weights", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt", "bpe.vocab"].map { ($0, $0) }),
        unpacked: 671_765_559
    )

    /// The kit for this computer; nil where there is none.
    static var own: SpeechKit? {
        #if DEBUG
        if let list = HarnessProduct.environmentValue("SPEECH_FILES") { return (try? Data(contentsOf: URL(fileURLWithPath: list))).flatMap { try? JSONDecoder().decode(SpeechKit.self, from: $0) } }
        #endif
        #if arch(x86_64)
        return SpeechKit(archives: [
            Archive(
                address: URL(string: "\(releases)/v2.0.4/sherpa-onnx-v2.0.4-linux-x64-shared-no-tts-lib.tar.bz2")!, size: 10_496_079,
                sha256: "dcf27991f0c4becbc631087df6bb7459ebd9a87cbf7d92d5fbd4c77a7ba61293", files: libraries, unpacked: 34_326_489
            ), model,
        ])
        #elseif arch(arm64)
        return SpeechKit(archives: [
            Archive(
                address: URL(string: "\(releases)/v2.0.4/sherpa-onnx-v2.0.4-linux-aarch64-shared-cpu-lib.tar.bz2")!, size: 13_572_156,
                sha256: "1d2aa0aa974438cca101bb7cbf54995bf305ac0f6992d058f2b3fe29b5c2008c", files: libraries, unpacked: 42_038_680
            ), model,
        ])
        #else
        return nil
        #endif
    }

    /// Whether an address may be asked: only encrypted ones, and in debug builds this computer.
    static func isAllowed(_ address: URL?) -> Bool {
        guard let address else { return false }
        #if DEBUG
        if address.scheme == "http", address.host == "127.0.0.1" { return true }
        #endif
        return address.scheme == "https" && address.host?.isEmpty == false
    }
}
