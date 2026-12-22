import CoreGraphics
import CryptoKit
import Foundation
import HarnessProtocol
import Vision
import HarnessCore

/// Finds text drawn in a window with on-device text recognition, for text the accessibility tree
/// doesn't have (canvases, hidden trees).
public enum OCRService {
    /// Text found in the window: what was asked for, where it is in window points, and the line it's in.
    public typealias Found = TextMatch

    /// Places in the window where `query` appears (each line once), or every line when `query` is nil.
    public static func find(_ query: String?, exact: Bool, in window: WindowService.Window, app: AppRef) async throws -> [Found] {
        try await read(query, exact: exact, in: window, app: app).matches
    }

    /// One pass over the window: the places `query` appears, as `find` gives them, every line it
    /// read, top to bottom, and how long reading the picture took when it was read before (0 when
    /// it was read now).
    public static func read(
        _ query: String?, exact: Bool, in window: WindowService.Window, app: AppRef
    ) async throws -> (matches: [Found], lines: [String], reused: TimeInterval) {
        let image = try await ScreenshotService.image(of: window, app: app, maxSize: 0, reuse: true)
        return try read(query, exact: exact, image: image, size: window.space.size)
    }

    /// Places in an image where `query` appears, in the coordinates of a target `size` across.
    public static func find(_ query: String?, exact: Bool, image: CGImage, size: CGSize) throws -> [Found] {
        try read(query, exact: exact, image: image, size: size).matches
    }

    /// One pass over an image: the places `query` appears, every line, top to bottom, and how long
    /// reading the image took when the same pixels were read before (0 when they were read now).
    static func read(_ query: String?, exact: Bool, image: CGImage, size: CGSize) throws -> (matches: [Found], lines: [String], reused: TimeInterval) {
        let recognition = try recognize(image)
        let candidates = recognition.lines
        let matches = candidates.compactMap { match(query, exact: exact, in: $0.text, lineBox: $0.box, size: size) }
        return (matches, inReadingOrder(candidates.map { ($0.box, $0.text.string) }), recognition.reused)
    }

    /// What text recognition read in a picture: each line's box and best reading, the request that
    /// holds them, and how many seconds reading took.
    struct Recognition {
        var request: VNRecognizeTextRequest
        var lines: [(box: CGRect, text: VNRecognizedText)]
        var seconds: TimeInterval
    }

    /// What identifies a picture's pixels: their layout and a digest of their bytes.
    struct PictureKey: Hashable {
        var width: Int
        var height: Int
        var bitsPerComponent: Int
        var bitsPerPixel: Int
        var bytesPerRow: Int
        var bitmapInfo: UInt32
        var colorSpace: String?
        var digest: Data
    }

    /// Recent pictures' recognitions, by their pixels.
    static let recognitions = KeptValues<PictureKey, Bool, Recognition>(capacity: 8)

    /// The key of a picture's pixels, or nil when its bytes can't be read.
    static func pictureKey(of image: CGImage) -> PictureKey? {
        guard let bytes = image.dataProvider?.data as Data? else { return nil }
        return PictureKey(
            width: image.width, height: image.height, bitsPerComponent: image.bitsPerComponent, bitsPerPixel: image.bitsPerPixel,
            bytesPerRow: image.bytesPerRow, bitmapInfo: image.bitmapInfo.rawValue, colorSpace: image.colorSpace?.name as String?,
            digest: Data(SHA256.hash(data: bytes))
        )
    }

    /// The lines text recognition reads in a picture, taken from an earlier reading of the same
    /// pixels when there is one; `reused` is how long that reading took, 0 when it was read now.
    static func recognize(_ image: CGImage) throws -> (lines: [(box: CGRect, text: VNRecognizedText)], reused: TimeInterval) {
        let key = pictureKey(of: image)
        if let key, let kept = recognitions.value(for: key) { return (kept.lines, kept.seconds) }
        let recognition = try recognizeNow(image)
        if let key { recognitions.keep(recognition, for: key) }
        return (recognition.lines, 0)
    }

    /// Reads the lines in a picture with text recognition.
    static func recognizeNow(_ image: CGImage) throws -> Recognition {
        let started = Date()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        let lines = (request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first.map { (box: observation.boundingBox, text: $0) }
        }
        return Recognition(request: request, lines: lines, seconds: Date().timeIntervalSince(started))
    }

    /// Lines by their Vision boxes (normalized, origin at the bottom left): rows top to bottom, a row
    /// being the lines whose middles sit within half a line's height of its first, each left to right.
    static func inReadingOrder(_ lines: [(box: CGRect, text: String)]) -> [String] {
        var rows: [[(box: CGRect, text: String)]] = []
        for line in lines.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let first = rows.last?.first, first.box.midY - line.box.midY <= first.box.height / 2 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.flatMap { row in row.sorted { $0.box.minX < $1.box.minX }.map(\.text) }
    }

    static func match(_ query: String?, exact: Bool, in candidate: VNRecognizedText, lineBox: CGRect, size: CGSize) -> Found? {
        let line = candidate.string
        func frame(_ range: Range<String.Index>) -> CGRect {
            windowRect(usableBox((try? candidate.boundingBox(for: range))?.boundingBox, line: lineBox), size: size)
        }
        guard let query, !query.isEmpty else {
            return Found(text: line, line: line, frame: frame(line.startIndex..<line.endIndex))
        }
        if exact {
            guard line.compare(query, options: [.caseInsensitive]) == .orderedSame else { return nil }
            return Found(text: line, line: line, frame: frame(line.startIndex..<line.endIndex))
        }
        guard let range = line.range(of: query, options: [.caseInsensitive]) else { return nil }
        return Found(text: String(line[range]), line: line, frame: frame(range))
    }

    /// The box Vision gave for part of a line, or the whole line's box when it gave none or an
    /// empty one, so every result has a place in the window.
    static func usableBox(_ box: CGRect?, line: CGRect) -> CGRect {
        guard let box, box.width > 0, box.height > 0 else { return line }
        return box
    }

    /// A Vision box (normalized, origin at the bottom left) in window points (origin at the top left).
    static func windowRect(_ box: CGRect, size: CGSize) -> CGRect {
        CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height, width: box.width * size.width, height: box.height * size.height)
    }

    /// Found text as an element without a ref: it can't be pressed, but its click point can be.
    public static func node(_ found: Found, index: Int) -> UINode {
        found.node(index: index)
    }
}
