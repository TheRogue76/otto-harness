import Foundation
import Glibc
import HarnessLinux
import HarnessProtocol
import Synchronization

/// The folder with what turns speech into text: fetches it when the user says so, and takes it away again.
/// Nothing else is ever written or removed there.
final class SpeechStore: Sendable {
    /// What is being done for the user.
    enum Work: Equatable, Sendable {
        case nothing
        /// How many of all the bytes are here.
        case getting(Int)
        case checking
        /// How many of all the bytes are unpacked.
        case unpacking(Int)
        case failed(String)

        var isUnderWay: Bool {
            switch self {
            case .nothing, .failed: false
            case .getting, .checking, .unpacking: true
            }
        }
    }

    let kit: SpeechKit?
    /// Otto's own folder for this, which holds only the three below.
    let folder: String
    private let work = Mutex(Work.nothing)
    private let task = Mutex<Task<Void, Never>?>(nil)

    /// Where the files are once they are whole.
    var engine: String { "\(folder)/engine" }
    private var unpacking: String { "\(folder)/unpacking" }
    private var parts: String { "\(folder)/parts" }
    /// The file that is written last, with what the others are.
    private static let whole = "Whole"

    init(kit: SpeechKit? = .own, folder: String) { (self.kit, self.folder) = (kit, folder) }

    /// The folder in the user's data for a build of Otto.
    static func folder(for variant: HarnessVariant, environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        let data = environment["XDG_DATA_HOME"].flatMap { $0.hasPrefix("/") ? $0 : nil } ?? "\(HarnessPaths.homeDirectory)/.local/share"
        return "\(data)/\(HarnessProduct.folderName)/\(variant == .dev ? "speech-dev" : "speech")"
    }

    var now: Work { work.withLock { $0 } }

    /// Whether the files are here, all of them and those of this kit.
    var isReady: Bool {
        guard let kit, (try? String(contentsOfFile: "\(engine)/\(Self.whole)", encoding: .utf8)) == kit.mark else { return false }
        return kit.archives.allSatisfy { $0.files.values.allSatisfy { FileManager.default.isReadableFile(atPath: "\(engine)/\($0)") } }
    }

    /// How many bytes files take up that an earlier version of Otto fetched and this one doesn't use; nil without
    /// any. They stay until the new ones are here and whole.
    var older: Int? {
        guard Self.isFolder(engine), !isReady else { return nil }
        return Self.taken(engine)
    }

    /// How many bytes the folder takes up now.
    var taken: Int { Self.taken(folder) }

    private static func taken(_ folder: String) -> Int {
        FileManager.default.enumerator(atPath: folder)?.reduce(0) { $0 + SpeechDownload.length(of: "\(folder)/\($1)") } ?? 0
    }

    /// Fetches, checks and unpacks the files, and calls `done` when they are there. Does nothing while that
    /// is under way.
    func get(done: @escaping @Sendable () -> Void) {
        guard let kit, !now.isUnderWay else { return }
        if isReady { return done() }
        set(.getting(0))
        let made = Task { [self] in
            do {
                try await run(kit)
                set(.nothing)
                done()
            } catch {
                try? FileManager.default.removeItem(atPath: unpacking)
                set(Task.isCancelled || error is CancellationError ? .nothing : .failed(Self.words(for: error)))
            }
            if Task.isCancelled, !isReady { clear() }
        }
        task.withLock { $0 = made }
    }

    private static func words(for error: any Error) -> String {
        (error as? SpeechDownloadError)?.errorDescription ?? "It couldn't be set up: \(error.localizedDescription)"
    }

    private func set(_ new: Work) { work.withLock { $0 = new } }

    /// Stops fetching and throws away what came. Files of an earlier version stay.
    func cancel() async {
        let running = task.withLock { $0 }
        running?.cancel()
        await running?.value
        set(.nothing)
        if !isReady { clear() }
    }

    /// Removes the files, and says why when it can't.
    func remove() async -> String? {
        await cancel()
        clear(withEngine: true)
        return Self.exists(engine) ? "\(engine) couldn't be removed." : nil
    }

    private static func exists(_ path: String) -> Bool {
        var status = stat()
        return unsafe lstat(path, &status) == 0
    }

    /// Whether `path` is a folder itself, not a link to one.
    private static func isFolder(_ path: String) -> Bool {
        var status = stat()
        return unsafe lstat(path, &status) == 0 && status.st_mode & S_IFMT == S_IFDIR
    }

