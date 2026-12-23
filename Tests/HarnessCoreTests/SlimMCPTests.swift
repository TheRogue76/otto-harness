import Foundation
@testable import HarnessClient
import HarnessCore
import HarnessProtocol
import Synchronization
import Testing

/// A tool call the test makes of the slim server, after waiting `pause` seconds.
private struct Call {
    var line: String
    var pause: TimeInterval
}

private func call(_ name: String, _ arguments: [String: String], pause: TimeInterval = 0) -> Call {
    let params: JSONValue = .object(["name": .string(name), "arguments": .object(arguments.mapValues(JSONValue.string))])
    let message: JSONValue = .object(["jsonrpc": .string("2.0"), "id": .number(1), "method": .string("tools/call"), "params": params])
    let data = (try? HarnessJSON.encoder.encode(message)) ?? Data()
    return Call(line: String(decoding: data, as: UTF8.self), pause: pause)
}

/// What the slim server answered each call with, and the notes it wrote.
private struct SlimRun {
    var answers: [JSONValue]
    var notes: [String]
}

/// Runs `calls` through a slim server whose connections go to the socket `path` gives.
private func slim(
    _ calls: [Call], pictures: Bool = true, profile: MCPProfile? = nil, path: @escaping @Sendable () -> String
) async throws -> SlimRun {
    try await withCheckedThrowingContinuation { continuation in
        Thread {
            continuation.resume(with: Result {
                var notes: [String] = []
                let server = MCPServer(
                    profile: profile ?? .slim(pictures: pictures), open: { try HarnessConnection.connect(socketPath: path()) }, note: { notes.append($0) }
                )
                var answers: [JSONValue] = []
                for call in calls {
                    if call.pause > 0 { Thread.sleep(forTimeInterval: call.pause) }
                    let reply = try HarnessJSON.decoder.decode(JSONValue.self, from: server.handle(call.line) ?? Data())
                    answers.append(reply["result"] ?? .null)
                }
                return SlimRun(answers: answers, notes: notes)
            })
        }.start()
    }
}

/// Runs `calls` through a slim server on a stand-in helper.
private func slim(_ calls: [Call], _ requests: Requests = Requests(), gate: (any PairingGate)? = nil, pictures: Bool = true) async throws -> SlimRun {
    let server = try gate.map { try liveStandIn(requests, gate: $0) } ?? liveStandIn(requests)
    defer { server.stop() }
    let path = server.path
    return try await slim(calls, pictures: pictures) { path }
}

private func content(_ answer: JSONValue) -> [JSONValue] {
    answer["content"]?.arrayValue ?? []
}

private func kinds(_ answer: JSONValue) -> [String] {
    content(answer).map { $0["type"]?.stringValue ?? "" }
}

private func texts(_ answer: JSONValue) -> [String] {
    content(answer).compactMap { $0["text"]?.stringValue }
}

private func text(_ answer: JSONValue) -> String {
    texts(answer).joined(separator: "\n")
}

private func failed(_ answer: JSONValue) -> Bool? {
    answer["isError"]?.boolValue
}

private let listing = #"= e0 window "Fixture" | e3 button "Add""#
private let notRun = "! not run: the line before it failed"
private let otherWindow = #"= 1 other window: "Other"; name one in window to look at it"#

private func count(_ requests: Requests, _ method: String) -> Int {
    requests.methods.filter { $0 == method }.count
}

@Suite struct SlimMCPSessionTests {
    @Test func lookWithAnAppAnswersTheListing() async throws {
        let requests = Requests()
        let run = try await slim([call("look", ["app": "Fixture"]), call("look", ["app": "Fixture", "element": "e2"])], requests)
        #expect(run.answers.map(text) == [listing, listing])
        #expect(run.answers.map(failed) == [false, false])
        #expect(requests.params(SnapshotMethod.self).map(\.root) == [nil, "e2"])
        #expect(requests.params(SnapshotMethod.self).allSatisfy { $0.target == Target(app: "Fixture") })
        #expect(Array(requests.methods.prefix(2)) == [HelloMethod.name, LiveStartMethod.name])
        #expect(count(requests, LiveStartMethod.name) == 1)
    }

