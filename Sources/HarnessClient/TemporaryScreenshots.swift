import Foundation
import HarnessProtocol

/// The folder where the CLI keeps screenshots it wasn't told where to save, and their clean-up.
public enum TemporaryScreenshots {
    /// How long a screenshot stays: long enough for the agent that asked to read it.
    public static let lifetime: TimeInterval = 3600

    public static var directory: URL {
        URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(HarnessProduct.commandName, isDirectory: true)
    }

    /// A new file in `directory` for a screenshot of `window`, named
    /// `<app name with dashes>-<window id>-<ms timestamp>.png`, after creating the folder if it is
    /// missing and pruning it.
    public static func file(for window: WindowInfo, in directory: URL = directory, now: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        prune(directory, now: now)
        let stamp = Int(now.timeIntervalSince1970 * 1000)
        let app = window.app.name.replacingOccurrences(of: " ", with: "-")
        return directory.appendingPathComponent("\(app)-\(window.id)-\(stamp).png")
    }

    /// A new file in `directory` for a movie of the app `app` names, after creating the folder if
    /// it is missing. Movies aren't pruned.
    public static func movie(of app: String, in directory: URL = directory, now: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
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
