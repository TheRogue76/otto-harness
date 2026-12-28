import Foundation
import FoundationNetworking
import Glibc
import HarnessLinux
import HarnessProtocol

/// Why an archive didn't get here.
enum SpeechDownloadError: LocalizedError, Equatable {
    case notAllowed
    case answered(Int)
    case tooLong
    /// What came isn't what Otto expects.
    case different
    case stopped(String)
    case noRoom(needed: Int, free: Int)
    /// A file that should be in an archive isn't, or something else is in its place.
    case damaged(String)
    case missingTool(String)

    var errorDescription: String? {
        switch self {
        case .notAllowed: "The download was sent on to an address that isn't encrypted, so it was stopped."
        case .answered(let code): "The server answered with \(code), so nothing was downloaded. Try again later."
        case .tooLong, .different: "What was downloaded isn't what this version of \(HarnessProduct.displayName) expects, so it was thrown away unopened. The files may have been replaced since: try a newer \(HarnessProduct.displayName), or try again."
        case .stopped(let why): "The download stopped: \(why) What is here so far is kept, so trying again goes on from there."
        case .noRoom(let needed, let free): "There isn't enough room on the disk: it takes \(TowerState.Talk.Speech.about(needed, up: true)) while it is set up, and \(TowerState.Talk.Speech.about(free)) is free."
        case .damaged(let name): "\(name) couldn't be unpacked, so nothing was kept. Try again."
        case .missingTool(let name): "\(name) is needed to unpack what was downloaded. Install the package \(name) and try again."
        }
    }
}