    @Test func lookWithNoAppListsTheAppsAndTheirWindows() async throws {
        let requests = Requests()
        let run = try await slim([call("look", [:])], requests)
        #expect(run.answers.map(text) == ["Fixture: 2 windows\nIdle: no windows"])
        #expect(run.answers.map(failed) == [false])
        #expect(requests.methods == [AppsMethod.name, WindowsMethod.name])
        #expect(requests.params(WindowsMethod.self).first?.app == nil)
    }

    @Test func doAnswersALineForEachLine() async throws {
        let requests = Requests()
        let run = try await slim([call("do", ["app": "Fixture", "lines": "look\n\nselect r2\n"])], requests)
        #expect(run.answers.map(text) == [listing + "\n= ok"])
        #expect(run.answers.map(failed) == [false])
        #expect(requests.params(ActMethod.self).map(\.element) == [ElementSelector(ref: "r2")])
    }

    @Test func aFailedLineStopsTheLinesBehindIt() async throws {
        let requests = Requests()
        let run = try await slim([call("do", ["app": "Fixture", "lines": "press x1\npress e1\nlook"])], requests)
        #expect(run.answers.map(text) == [["! No element x1. Take a new listing.", notRun, notRun].joined(separator: "\n")])
        #expect(run.answers.map(failed) == [true])
        #expect(count(requests, ActMethod.name) == 1)
        #expect(count(requests, SnapshotMethod.name) == 0)
    }

    @Test func linesThatLandLaterStartTheNextAnswer() async throws {
        let run = try await slim([
            call("do", ["app": "Fixture", "lines": "press e1"]),
            call("do", ["app": "Fixture", "lines": "look"], pause: 0.5),
        ])
        #expect(run.answers.map(text) == [#"= k1 text "0" → "1""#, #"~ after your last call: k1 text "0" → "2""# + "\n" + listing])
    }

    @Test func linesThatLandBetweenLinesOfOneCallStayAsTheyAre() async throws {
        let run = try await slim([call("do", ["app": "Fixture", "lines": "press s1\nlook"])])
        #expect(run.answers.map(text) == [["= ok", #"~ k1 text "0" → "late""#, listing].joined(separator: "\n")])
    }

    @Test func seeAnswersThePictureAndItsSize() async throws {
        let requests = Requests()
        let run = try await slim([
            call("see", ["app": "Fixture"]),
            call("see", ["app": "Fixture", "element": "e9"]),
            call("do", ["app": "Fixture", "lines": "click 100,50"]),
        ], requests)
        #expect(run.answers.map(kinds) == [["image", "text"], ["image", "text"], ["text"]])
        let image = try #require(content(run.answers[0]).first)
        #expect(image["data"]?.stringValue == tinyPNG && image["mimeType"]?.stringValue == "image/png")
        #expect(run.answers.map(texts) == [["= picture 400x300"], ["= picture 50x40"], ["= ok"]])
        #expect(requests.params(ScreenshotMethod.self).map(\.element) == [nil, "e9"])
        #expect(requests.params(PointerMethod.self).first?.point == Point(x: 211, y: 121))
    }

    @Test func seeTakesALabel() async throws {
        let requests = Requests()
        let run = try await slim([call("see", ["app": "Fixture", "element": "Canvas"])], requests)
        #expect(run.answers.map(texts) == [["= picture 50x40"]])
        #expect(requests.params(ReadMethod.self).first?.element == ElementSelector(text: "Canvas"))
        #expect(requests.params(ScreenshotMethod.self).first?.element == "e9")
    }

    @Test func seeInsideDoPlacesThePictureAmongTheLines() async throws {
        let run = try await slim([call("do", ["app": "Fixture", "lines": "look\nsee\nselect r2"])])
        let answer = try #require(run.answers.first)
        #expect(kinds(answer) == ["text", "image", "text"])
        #expect(texts(answer) == [listing, "= picture 400x300\n= ok"])
        #expect(content(answer)[1]["data"]?.stringValue == tinyPNG)
    }

