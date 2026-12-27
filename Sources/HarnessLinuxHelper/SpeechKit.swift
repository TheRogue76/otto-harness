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
        Speech model: NVIDIA Nemotron Speech Streaming En 0.6B, as converted by the sherpa-onnx project.
        Licensed by NVIDIA Corporation under the NVIDIA Open Model License
        https://www.nvidia.com/en-us/agreements/enterprise-software/nvidia-open-model-license/

        Speech engine: sherpa-onnx 2.0.4, under the Apache License 2.0
        https://github.com/k2-fsa/sherpa-onnx/blob/v2.0.4/LICENSE

        """

    private static let releases = "https://github.com/k2-fsa/sherpa-onnx/releases/download"
    private static let libraries = ["lib/libonnxruntime.so": "libonnxruntime.so", "lib/libsherpa-onnx-c-api.so": "libsherpa-onnx-c-api.so"]

    private static let model = Archive(
        address: URL(string: "\(releases)/asr-models/sherpa-onnx-nemotron-speech-streaming-en-0.6b-560ms-int8-2026-04-25.tar.bz2")!,
        size: 463_945_051, sha256: "78e2b79fcf7271553a74402a76b771b09ea40117a39566a79f52235b23db6358",
        files: Dictionary(uniqueKeysWithValues: ["encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt"].map { ($0, $0) }), unpacked: 661_919_416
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
                sha256: "1d2aa0aa974438cca101bb7cbf54995bf305ac0f6992d058f2b3fe29b5c2008c", files: libraries, unpacked: 60_000_000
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

    /// The vocabulary the engine needs to be given names, which the model comes without: each token with a
    /// weight by its line.
    static func vocabulary(from tokens: String) -> String {
        tokens.split(separator: "\n").enumerated().compactMap { index, line in
            guard let space = line.lastIndex(of: " "), space != line.startIndex else { return nil }
            let token = line[..<space]
            return "\(token)\t\(token == "<unk>" || token == "<blk>" ? 0 : -(index + 1))\n"
        }.joined()
    }
}
