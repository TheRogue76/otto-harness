#if DEBUG
import Foundation
import Glibc
import HarnessLinux
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessLinuxHelper

/// A web server on this computer that serves what a test makes, and can misbehave.
private final class FileServer: Sendable {
    /// What it does with a request.
    enum Manner: Sendable {
        /// Sends what is asked for, from where it is asked for.
        case proper
        /// Sends all of it whatever is asked for.
        case ignoresRange
        /// Ends the connection after this many bytes, once.
        case breaksOnce(after: Int)
        case sendsOn(to: String)
        case refuses
        /// Sends a little at a time, for ever so long.
        case slow
    }

    private let socket: Int32
    let port: Int
    private let files = Mutex<[String: Data]>([:])
    private let manners = Mutex<[String: Manner]>([:])
    private let asked = Mutex<[String]>([])

    init() throws {
        let socket = Glibc.socket(AF_INET, Int32(SOCK_STREAM.rawValue | SOCK_CLOEXEC.rawValue), 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = unsafe inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            unsafe pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { unsafe bind(socket, $0, length) == 0 && listen(socket, 8) == 0 && getsockname(socket, $0, &length) == 0 }
        }
        guard bound else { throw POSIXError(.EADDRINUSE) }
        self.socket = socket
        port = Int(UInt16(bigEndian: address.sin_port))
        Thread.detachNewThread { [weak self] in
            while case let connection = accept(socket, nil, nil), connection >= 0 {
                guard let self else { close(connection); return }
                Thread.detachNewThread { self.answer(connection) }
            }
        }
    }

    deinit { shutdown(socket, Int32(SHUT_RDWR)); close(socket) }

    /// The ranges that were asked for, one for each request; empty for all of a file.
    var ranges: [String] { asked.withLock { $0 } }

    func serve(_ data: Data, as name: String, _ manner: Manner = .proper) -> URL {
        files.withLock { $0[name] = data }
        manners.withLock { $0[name] = manner }
        return URL(string: "http://127.0.0.1:\(port)/\(name)")!
    }

