import Foundation
import Glibc

/// The portal sessions Otto made for its shortcuts and hasn't seen the end of, kept in a file so that the next
/// helper can end them: a desktop may hold their keys after the portal and the helper have both gone.
struct ShortcutSessions: Sendable {
    /// How many are kept; those from before are long gone.
    static let most = 16
    private static let mostBytes = 16_384

    let path: String
    /// Their handles, the oldest first.
    private(set) var handles: [String]

    /// Takes up those in the file at `path`; none when there is no file or it can't be read.
    init(path: String) {
        self.path = path
        let about = try? FileManager.default.attributesOfItem(atPath: path)
        guard about?[.type] as? FileAttributeType == .typeRegular, let size = about?[.size] as? Int, size <= Self.mostBytes,
              let data = FileManager.default.contents(atPath: path) else {
            handles = []
            return
        }
        handles = Self.handles(in: data)
    }

    /// Keeps a session, before it is given any keys.
    mutating func add(_ handle: String) {
        guard Self.isOurs(handle), !handles.contains(handle) else { return }
        handles = (handles + [handle]).suffix(Self.most)
        write()
    }

    /// Forgets a session that has ended for certain.
    mutating func remove(_ handle: String) {
        guard handles.contains(handle) else { return }
        handles.removeAll { $0 == handle }
        write()
    }

    /// The token Otto asks the portal to end a session's handle with.
    static func token() -> String { "harness\(UInt32.random(in: 0...UInt32.max))" }

    /// Whether a handle has the form the portal gives those of Otto's sessions.
    static func isOurs(_ handle: String) -> Bool {
        handle.wholeMatch(of: /\/org\/freedesktop\/portal\/desktop\/session\/[0-9]+_[0-9]+\/harness[0-9]{1,10}/) != nil
    }

    /// The handles in a file, one to a line, without the lines that aren't one of Otto's.
    static func handles(in data: Data) -> [String] {
        var found: [String] = []
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init) where isOurs(line) && !found.contains(line) {
            found.append(line)
        }
        return found.suffix(most)
    }

    /// Replaces the file, which only the user may read, or takes it away when no session is left.
    private func write() {
        guard !handles.isEmpty else {
            _ = unsafe unlink(path)
            return
        }
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let made = "\(path).new"
        _ = unsafe unlink(made)
        let text = handles.joined(separator: "\n") + "\n"
        guard FileManager.default.createFile(atPath: made, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else { return }
        if unsafe rename(made, path) != 0 { _ = unsafe unlink(made) }
    }
}
