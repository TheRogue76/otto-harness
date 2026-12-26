import Foundation
import HarnessProtocol

/// How the last picture of each window lies on it, so that a point read off a picture means the
/// same when another session has come between. It is kept as long as its owner, and in a file when
/// it is given one, for callers that end after each picture.
final class PictureRecord {
    /// A window's last picture.
    struct Taken: Codable {
        var window: UInt32
        var pid: Int32
        /// What the app is called: as the caller named it, its name and its bundle ID.
        var names: [String]
        var measure: Lines.PictureMeasure
        /// Whether it shows the whole window rather than one element.
        var isWhole: Bool
        var time = Date()
    }

    private var taken: [Taken] = []
    private let file: URL?

    /// How long a file remembers a picture, in seconds: as long as the picture's own file stays.
    private static let lifetime = TemporaryScreenshots.lifetime

    /// A record, starting with the pictures `file` remembers.
    init(file: URL? = nil) {
        self.file = file
        readFile()
    }

    /// Takes what the file remembers, which another command may have added to.
    private func readFile() {
        guard let file, let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode([Taken].self, from: data) else { return }
        taken = kept.filter { -$0.time.timeIntervalSinceNow < Self.lifetime }
    }

    /// Keeps `measure` as that of the last picture of `window`, of the app a caller named `asked`.
    func keep(_ measure: Lines.PictureMeasure, of window: WindowInfo, asked: String, isWhole: Bool) {
        readFile()
        taken.removeAll { $0.window == window.id && $0.pid == window.app.pid }
        let names = [asked, window.app.name, window.app.bundleIdentifier].compactMap { $0?.lowercased() }
        taken.append(Taken(window: window.id, pid: window.app.pid, names: names, measure: measure, isWhole: isWhole))
        guard let file, let data = try? JSONEncoder().encode(taken) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// The last picture of the window `target` names, or of any window of its app when it names
    /// none; nil when there is none.
    func last(of target: Target) -> Taken? {
        let app = target.app.lowercased()
        return taken.last { ($0.names.contains(app) || String($0.pid) == app) && (target.window == nil || target.window == $0.window) }
    }
}