    @Test func seeInsideDoWorksWithNoPictures() async throws {
        let run = try await slim([call("do", ["app": "Fixture", "lines": "see"])], pictures: false)
        #expect(run.answers.map(kinds) == [["image", "text"]])
    }

    @Test func anotherAppOrWindowStartsAnotherSession() async throws {
        let requests = Requests()
        let run = try await slim([
            call("look", ["app": "Fixture"]),
            call("do", ["app": "Fixture", "lines": "press e1"]),
            call("look", ["app": "Notes"]),
            call("look", ["app": "Notes", "window": "Other"]),
            call("look", ["app": "Notes", "window": "Other"]),
        ], requests)
        #expect(count(requests, LiveStartMethod.name) == 3)
        #expect(count(requests, HelloMethod.name) == 3)
        #expect(text(run.answers[2]) == #"~ after your last call: k1 text "0" → "2""# + "\n" + listing + "\n" + otherWindow)
        #expect(requests.params(SnapshotMethod.self).map(\.target) == [
            Target(app: "Fixture"), Target(app: "Notes"), Target(app: "Notes", window: 8), Target(app: "Notes", window: 8),
        ])
        #expect(requests.params(WindowsMethod.self).map(\.app) == ["Fixture", "Notes", "Notes", "Notes", "Notes"])
    }

    @Test func liveModeRefusedIsTheCallsError() async throws {
        let requests = Requests()
        let run = try await slim([call("look", ["app": "Fixture"])], requests, gate: NoLiveGate())
        #expect(run.answers.map(failed) == [true])
        #expect(text(run.answers[0]).contains("isn't allowed to use live mode"))
        #expect(run.notes == ["Waiting for you to allow live mode for “Test Agent” in the \(HarnessProduct.displayName) prompt (up to 2 minutes)…"])
        #expect(count(requests, SnapshotMethod.name) == 0)
    }

    @Test func aClosedConnectionGetsANewSessionAndTheLinesAgain() async throws {
        let requests = Requests()
        let connections = Mutex<[Int32]>([])
        let server = try liveStandIn(requests) { descriptor in connections.withLock { $0.append(descriptor) } }
        defer { server.stop() }
        let path = server.path
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
            for descriptor in connections.withLock({ $0 }) { _ = shutdown(descriptor, Int32(SHUT_RDWR)) }
        }
        let run = try await slim([
            call("look", ["app": "Fixture"]),
            call("do", ["app": "Fixture", "lines": "look\nselect r2"], pause: 1.5),
        ]) { path }
        #expect(run.answers.map(text) == [listing, listing + "\n= ok"])
        #expect(run.answers.map(failed) == [false, false])
        #expect(count(requests, LiveStartMethod.name) == 2)
        #expect(count(requests, SnapshotMethod.name) == 2)
    }

    @Test func anActionInFlightWhenTheConnectionClosesIsNotRunAgain() async throws {
        let requests = Requests()
        let connections = Mutex<[Int32]>([])
        let server = try liveStandIn(requests) { descriptor in connections.withLock { $0.append(descriptor) } }
        defer { server.stop() }
        let path = server.path
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) {
            for descriptor in connections.withLock({ $0 }) { _ = shutdown(descriptor, Int32(SHUT_RDWR)) }
        }
        let run = try await slim([
            call("do", ["app": "Fixture", "lines": "look\npress z1\nlook"]),
            call("look", ["app": "Fixture"]),
        ]) { path }
        let lines = text(run.answers[0]).split(separator: "\n").map(String.init)
        #expect(lines.count == 3)
        #expect(lines.first == listing)
        #expect(lines.dropFirst().first?.hasPrefix("! Lost the connection to the helper:") == true)
        #expect(lines.dropFirst().first?.hasSuffix("The line may or may not have run; look before writing it again.") == true)
        #expect(lines.last == notRun)
        #expect(run.answers.map(failed) == [true, false])
        #expect(text(run.answers[1]) == listing)
        #expect(count(requests, ActMethod.name) == 1)
        #expect(count(requests, LiveStartMethod.name) == 2)
    }

    @Test func aReadInFlightWhenTheConnectionClosesRunsAgain() async throws {
        let requests = Requests()
        let connections = Mutex<[Int32]>([])
        let server = try liveStandIn(requests) { descriptor in connections.withLock { $0.append(descriptor) } }
        defer { server.stop() }
        let path = server.path
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) {
            for descriptor in connections.withLock({ $0 }) { _ = shutdown(descriptor, Int32(SHUT_RDWR)) }
        }
        let run = try await slim([call("do", ["app": "Fixture", "lines": "look\nwait Slow\nselect r2"])]) { path }
        #expect(run.answers.map(text) == [[listing, #"= e8 text "Slow""#, "= ok"].joined(separator: "\n")])
        #expect(run.answers.map(failed) == [false])
        #expect(count(requests, WaitMethod.name) == 2)
        #expect(count(requests, LiveStartMethod.name) == 2)
    }

    @Test func launchStartsAnAppThatIsntRunning() async throws {
        let requests = Requests()
        let run = try await slim([call("do", ["app": "Gone", "lines": "launch\nlook"])], requests)
        #expect(run.answers.map(text) == [#"= launched; window "Fixture""# + "\n" + listing])
        #expect(run.answers.map(failed) == [false])
        let launch = try #require(requests.params(LaunchMethod.self).first)
        #expect(launch.app == "Gone" && !launch.activate && launch.timeout == 15)
    }

    @Test func aChangeThatLandsWhileTheNextCallsFirstLineRunsIsMarked() async throws {
        let run = try await slim([
            call("do", ["app": "Fixture", "lines": "press u1"]),
            call("do", ["app": "Fixture", "lines": "read \"Notes\"\npress e1"], pause: 0.3),
        ])
        #expect(run.answers.map(text) == [
            "= ok",
            [#"~ after your last call: k1 text "0" → "hurried""#, #"= Body\ntext"#, #"= k1 text "0" → "1""#].joined(separator: "\n"),
        ])
    }

    @Test func launchOpensAWindowForARunningAppWithNone() async throws {
        let requests = Requests()
        let run = try await slim([call("do", ["app": "Empty", "lines": "launch\nlook"])], requests)
        #expect(run.answers.map(text) == [#"= launched; window "Fixture""# + "\n" + listing])
        #expect(requests.params(LaunchMethod.self).map(\.app) == ["Empty"])
    }

    @Test func launchAsksARunningAppWithNoWindowToOpenOne() async throws {
        let requests = Requests()
        let run = try await slim([call("do", ["app": "Windowless", "lines": "launch"])], requests)
        #expect(run.answers.map(text) == [#"= already running; opened window "Untitled""#])
        #expect(run.answers.map(failed) == [false])
        #expect(requests.params(LaunchMethod.self).map(\.openWindow) == [true])
    }

    @Test func theFullProfilesLaunchDoesntAskForAWindow() async throws {
        let requests = Requests()
        let server = try liveStandIn(requests)
        defer { server.stop() }
        let path = server.path
        let run = try await slim([call("launch", ["app": "Windowless"])], profile: .full) { path }
        #expect(run.answers.map(failed) != [true])
        let launches = requests.params(LaunchMethod.self)
        #expect(launches.map(\.app) == ["Windowless"])
        #expect(launches.map(\.openWindow) == [nil])
    }

    @Test func lookNamesTheAppsOtherWindows() async throws {
        let requests = Requests()
        let run = try await slim([
            call("look", ["app": "Notes"]),
            call("look", ["app": "Many"]),
            call("look", ["app": "Notes", "element": "e2"]),
            call("do", ["app": "Notes", "lines": "look"]),
        ], requests)
        #expect(text(run.answers[0]) == listing + "\n" + otherWindow)
        let many = text(run.answers[1]).split(separator: "\n").map(String.init)
        #expect(many.count == 2)
        #expect(many.last?.hasPrefix(#"= 11 other windows: "Window number 1 with a long t…", "Window number 2 with a long t…""#) == true)
        #expect(many.last?.hasSuffix(#""Window number 8 with a long t…" and 3 more; name one in window to look at it"#) == true)
        #expect(text(run.answers[2]) == listing)
        #expect(text(run.answers[3]) == listing)
        #expect(requests.params(WindowsMethod.self).map(\.app) == ["Notes", "Many"])
    }

    @Test func aRunningAppWithNoWindowAfterLaunchSaysSo() async throws {
        let requests = Requests()
        let run = try await slim([call("do", ["app": "Closed", "lines": "launch\nlook"])], requests)
        #expect(run.answers.map(text) == [["= already running, with no window; a menu command may open one, like menu File > New", "! Closed has no windows. It may be closed, or a menu bar app."].joined(separator: "\n")])
        #expect(run.answers.map(failed) == [true])
        #expect(requests.params(LaunchMethod.self).map(\.app) == ["Closed"])
    }

    @Test func pressWithAKeysNameSendsTheKeyUnlessALabelIsExactlyThat() async throws {
        let requests = Requests()
        let run = try await slim([
            call("do", ["app": "Fixture", "lines": "press tab"]),
            call("do", ["app": "Tabs", "lines": "press tab"]),
            call("do", ["app": "Browser", "lines": "press tab"]),
            call("do", ["app": "Tabs", "lines": "press \"tab\""]),
        ], requests)
        #expect(run.answers.map(text) == ["= ok", "= ok", "= ok", "= ok"])
        let acts = requests.params(ActMethod.self)
        #expect(acts.map(\.action) == [.key, .press, .key, .press])
        #expect(acts[0].value == "tab" && acts[0].element == nil && acts[2].value == "tab")
        #expect(acts[1].element == ElementSelector(text: "tab", exact: true) && acts[1].value == nil)
        #expect(acts[3].element == ElementSelector(text: "tab"))
        let finds = requests.params(FindMethod.self)
        #expect(finds.count == 3)
        #expect(finds.allSatisfy { $0.text == "tab" && $0.exact && $0.limit == 1 })
    }

    @Test func pressWithAKeysNameIsRefusedWhenTheWindowCantBeSearched() async throws {
        let requests = Requests()
        let run = try await slim([call("do", ["app": "Unsearchable", "lines": "press tab\nlook"])], requests)
        #expect(run.answers.map(text) == [[#"! tab is a key: write key tab, or press "tab" for an element with that label"#, notRun].joined(separator: "\n")])
        #expect(count(requests, ActMethod.name) == 0)
    }

    @Test func launchForARunningAppLaunchesNothing() async throws {
        let requests = Requests()
        let run = try await slim([call("do", ["app": "Fixture", "lines": "launch\nlook\n: launch"])], requests)
        #expect(run.answers.map(text) == [["= already running", listing, "= already running"].joined(separator: "\n")])
        #expect(count(requests, LaunchMethod.name) == 0)
    }

    @Test func aFailedLaunchStopsTheLinesBehindIt() async throws {
        let requests = Requests()
        let run = try await slim([call("do", ["app": "Broken", "lines": "launch\nlook"])], requests)
        #expect(run.answers.map(text) == [["! Couldn't start Broken.", notRun].joined(separator: "\n")])
        #expect(run.answers.map(failed) == [true])
        #expect(count(requests, SnapshotMethod.name) == 0)
    }

    @Test func anAppThatIsntRunningIsToldToLaunch() async throws {
        let run = try await slim([call("look", ["app": "Gone"]), call("see", ["app": "Gone"])])
        #expect(run.answers.map(failed) == [true, true])
        #expect(text(run.answers[0]) == "! No app matching “Gone” has an accessibility tree. Apps that do: Fixture. Start it with do and the line launch.")
        #expect(text(run.answers[1]) == text(run.answers[0]))
        let other = try await slim([call("do", ["app": "Fixture", "lines": "press x2"])])
        #expect(!text(other.answers[0]).contains("launch"))
    }
}
