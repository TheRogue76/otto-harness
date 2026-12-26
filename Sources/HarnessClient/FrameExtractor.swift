#if canImport(AVFoundation)
@preconcurrency @unsafe import AVFoundation
import UniformTypeIdentifiers
#endif
import Foundation
import HarnessProtocol

#if canImport(AVFoundation)
/// Pulls stills out of a movie with AVFoundation.
enum FrameExtractor {
    /// Writes a PNG every `every` seconds into `folder` and returns how many it wrote.
    static func extract(from url: URL, every: Double, into folder: String) throws -> Int {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let outcome = OutcomeBox()
        let done = DispatchSemaphore(value: 0)
        Task {
            do {
                outcome.value = .success(try await extractFrames(from: url, every: every, into: folder))
            } catch {
                outcome.value = .failure(error)
            }
            done.signal()
        }
        done.wait()
        return try outcome.value!.get()
    }

    static func extractFrames(from url: URL, every: Double, into folder: String) async throws -> Int {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
        var written = 0
        var time = 0.0
        while time < duration {
            let (image, _) = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600))
            let stamp = time.fixed(2)
            let path = (folder as NSString).appendingPathComponent("frame-\(String(repeating: "0", count: Swift.max(0, 6 - stamp.count)))\(stamp).png")
            guard let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                throw LineProblem("Can't write \(path)")
            }
            CGImageDestinationAddImage(destination, image, nil)
            CGImageDestinationFinalize(destination)
            written += 1
            time += every
        }
        return written
    }
}

private final class OutcomeBox: @unchecked Sendable {
    var value: Result<Int, Error>?
}
#else
/// Pulls stills out of a movie with GStreamer, where AVFoundation doesn't exist.
enum FrameExtractor {
    /// Writes a PNG every `every` seconds into `folder` and returns how many it wrote.
    static func extract(from url: URL, every: Double, into folder: String) throws -> Int {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin").split(separator: ":")
            .map { "\($0)/gst-launch-1.0" }.first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let gst = path else {
            throw LineProblem("record frames needs GStreamer: install gstreamer1.0-tools (gst-launch-1.0) and its good plugins.")
        }
        let rate = Swift.max(1, Int((1000 / every).rounded()))
        let quote = { (text: String) in "\"" + text.replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let pipeline = "filesrc location=\(quote(url.path)) ! decodebin ! videoconvert ! videorate ! video/x-raw,framerate=\(rate)/1000 ! pngenc ! multifilesink location=\(quote(folder + "/frame-%04d.png"))"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: gst)
        process.arguments = ["-q"] + pipeline.split(separator: " ").map(String.init)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let started = Date().addingTimeInterval(-0.1)
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw LineProblem("GStreamer couldn't read \(url.lastPathComponent).") }
        let files = try FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: folder, isDirectory: true), includingPropertiesForKeys: [.contentModificationDateKey]
        )
        return files.filter { file in
            guard file.lastPathComponent.hasPrefix("frame-"), file.pathExtension == "png" else { return false }
            return ((try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? started) >= started
        }.count
    }
}
#endif
