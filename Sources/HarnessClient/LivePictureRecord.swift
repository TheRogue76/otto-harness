import Foundation
import HarnessProtocol

/// How the last picture of each window lies on it, kept as long as its owner, so that a point read
/// off a picture means the same when another session has come between.
public final class LivePictureRecord {
    /// A window's last picture.
    struct Taken {
        var window: WindowInfo
        /// The app as the caller named it.
        var asked: String
        var measure: LiveLines.PictureMeasure
        /// Whether it shows the whole window rather than one element.
        var isWhole: Bool
    }

    private var taken: [Taken] = []

    public init() {}

    /// Keeps `measure` as that of the last picture of `window`, of the app a caller named `asked`.
    func keep(_ measure: LiveLines.PictureMeasure, of window: WindowInfo, asked: String, isWhole: Bool) {
        taken.removeAll { $0.window.id == window.id && $0.window.app.pid == window.app.pid }
        taken.append(Taken(window: window, asked: asked, measure: measure, isWhole: isWhole))
    }

    /// The last picture of the window `target` names, or of any window of its app when it names
    /// none; nil when there is none.
    func last(of target: Target) -> Taken? {
        let app = target.app.lowercased()
        return taken.last { picture in
            let names = [picture.asked, picture.window.app.name, picture.window.app.bundleIdentifier, String(picture.window.app.pid)]
            return names.contains { $0?.lowercased() == app } && (target.window == nil || target.window == picture.window.id)
        }
    }
}