    private func answer(_ connection: Int32) {
        defer { close(connection) }
        var (request, buffer) = (Data(), [UInt8](repeating: 0, count: 4_096))
        while request.range(of: Data("\r\n\r\n".utf8)) == nil {
            let count = unsafe read(connection, &buffer, buffer.count)
            guard count > 0 else { return }
            request += buffer.prefix(count)
        }
        let lines = String(decoding: request, as: UTF8.self).components(separatedBy: "\r\n")
        let name = String(lines[0].split(separator: " ")[1].dropFirst())
        let range = lines.first { $0.lowercased().hasPrefix("range:") }.map { String($0.dropFirst(6)).trimmingCharacters(in: .whitespaces) } ?? ""
        asked.withLock { $0.append(range) }
        guard let all = files.withLock({ $0[name] }), let manner = manners.withLock({ $0[name] }) else { return }
        var from = Int(range.dropFirst(6).dropLast()) ?? 0
        var most = Int.max
        switch manner {
        case .proper: break
        case .ignoresRange: from = 0
        case .breaksOnce(let after):
            most = after
            manners.withLock { $0[name] = .proper }
        case .sendsOn(let other):
            send(connection, Data("HTTP/1.1 302 Found\r\nLocation: \(other)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8))
            return
        case .refuses:
            send(connection, Data("HTTP/1.1 503 Busy\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8))
            return
        case .slow: break
        }
        let body = all.dropFirst(from)
        let head = from > 0 ? "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes \(from)-\(all.count - 1)/\(all.count)" : "HTTP/1.1 200 OK"
        send(connection, Data("\(head)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8))
        if case .slow = manner {
            for start in stride(from: 0, to: body.count, by: 64) {
                guard send(connection, Data(body.dropFirst(start).prefix(64))) else { return }
                usleep(20_000)
            }
        } else {
            send(connection, Data(body.prefix(most)))
        }
    }

    @discardableResult
    private func send(_ connection: Int32, _ data: Data) -> Bool {
        var rest = data[...]
        while !rest.isEmpty {
            let count = unsafe rest.withUnsafeBytes { unsafe Glibc.send(connection, $0.baseAddress, $0.count, Int32(MSG_NOSIGNAL)) }
            guard count > 0 else { return false }
            rest = rest.dropFirst(count)
        }
        return true
    }
}

/// A folder of a test's own.
private final class Place: Sendable {
    let path: String

    init() throws {
        path = FileManager.default.temporaryDirectory.appendingPathComponent("otto-speech-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(atPath: path) }

    var data: String { "\(path)/data/speech" }

    /// Packs made-up files in one folder, as the real archives are.
    func pack(_ files: [String: Data], as name: String) throws -> Data {
        for (file, content) in files {
            let url = URL(fileURLWithPath: "\(path)/\(name)/\(file)")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url)
        }
        guard try Tools.stream("tar", arguments: ["-C", path, "-cjf", "\(path)/\(name).tar.bz2", name], take: { _ in }) == 0 else { throw POSIXError(.EIO) }
        return try Data(contentsOf: URL(fileURLWithPath: "\(path)/\(name).tar.bz2"))
    }

    func files(_ folder: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted() }
}

struct SpeechStoreTests {
    private let place: Place
    private let server: FileServer
    private let (library, model): (Data, Data)

    init() throws {
        place = try Place()
        server = try FileServer()
        let noise = Data((0..<60_000).map { _ in UInt8.random(in: 0...255) })
        library = try place.pack(["lib/libsound.so": Data(noise.prefix(5_000)), "lib/other.so": Data([1])], as: "library")
        model = try place.pack(["encoder.onnx": noise, "tokens.txt": Data("<unk> 0\n▁t 1\n▁th 2\n<blk> 3\n".utf8), "wavs/0.wav": Data(count: 900)], as: "model")
    }

    private func sum(_ data: Data) async throws -> String {
        let file = "\(place.path)/\(UUID().uuidString)"
        try data.write(to: URL(fileURLWithPath: file))
        return try await SpeechStore.sum(of: file)
    }

    private func kit(library first: FileServer.Manner = .proper, model second: FileServer.Manner = .proper, sent: Data? = nil) async throws -> SpeechKit {
        SpeechKit(archives: [
            .init(address: server.serve(library, as: "library", first), size: library.count, sha256: try await sum(library), files: ["lib/libsound.so": "libsound.so"], unpacked: 5_000),
            .init(
                address: server.serve(sent ?? model, as: "model", second), size: model.count, sha256: try await sum(model),
                files: ["encoder.onnx": "encoder.onnx", "tokens.txt": "tokens.txt"], unpacked: 60_050
            ),
        ])
    }

    /// Fetches, and gives what it came to.
    private func get(_ store: SpeechStore) async -> SpeechStore.Work {
        store.get {}
        for _ in 0..<1_000 where store.now.isUnderWay { try? await Task.sleep(for: .milliseconds(10)) }
        return store.now
    }

    @Test func itIsFetchedCheckedUnpackedAndRemovedAgain() async throws {
        let store = SpeechStore(kit: try await kit(), folder: place.data)
        #expect(!store.isReady && store.taken == 0)
        #expect(await get(store) == .nothing)
        #expect(store.isReady)
        #expect(place.files(store.engine) == ["Notice", "Whole", "encoder.onnx", "libsound.so", "tokens.txt"])
        #expect(place.files(store.folder) == ["engine"])
        #expect(try String(contentsOfFile: "\(store.engine)/Notice", encoding: .utf8).contains("Parakeet Ultra by Moondream, from NVIDIA's Parakeet, CC BY 4.0"))
        #expect(store.taken > 65_000)
        try Data().write(to: URL(fileURLWithPath: "\(place.path)/data/mine"))
        #expect(await store.remove() == nil)
        #expect(!store.isReady)
        #expect(place.files("\(place.path)/data") == ["mine"])
    }

    /// Puts files where those of an earlier version were.
    private func leaveOlder(_ store: SpeechStore) throws {
        try FileManager.default.createDirectory(atPath: store.engine, withIntermediateDirectories: true)
        for (name, content) in ["Whole": "another", "encoder.onnx": "old", "libsound.so": "old", "tokens.txt": "old"] {
            try Data(content.utf8).write(to: URL(fileURLWithPath: "\(store.engine)/\(name)"))
        }
    }

    @Test func filesOfAnEarlierVersionStayUntilTheNewOnesAreWhole() async throws {
        var changed = model
        changed[changed.count / 2] ^= 1
        let store = SpeechStore(kit: try await kit(sent: changed), folder: place.data)
        #expect(store.older == nil)
        try leaveOlder(store)
        #expect(!store.isReady)
        #expect(store.older == 16)
        #expect(await get(store) == .failed(SpeechDownloadError.different.errorDescription!))
        #expect(store.older == 16)
        let slow = SpeechStore(kit: try await kit(model: .slow), folder: place.data)
        slow.get {}
        try await Task.sleep(for: .milliseconds(100))
        await slow.cancel()
        #expect(slow.older == 16)
        #expect(place.files(place.data) == ["engine"])
        let good = SpeechStore(kit: try await kit(), folder: place.data)
        #expect(await get(good) == .nothing)
        #expect(good.isReady && good.older == nil)
        #expect(try Data(contentsOf: URL(fileURLWithPath: "\(good.engine)/encoder.onnx")).count == 60_000)
    }

    @Test func filesOfAnEarlierVersionCanBeRemoved() async throws {
        let store = SpeechStore(kit: try await kit(), folder: place.data)
        try leaveOlder(store)
        #expect(await store.remove() == nil)
        #expect(!FileManager.default.fileExists(atPath: place.data))
    }

    @Test func anArchiveThatWasReplacedAsksForANewerOtto() async throws {
        for sent in [Data(model.dropLast(20_000)), model + Data([0])] {
            let store = SpeechStore(kit: try await kit(sent: sent), folder: place.data)
            #expect(await get(store) == .failed(SpeechDownloadError.different.errorDescription!))
            try FileManager.default.createDirectory(atPath: "\(place.data)/parts", withIntermediateDirectories: true)
            try Data(count: 1_000).write(to: URL(fileURLWithPath: "\(place.data)/parts/\(store.kit!.archives[1].sha256).part"))
            #expect(await get(store) == .failed(SpeechDownloadError.different.errorDescription!))
        }
        #expect(SpeechDownloadError.different.errorDescription!.contains("try a newer Otto"))
    }

    @Test func aBrokenConnectionIsGoneOnFrom() async throws {
        let store = SpeechStore(kit: try await kit(model: .breaksOnce(after: 20_000)), folder: place.data)
        #expect(await get(store) == .nothing)
        #expect(store.isReady)
        #expect(server.ranges.count == 3)
        #expect(server.ranges[2].hasPrefix("bytes=") && server.ranges[2] != "bytes=0-")
    }

    @Test func aServerThatStartsAnewIsFollowed() async throws {
        let store = SpeechStore(kit: try await kit(model: .ignoresRange), folder: place.data)
        try FileManager.default.createDirectory(atPath: "\(place.data)/parts", withIntermediateDirectories: true)
        try Data(count: 1_000).write(to: URL(fileURLWithPath: "\(place.data)/parts/\(store.kit!.archives[1].sha256).part"))
        #expect(await get(store) == .nothing)
        #expect(store.isReady)
        #expect(server.ranges[1] == "bytes=1000-")
    }

    @Test func leftoversThatDontFitAreFetchedAnew() async throws {
        let store = SpeechStore(kit: try await kit(), folder: place.data)
        try FileManager.default.createDirectory(atPath: "\(place.data)/parts", withIntermediateDirectories: true)
        try Data(count: 1_000).write(to: URL(fileURLWithPath: "\(place.data)/parts/\(store.kit!.archives[1].sha256).part"))
        #expect(await get(store) == .nothing)
        #expect(server.ranges.suffix(2) == ["bytes=1000-", ""])
    }

    @Test func anythingElseIsThrownAwayUnopened() async throws {
        var changed = model
        changed[changed.count / 2] ^= 1
        let store = SpeechStore(kit: try await kit(sent: changed), folder: place.data)
        #expect(await get(store) == .failed(SpeechDownloadError.different.errorDescription!))
        #expect(!store.isReady)
        #expect(place.files("\(place.data)/parts").allSatisfy { !$0.hasPrefix(store.kit!.archives[1].sha256) })
        #expect(place.files(store.engine).isEmpty)
        let longer = SpeechStore(kit: try await kit(sent: model + Data([0])), folder: "\(place.path)/other/speech")
        #expect(await get(longer) == .failed(SpeechDownloadError.tooLong.errorDescription!))
    }

    @Test func onlyThisComputerAndEncryptedAddressesAreAsked() async throws {
        #expect(SpeechKit.isAllowed(URL(string: "https://example.com/a")))
        for bad in ["http://example.com/a", "ftp://127.0.0.1/a", "file:///etc/passwd", "http://127.0.0.1.example.com/a"] { #expect(!SpeechKit.isAllowed(URL(string: bad)), "\(bad)") }
        let away = SpeechStore(kit: try await kit(model: .sendsOn(to: "http://localhost:\(server.port)/library")), folder: place.data)
        #expect(await get(away) == .failed(SpeechDownloadError.notAllowed.errorDescription!))
        let inside = SpeechStore(kit: try await kit(library: .sendsOn(to: "http://127.0.0.1:\(server.port)/moved")), folder: place.data)
        _ = server.serve(library, as: "moved")
        #expect(await get(inside) == .nothing)
    }

    @Test func aServerThatRefusesIsSaid() async throws {
        let store = SpeechStore(kit: try await kit(library: .refuses), folder: place.data)
        #expect(await get(store) == .failed(SpeechDownloadError.answered(503).errorDescription!))
    }

    @Test func cancellingLeavesNothing() async throws {
        let store = SpeechStore(kit: try await kit(model: .slow), folder: place.data)
        store.get {}
        for _ in 0..<400 { if case .getting(let count) = store.now, count > library.count + 200 { break }; try await Task.sleep(for: .milliseconds(10)) }
        #expect(store.now.isUnderWay)
        await store.cancel()
        #expect(store.now == .nothing)
        #expect(!FileManager.default.fileExists(atPath: place.data))
    }

    @Test func aLinkInPlaceOfTheFolderIsLeftAlone() async throws {
        let precious = "\(place.path)/precious"
        try FileManager.default.createDirectory(atPath: "\(precious)/engine", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: "\(place.path)/data", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: place.data, withDestinationPath: precious)
        let store = SpeechStore(kit: try await kit(), folder: place.data)
        _ = await store.remove()
        #expect(FileManager.default.fileExists(atPath: "\(precious)/engine"))
        guard case .failed = await get(store) else { Issue.record("\(store.now)"); return }
    }

    @Test func theFolderIsOttosOwn() {
        #expect(SpeechStore.folder(for: .release, environment: ["XDG_DATA_HOME": "/data"]) == "/data/otto/speech")
        #expect(SpeechStore.folder(for: .dev, environment: ["XDG_DATA_HOME": "relative"]).hasSuffix("/.local/share/otto/speech-dev"))
    }
}

struct SpeechUnpackerTests {
    /// One entry of an archive.
    private func entry(_ name: String, _ content: String = "", kind: Character = "0", front: String = "") -> Data {
        var header = [UInt8](repeating: 0, count: 512)
        func put(_ text: String, at place: Int) { for (index, byte) in text.utf8.enumerated() { header[place + index] = byte } }
        put(name, at: 0)
        put(String(repeating: "0", count: 11 - String(content.utf8.count, radix: 8).count) + String(content.utf8.count, radix: 8), at: 124)
        header[156] = kind.asciiValue!
        put("ustar", at: 257)
        put(front, at: 345)
        let sum = header.reduce(8 * 32) { $0 + Int($1) }
        put(String(repeating: "0", count: 6 - String(sum, radix: 8).count) + String(sum, radix: 8), at: 148)
        return Data(header) + Data(content.utf8) + Data(count: (512 - content.utf8.count % 512) % 512)
    }

    /// Unpacks and gives what is in the folder then.
    private func unpacked(_ entries: [Data], most: Int = 100, step: Int = 100) throws -> [String: String] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("otto-unpack-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        var unpacker = SpeechUnpacker(["lib/a.so": "a.so", "tokens.txt": "tokens.txt"], to: folder, most: most)
        let all = entries.reduce(Data(), +) + Data(count: 1_024)
        for start in stride(from: 0, to: all.count, by: step) { try unpacker.read(all[start..<min(start + step, all.count)]) }
        try unpacker.finish()
        return try Dictionary(uniqueKeysWithValues: FileManager.default.contentsOfDirectory(atPath: folder).map { ($0, try String(contentsOfFile: "\(folder)/\($0)", encoding: .utf8)) })
    }

    @Test func onlyTheFilesItWantsAreWritten() throws {
        let entries = [entry("kit/", kind: "5"), entry("kit/lib/a.so", "sound"), entry("kit/../../evil", "no"), entry("/etc/evil", "no"), entry("kit/link", kind: "2"), entry("tokens.txt", "words", front: "kit")]
        for step in [1, 7, 512, 10_000] { #expect(try unpacked(entries, step: step) == ["a.so": "sound", "tokens.txt": "words"]) }
    }

    @Test func aLinkInPlaceOfAFileIsRefused() {
        for kind in ["1", "2", "3", "5"] as [Character] {
            #expect(throws: SpeechDownloadError.damaged("a.so")) { try unpacked([entry("kit/lib/a.so", kind: kind), entry("kit/tokens.txt", "words")]) }
        }
    }

    @Test func whatIsMissingTwiceThereOrTooLargeIsRefused() {
        #expect(throws: SpeechDownloadError.damaged("tokens.txt")) { try unpacked([entry("kit/lib/a.so", "sound")]) }
        #expect(throws: SpeechDownloadError.damaged("a.so")) { try unpacked([entry("kit/lib/a.so", "sound"), entry("kit/lib/a.so", "again"), entry("kit/tokens.txt", "words")]) }
        #expect(throws: SpeechDownloadError.damaged("a.so")) { try unpacked([entry("kit/lib/a.so", String(repeating: "x", count: 101))]) }
        #expect(throws: SpeechDownloadError.self) { try unpacked([Data(repeating: 65, count: 512)]) }
    }

    @Test func theOwnKitIsWhole() throws {
        let kit = try #require(SpeechKit.own)
        #expect(kit.archives.allSatisfy { $0.sha256.count == 64 && SpeechKit.isAllowed($0.address) && $0.address.scheme == "https" })
        #expect(kit.archives.flatMap(\.files.values).sorted() == ["bpe.vocab", "decoder.int8.onnx", "encoder.int8.onnx", "encoder.int8.weights", "joiner.int8.onnx", "libonnxruntime.so", "libsherpa-onnx-c-api.so", "tokens.txt"])
        #if arch(arm64)
        let sizes = ["about 480 MB", "about 690 MB"]
        #else
        let sizes = ["about 480 MB", "about 680 MB"]
        #endif
        #expect([TowerState.Talk.Speech.about(kit.download), TowerState.Talk.Speech.about(kit.room, up: true)] == sizes)
    }
}
#endif
