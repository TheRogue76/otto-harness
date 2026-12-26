import Foundation
@testable import HarnessClient
import HarnessProtocol
import Testing

struct TemporaryScreenshotsTests {
    @Test func oldScreenshotsGoAndEverythingElseStays() throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("screenshot-prune-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        func file(_ name: String, age: TimeInterval) throws -> URL {
            let url = folder.appendingPathComponent(name)
            try Data("x".utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: url.path)
            return url
        }
        let old = try file("TextEdit-1-1.png", age: 7200)
        let fresh = try file("TextEdit-1-2.png", age: 60)
        let notOurs = try file("notes.txt", age: 7200)
        #expect(TemporaryScreenshots.prune(folder, now: now) == 1)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: fresh.path))
        #expect(FileManager.default.fileExists(atPath: notOurs.path))
    }

    @Test func aMissingFolderIsFine() {
        #expect(TemporaryScreenshots.prune(URL(fileURLWithPath: "/nonexistent/macos-harness-\(UUID().uuidString)")) == 0)
    }

    @Test func aNewFileIsNamedForTheAppTheWindowAndTheTime() throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("screenshot-name-\(UUID().uuidString)/inner")
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let app = AppRef(name: "Text Edit Pro", bundleIdentifier: nil, pid: 1)
        let window = WindowInfo(
            id: 42, app: app, title: "Notes", frame: Rect(x: 0, y: 0, width: 400, height: 300), onScreen: true, minimized: false,
            focused: true, main: true, subrole: nil, hasSheet: false
        )
        let now = Date(timeIntervalSince1970: 1_700_000_000.5)
        let file = try TemporaryScreenshots.file(for: window, in: folder, now: now)
        #expect(file.lastPathComponent == "Text-Edit-Pro-42-1700000000500.png")
        #expect(file.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path)
        #expect((try folder.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func theFolderIsForTheUserAlone() throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("screenshot-own-\(UUID().uuidString)")
        let link = folder.appendingPathExtension("link")
        defer { for item in [folder, link] { try? FileManager.default.removeItem(at: item) } }
        #expect(!TemporaryScreenshots.isOwn(folder))
        try TemporaryScreenshots.prepare(folder)
        #expect(try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? NSNumber == 0o700)
        #expect(TemporaryScreenshots.isOwn(folder))
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        #expect(!TemporaryScreenshots.isOwn(link))
        guard getuid() != 0 else { return }
        #expect(!TemporaryScreenshots.isOwn(URL(fileURLWithPath: "/usr")))
        #expect(throws: LineProblem.self) { try TemporaryScreenshots.prepare(URL(fileURLWithPath: "/usr")) }
    }

    @Test func aNewFilePrunesTheFolder() throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("screenshot-name-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let old = folder.appendingPathComponent("Old-1-1.png")
        try Data("x".utf8).write(to: old)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-7200)], ofItemAtPath: old.path)
        let window = WindowInfo(
            id: 1, app: AppRef(name: "Fixture", bundleIdentifier: nil, pid: 1), title: "", frame: Rect(x: 0, y: 0, width: 1, height: 1),
            onScreen: true, minimized: false, focused: true, main: true, subrole: nil, hasSheet: false
        )
        _ = try TemporaryScreenshots.file(for: window, in: folder, now: now)
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }
}