/// Fetches one file to a place where it goes on from what an earlier try left.
final class SpeechDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var output: FileHandle?
    private var written = 0
    private var problem: SpeechDownloadError?
    private var ended: CheckedContinuation<Void, any Error>?
    private let size: Int
    private let place: String
    private let progress: @Sendable (Int) -> Void

    private init(size: Int, place: String, progress: @escaping @Sendable (Int) -> Void) { (self.size, self.place, self.progress) = (size, place, progress) }

    /// How many bytes of a file are at `place`.
    static func length(of place: String) -> Int { ((try? FileManager.default.attributesOfItem(atPath: place))?[.size] as? Int) ?? 0 }

    /// Fetches what is missing of `size` bytes at `address`, telling how many there are. What it leaves on
    /// a failure can be gone on from, unless it was too much.
    static func fetch(_ address: URL, size: Int, to place: String, progress: @escaping @Sendable (Int) -> Void) async throws {
        guard SpeechKit.isAllowed(address) else { throw SpeechDownloadError.notAllowed }
        let have = length(of: place)
        if have == size { return progress(size) }
        if have > size { try FileManager.default.removeItem(atPath: place) }
        var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        if have > 0, have < size { request.setValue("bytes=\(have)-", forHTTPHeaderField: "Range") }
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let download = SpeechDownload(size: size, place: place, progress: progress)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let settings = URLSessionConfiguration.ephemeral
        settings.httpCookieStorage = nil
        let session = URLSession(configuration: settings, delegate: download, delegateQueue: queue)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                download.lock.withLock { download.ended = continuation }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
        guard length(of: place) == size else { throw SpeechDownloadError.stopped("the connection ended early.") }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard SpeechKit.isAllowed(request.url) else {
            lock.withLock { problem = .notAllowed }
            completionHandler(nil)
            task.cancel()
            return
        }
        var request = request
        request.setValue(task.originalRequest?.value(forHTTPHeaderField: "Range"), forHTTPHeaderField: "Range")
        completionHandler(request)
    }

    /// How many bytes the whole file has at the server, from an answer that says so.
    private static func whole(_ answer: HTTPURLResponse) -> Int? {
        switch answer.statusCode {
        case 200: answer.value(forHTTPHeaderField: "Content-Length").flatMap { Int($0) }
        case 206, 416: answer.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap { Int($0) }
        default: nil
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        let answer = response as? HTTPURLResponse
        let have = Self.length(of: place)
        let goesOn = answer?.statusCode == 206 && have > 0 && answer?.value(forHTTPHeaderField: "Content-Range")?.hasPrefix("bytes \(have)-") == true
        if let whole = answer.flatMap(Self.whole), whole != size {
            try? FileManager.default.removeItem(atPath: place)
            lock.withLock { problem = problem ?? .different }
            return completionHandler(.cancel)
        }
        guard goesOn || answer?.statusCode == 200 else {
            if have > 0, [206, 416].contains(answer?.statusCode) { try? FileManager.default.removeItem(atPath: place) }
            lock.withLock { problem = problem ?? .answered(answer?.statusCode ?? 0) }
            return completionHandler(.cancel)
        }
        let file = unsafe Glibc.open(place, O_WRONLY | O_CREAT | O_NOFOLLOW | O_CLOEXEC | (goesOn ? O_APPEND : O_TRUNC), 0o600)
        guard file >= 0 else {
            lock.withLock { problem = .stopped("the file couldn't be written.") }
            return completionHandler(.cancel)
        }
        lock.withLock { (output, written) = (FileHandle(fileDescriptor: file, closeOnDealloc: true), goesOn ? have : 0) }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let now: Int? = lock.withLock {
            guard problem == nil else { return nil }
            guard written + data.count <= size else {
                problem = .tooLong
                return nil
            }
            do { try output?.write(contentsOf: data) } catch {
                problem = .stopped("the disk is full or can't be written to.")
                return nil
            }
            written += data.count
            return written
        }
        if let now { progress(now) } else { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (waiting, problem) = lock.withLock {
            defer { (ended, output) = (nil, nil) }
            return (ended, self.problem)
        }
        if problem == .tooLong { try? FileManager.default.removeItem(atPath: place) }
        if let problem { waiting?.resume(throwing: problem) } else if let error {
            waiting?.resume(throwing: SpeechDownloadError.stopped("\(error.localizedDescription.trimmingCharacters(in: CharacterSet(charactersIn: ". ")))."))
        } else { waiting?.resume() }
    }
}

/// Takes named files out of an archive as it is read, and nothing else: the names they get are Otto's own,
/// so no name in the archive can lead anywhere.
struct SpeechUnpacker {
    private let files: [String: String]
    private let folder: String
    private let most: Int
    private var pending = Data()
    /// What is being read: how much is left with its padding, and where it goes.
    private var (left, padding): (Int, Int) = (0, 0)
    private var output: FileHandle?
    private var done: Set<String> = []
    private var written = 0

    /// `files` are places below the archive's one folder with the names they get in `folder`, which may
    /// come to `most` bytes together.
    init(_ files: [String: String], to folder: String, most: Int) { (self.files, self.folder, self.most) = (files, folder, most) }

    /// Reads more of the archive.
    mutating func read(_ data: Data) throws {
        var rest = data[...]
        while !rest.isEmpty {
            if left > 0 {
                let part = rest.prefix(left)
                try output?.write(contentsOf: part)
                left -= part.count
                rest = rest.dropFirst(part.count)
                if left == 0 { output = nil }
            } else if padding > 0 {
                let part = rest.prefix(padding).count
                padding -= part
                rest = rest.dropFirst(part)
            } else {
                let part = rest.prefix(512 - pending.count)
                pending += part
                rest = rest.dropFirst(part.count)
                if pending.count == 512 {
                    let header = [UInt8](pending)
                    pending = Data()
                    try begin(header)
                }
            }
        }
    }

    /// Throws unless every file was there and whole.
    func finish() throws {
        guard left == 0, done == Set(files.keys) else { throw SpeechDownloadError.damaged(files.first { !done.contains($0.key) }?.value ?? "The archive") }
    }

    private mutating func begin(_ header: [UInt8]) throws {
        guard header.contains(where: { $0 != 0 }) else { return }
        let sum = header.enumerated().reduce(0) { $0 + ((148..<156).contains($1.offset) ? 32 : Int($1.element)) }
        guard let size = Self.octal(header[124..<136]), size >= 0, Self.octal(header[148..<156]) == sum else { throw SpeechDownloadError.damaged("The archive") }
        (left, padding) = (size, (512 - size % 512) % 512)
        var name = Self.text(header[0..<100])
        if Self.text(header[257..<262]) == "ustar", case let front = Self.text(header[345..<500]), !front.isEmpty { name = "\(front)/\(name)" }
        let place = name.split(separator: "/", omittingEmptySubsequences: false).drop { $0 == "." }.dropFirst().joined(separator: "/")
        guard let wanted = files[place] else { return }
        written += size
        guard [0, 48].contains(header[156]), written <= most, done.insert(place).inserted else { throw SpeechDownloadError.damaged(wanted) }
        let file = unsafe open("\(folder)/\(wanted)", O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw SpeechDownloadError.damaged(wanted) }
        output = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        if size == 0 { output = nil }
    }

    private static func text(_ field: ArraySlice<UInt8>) -> String { String(decoding: field.prefix { $0 != 0 }, as: UTF8.self) }

    private static func octal(_ field: ArraySlice<UInt8>) -> Int? { Int(text(field).trimmingCharacters(in: .whitespaces), radix: 8) }
}
