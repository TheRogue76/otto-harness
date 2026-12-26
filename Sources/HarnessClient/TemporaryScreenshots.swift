#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Foundation
import HarnessProtocol

/// The folder where the CLI keeps screenshots it wasn't told where to save, and their clean-up.
public enum TemporaryScreenshots {
    /// How long a screenshot stays: long enough for the agent that asked to read it.
    public static let lifetime: TimeInterval = 3600

    /// The folder: in the user's own temporary folder on macOS, and one with the user's number in its
    /// name on Linux, where every user has the same.
    public static var directory: URL {
        #if os(macOS)
        let name = HarnessProduct.commandName
        #else
        let name = "\(HarnessProduct.commandName)-\(getuid())"
        #endif
        return URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name, isDirectory: true)
    }

    /// Creates `directory` for the user alone if it is missing; an error when it is another user's or
    /// a link.
    public static func prepare(_ directory: URL = directory) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard isOwn(directory) else {
            throw LineProblem("\(directory.path) isn't a folder of this user's, so nothing was saved there; name a file to save to.")
        }
    }

    /// Whether `directory` is a folder of the user's and not a link.
    static func isOwn(_ directory: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: directory.path)
        return attributes?[.type] as? FileAttributeType == .typeDirectory && (attributes?[.ownerAccountID] as? NSNumber)?.uint32Value == getuid()
    }

    /// A new file in `directory` for a screenshot of `window`, named
    /// `<app name with dashes>-<window id>-<ms timestamp>.png`, after creating the folder if it is
    /// missing and pruning it.
    public static func file(for window: WindowInfo, in directory: URL = directory, now: Date = Date()) throws -> URL {
        try prepare(directory)
        prune(directory, now: now)
        let stamp = Int(now.timeIntervalSince1970 * 1000)
        let app = window.app.name.replacingOccurrences(of: " ", with: "-")
        return directory.appendingPathComponent("\(app)-\(window.id)-\(stamp).png")
    }

    /// A new file in `directory` for a movie of the app `app` names, after creating the folder if
    /// it is missing. Movies aren't pruned.
    public static func movie(of app: String, in directory: URL = directory, now: Date = Date()) throws -> URL {
        try prepare(directory)
        let name = String(app.map { $0.isLetter || $0.isNumber ? $0 : "-" })
        return directory.appendingPathComponent("\(name)-\(Int(now.timeIntervalSince1970 * 1000)).mov")
    }

    /// Deletes the folder's PNGs last changed more than `lifetime` ago, and returns how many.
    @discardableResult
    public static func prune(_ directory: URL = directory, now: Date = Date(), lifetime: TimeInterval = lifetime) -> Int {
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        var removed = 0
        for file in files where file.pathExtension.lowercased() == "png" {
            let changed = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? now
            if now.timeIntervalSince(changed) > lifetime, (try? manager.removeItem(at: file)) != nil {
                removed += 1
            }
        }
        return removed
    }
}
