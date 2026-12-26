import Foundation
@testable import HarnessClient
import HarnessCore
import HarnessProtocol
import Testing

/// Runs a command on a stand-in helper, away from the threads tests share.
private func answer(
    _ verb: String, _ given: [String: JSONValue], _ requests: Requests = Requests(), file: String? = nil, record: URL? = nil
) async throws -> CommandLineVerbs.Answer {
    let server = try standIn(requests)
    defer { server.stop() }
    let path = server.path
    return await withCheckedContinuation { continuation in
        Thread {
            continuation.resume(returning: CommandLineVerbs.answer(
                verb, given, file: file, open: { try HarnessConnection.connect(socketPath: path) }, record: record, note: { _ in }
            ))
        }.start()
    }
}

private func run(_ lines: [String], app: String? = "Fixture", _ requests: Requests = Requests(), record: URL? = nil) async throws -> CommandLineVerbs.Answer {
    try await answer("do", ["app": app.map(JSONValue.string) ?? .null, "lines": .array(lines.map(JSONValue.string))], requests, record: record)
}

private func json(_ answer: CommandLineVerbs.Answer) throws -> [JSONValue] {
    try JSONValue(encoding: answer.results).arrayValue ?? []
}

private func temporary(_ name: String) -> URL {
    URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("otto-verbs-\(UUID().uuidString)-\(name)")
}

@Suite struct CommandLineVerbsTests {
    @Test func aCommandAnswersInTheToolsWords() async throws {
        #expect(try await answer("look", ["app": .string("Fixture")]).text == #"= e0 window "Fixture" | e3 button "Add""#)
        #expect(try await answer("look", [:]).text == "Fixture: 2 windows, in front\nIdle: no windows")
        #expect(try await run(["look e2", "clipboard"]).text == "= e0 window \"Fixture\" | e3 button \"Add\"\n= copied")
        #expect(try await run(["help windows"], app: nil).text.hasPrefix("= windows: list the app's windows"))
    }

    @Test func theCodeIsThatOfTheFirstFailure() async throws {
        #expect(try await run(["press r1"]).exitCode == 0)
        #expect(try await run(["press x1", "dance"]).exitCode == 1)
        #expect(try await run(["dance", "press x1"]).exitCode == 64)
        #expect(try await run(["expect \"Nope\" on within 0.1"]).exitCode == 1)
        #expect(try await run(["press r1"], app: nil).exitCode == 64)
        #expect(try await answer("look", ["app": .string("Tabs"), "find": .string("a"), "inside": .string("b")]).exitCode == 64)
    }

    @Test func jsonHasOneResultForEachLine() async throws {
        let results = try json(try await run(["press e1", "wait 0.3", "look", "press x1", "look"]))
        #expect(results.map { $0["line"]?.stringValue } == ["press e1", "wait 0.3", "look", "press x1", "look"])
        #expect(results.map { $0["status"]?.stringValue } == ["ran", "ran", "ran", "failed", "notRun"])
        #expect(results[0]["result"]?["effect"]?.stringValue == "confirmed" && results[0]["reply"]?.stringValue == #"k1 text "0" → "1""#)
        #expect(results[0]["later"]?.arrayValue?.compactMap(\.stringValue) == [#"k1 text "0" → "2""#])
        #expect(results[2]["result"]?["root"]?["ref"]?.stringValue == "e0")
        #expect(results[3]["error"]?["code"]?.numberValue == Double(RPCErrorCode.notFound))
        #expect(results[3]["error"]?["message"]?.stringValue == "No element x1. Take a new listing." && results[3]["reply"] == nil)
        let refused = try json(try await run(["press r1"], app: nil))
        #expect(refused.count == 1 && refused[0]["line"] == nil && refused[0]["error"]?["code"]?.numberValue == Double(RPCErrorCode.invalidParams))
        let apps = try json(try await answer("look", [:]))
        #expect(apps[0]["result"]?["apps"]?.arrayValue?.count == 2)
        let list = try json(try await run(["read every row max 3", "expect items 3"]))
        #expect(list[0]["result"]?["items"]?.arrayValue?.count == 3 && list[1]["reply"]?.stringValue == "3 items")
    }

    @Test func aPictureIsAFileAndALaterCommandsPointsArePixelsOfIt() async throws {
        let (record, file) = (temporary("pictures.json"), temporary("e9.png"))
        defer { for url in [record, file] { try? FileManager.default.removeItem(at: url) } }
        let seen = try await answer("see", ["app": .string("Fixture"), "on": .string("e9")], file: file.path, record: record)
        #expect(seen.text == "= picture 50x40; saved to \(file.path)" && seen.exitCode == 0)
        #expect(try Data(contentsOf: file) == Data(base64Encoded: tinyPNG))
        #expect(try json(seen)[0]["path"]?.stringValue == file.path && json(seen)[0]["result"]?["pngBase64"]?.stringValue == "")
        let requests = Requests()
        #expect(try await run(["click 25,20"], requests, record: record).exitCode == 0)
        #expect(requests.params(PointerMethod.self).first?.point == Point(x: 61, y: 61))
        #expect(try await run(["click 25,20"], record: nil).text.hasPrefix("! 25,20 is a pixel of a picture, and none of this window has been taken"))
        let unwritable = try await answer("see", ["app": .string("Fixture")], file: "/no/such/folder/a.png", record: record)
        #expect(unwritable.text.hasPrefix("! Couldn't save the picture") && unwritable.exitCode == 1)
    }

    @Test func linesOfStandardInput() {
        #expect(CommandLineVerbs.lines(in: "press \"Save\"\r\n\n  \nlook\n") == ["press \"Save\"", "look"])
    }

    @Test func aLineWithoutQuotesIsExplained() async throws {
        let lines = ["press", "Save"]
        #expect(CommandLineVerbs.quotingAdvice(for: try await run(lines), to: lines)?.contains("Each argument is one line") == true)
        let whole = ["press \"Save\" now", "press \"b\""]
        #expect(CommandLineVerbs.quotingAdvice(for: try await run(whole), to: whole) == nil)
        #expect(CommandLineVerbs.quotingAdvice(for: try await run(["press"]), to: ["press"]) == nil)
    }

    @Test func aCommandThatIsNoneNamesTheThreeVerbs() {
        let commands = ["look", "do", "see", "doctor"]
        for word in ["press", "steps", "sim", "zoom"] {
            let message = UnknownCommand.message(for: [word, "-a", "Notes"], commands: commands)
            #expect(message?.contains("There's no command “\(word)”") == true && message?.contains("look, do and see") == true && message?.contains("otto do 'help'") == true)
        }
        for known in [["look"], ["do", "press e1"], ["--version"], ["help", "do"], []] {
            #expect(UnknownCommand.message(for: known, commands: commands) == nil)
        }
    }
}
