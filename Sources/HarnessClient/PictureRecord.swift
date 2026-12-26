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
        /// The window's width and height when it was taken, in points.
        var size: Size
        /// The session of the caller that took it.
        var session: String?
        var time = Date()

        /// Whether `window` still has the size it had in the picture, so that its points are where
        /// they were.
        func fits(_ window: WindowInfo) -> Bool {
            abs(window.frame.width - size.width) < 1 && abs(window.frame.height - size.height) < 1
        }
    }

    /// The caller's session, whose pictures these are: in a file others keep theirs too.
    var session: String?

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
        guard let file, TemporaryScreenshots.isOwn(file.deletingLastPathComponent()), let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode([Taken].self, from: data) else { return }
        taken = kept.filter { -$0.time.timeIntervalSinceNow < Self.lifetime }
    }

    /// Keeps `measure` as that of the last picture of `window`, of the app a caller named `asked`.
    func keep(_ measure: Lines.PictureMeasure, of window: WindowInfo, asked: String, isWhole: Bool) {
        let lock = file.flatMap(FolderLock.init)
        defer { lock?.unlock() }
        readFile()
        taken.removeAll { $0.window == window.id && $0.pid == window.app.pid && $0.session == session }
        let names = [asked, window.app.name, window.app.bundleIdentifier].compactMap { $0?.lowercased() }
        taken.append(Taken(window: window.id, pid: window.app.pid, names: names, measure: measure, isWhole: isWhole, size: Size(width: window.frame.width, height: window.frame.height), session: session))
        guard let file, lock != nil, let data = try? JSONEncoder().encode(taken) else { return }
        try? data.write(to: file, options: .atomic)
    }

    /// The session's last picture of the window `target` names, or of any window of its app when it
    /// names none; nil when there is none.
    func last(of target: Target) -> Taken? {
        let app = target.app.lowercased()
        return taken.last { $0.session == session && ($0.names.contains(app) || String($0.pid) == app) && (target.window == nil || target.window == $0.window) }
    }
}

/// A lock between processes on the files of a folder, held from `init` to `unlock`, or until its
/// holder ends.
private struct FolderLock {
    private let folder: Int32

    /// Waits for the lock on the folder `file` is in, making the folder when it isn't there; nil when
    /// it can't be had or the folder is another user's.
    init?(of file: URL) {
        let directory = file.deletingLastPathComponent()
        guard (try? TemporaryScreenshots.prepare(directory)) != nil else { return nil }
        folder = unsafe open(directory.path, O_RDONLY | O_CLOEXEC)
        guard folder >= 0 else { return nil }
        guard flock(folder, LOCK_EX) == 0 else {
            close(folder)
            return nil
        }
    }

    func unlock() {
        _ = flock(folder, LOCK_UN)
        close(folder)
    }
}