    /// Takes away what came and wasn't finished, and the engine when that is wanted, by their names, and their
    /// folder when it is empty then. A link in the place of the folder isn't followed.
    private func clear(withEngine: Bool = false) {
        guard Self.isFolder(folder) else { return }
        for path in [parts, unpacking] + (withEngine ? [engine] : []) { try? FileManager.default.removeItem(atPath: path) }
        _ = unsafe rmdir(folder)
    }

    private func run(_ kit: SpeechKit) async throws {
        let files = FileManager.default
        try files.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard Self.isFolder(folder) else { throw SpeechDownloadError.damaged(folder) }
        try files.createDirectory(atPath: parts, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? files.removeItem(atPath: unpacking)
        try checkRoom(kit)
        for (index, archive) in kit.archives.enumerated() { try await fetch(archive, before: kit.archives[..<index].reduce(0) { $0 + $1.size }) }
        try files.createDirectory(atPath: unpacking, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        for (index, archive) in kit.archives.enumerated() {
            try await unpack(archive, before: kit.archives[..<index].reduce(0) { $0 + $1.unpacked })
            try? files.removeItem(atPath: part(archive))
        }
        try SpeechKit.notice.write(toFile: "\(unpacking)/Notice", atomically: false, encoding: .utf8)
        try kit.mark.write(toFile: "\(unpacking)/\(Self.whole)", atomically: false, encoding: .utf8)
        try Task.checkCancellation()
        try? files.removeItem(atPath: engine)
        try files.moveItem(atPath: unpacking, toPath: engine)
        try? files.removeItem(atPath: parts)
    }

    private func part(_ archive: SpeechKit.Archive) -> String { "\(parts)/\(archive.sha256).part" }

    /// Throws when what is still to come and what it unpacks to don't fit on the disk.
    private func checkRoom(_ kit: SpeechKit) throws {
        let here = kit.archives.reduce(0) { $0 + min($1.size, SpeechDownload.length(of: part($1))) }
        let needed = kit.download + kit.room - here
        guard let free = try? FileManager.default.attributesOfFileSystem(forPath: folder)[.systemFreeSize] as? Int, free < needed + 50_000_000 else { return }
        throw SpeechDownloadError.noRoom(needed: needed, free: free)
    }

    /// Gets one archive whole. A connection that breaks is tried again as long as more came, and what an
    /// earlier try left and turns out to be something else is fetched anew once.
    private func fetch(_ archive: SpeechKit.Archive, before: Int) async throws {
        let place = part(archive)
        var tries = 3
        while true {
            let had = SpeechDownload.length(of: place)
            do {
                try await SpeechDownload.fetch(archive.address, size: archive.size, to: place) { [self] in set(.getting(before + $0)) }
            } catch SpeechDownloadError.stopped(let why) {
                try Task.checkCancellation()
                tries -= 1
                guard tries > 0, SpeechDownload.length(of: place) > had else { throw SpeechDownloadError.stopped(why) }
                try await Task.sleep(for: .seconds(1))
                continue
            }
            try Task.checkCancellation()
            set(.checking)
            if try await Self.sum(of: place) == archive.sha256 { return }
            try? FileManager.default.removeItem(atPath: place)
            guard had > 0, tries > 0 else { throw SpeechDownloadError.different }
            tries = 0
        }
    }

    /// Runs `body`, which takes its time, off the threads that others wait for.
    private static func aside<Value: Sendable>(_ body: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            Thread.detachNewThread { continuation.resume(with: Result { try body() }) }
        }
    }

    /// The SHA-256 of a file.
    static func sum(of place: String) async throws -> String {
        try await aside {
            var said = Data()
            guard let code = try Tools.stream("sha256sum", arguments: ["--", place], take: { said += $0 }) else { throw SpeechDownloadError.missingTool("coreutils") }
            return code == 0 ? String(decoding: said.prefix(64), as: UTF8.self) : ""
        }
    }

    private func unpack(_ archive: SpeechKit.Archive, before: Int) async throws {
        let (place, folder) = (part(archive), unpacking)
        let mine = task.withLock { $0 }
        try await Self.aside { [self] in
            var (unpacker, seen) = (SpeechUnpacker(archive.files, to: folder, most: archive.unpacked + archive.unpacked / 10), 0)
            let code = try Tools.stream("bzip2", arguments: ["-dc", "--", place]) {
                if mine?.isCancelled == true { throw CancellationError() }
                try unpacker.read($0)
                seen += $0.count
                set(.unpacking(before + min(seen, archive.unpacked)))
            }
            guard let code else { throw SpeechDownloadError.missingTool("bzip2") }
            guard code == 0 else { throw SpeechDownloadError.damaged("The archive") }
            try unpacker.finish()
        }
    }
}
