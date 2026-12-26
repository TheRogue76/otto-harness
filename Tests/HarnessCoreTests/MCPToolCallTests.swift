import Foundation
@testable import HarnessClient
import HarnessCore
import HarnessProtocol
import Synchronization
import Testing

/// A tool call the test makes of the server, after waiting `pause` seconds.
private struct Call {
    var line: String
    var pause: TimeInterval
}

private func call(_ name: String, _ arguments: [String: String], pause: TimeInterval = 0) -> Call {
    call(name, given: arguments.mapValues(JSONValue.string), pause: pause)
}

private func call(_ name: String, given arguments: [String: JSONValue], pause: TimeInterval = 0) -> Call {
    let params: JSONValue = .object(["name": .string(name), "arguments": .object(arguments)])
    let message: JSONValue = .object(["jsonrpc": .string("2.0"), "id": .number(1), "method": .string("tools/call"), "params": params])
    let data = (try? HarnessJSON.encoder.encode(message)) ?? Data()
    return Call(line: String(decoding: data, as: UTF8.self), pause: pause)
}

/// What the server answered each call with, and the notes it wrote.
private struct ServerRun {
    var answers: [JSONValue]
    var notes: [String]
}

/// Runs `calls` through a server whose connections go to the socket `path` gives, calling
/// `answered` with a call's index once it has its answer.
private func serve(
    _ calls: [Call], pictures: Bool = true, answered: @escaping @Sendable (Int) -> Void = { _ in }, path: @escaping @Sendable () -> String
) async throws -> ServerRun {
    try await withCheckedThrowingContinuation { continuation in
        Thread {
            continuation.resume(with: Result {
                var notes: [String] = []
                let server = MCPServer(
                    pictures: pictures, open: { try HarnessConnection.connect(socketPath: path()) }, note: { notes.append($0) }
                )
                var answers: [JSONValue] = []
                for (index, call) in calls.enumerated() {
                    if call.pause > 0 { Thread.sleep(forTimeInterval: call.pause) }
                    let reply = try HarnessJSON.decoder.decode(JSONValue.self, from: server.handle(call.line) ?? Data())
                    answers.append(reply["result"] ?? .null)
                    answered(index)
                }
                return ServerRun(answers: answers, notes: notes)
            })
        }.start()
    }
}

/// Runs `calls` through a server on a stand-in helper.
private func serve(_ calls: [Call], _ requests: Requests = Requests(), gate: (any PairingGate)? = nil, pictures: Bool = true) async throws -> ServerRun {
    let server = try gate.map { try standIn(requests, gate: $0) } ?? standIn(requests)
    defer { server.stop() }
    let path = server.path
    return try await serve(calls, pictures: pictures) { path }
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

@Suite struct MCPToolCallTests {
    @Test func lookWithAnAppAnswersTheListing() async throws {
        let requests = Requests()
        let run = try await serve([call("look", ["app": "Fixture"]), call("look", ["app": "Fixture", "inside": "e2"])], requests)
        #expect(run.answers.map(text) == [listing, listing])
        #expect(run.answers.map(failed) == [false, false])
        #expect(requests.params(SnapshotMethod.self).map(\.root) == [nil, "e2"])
        #expect(requests.params(SnapshotMethod.self).allSatisfy { $0.target == Target(app: "Fixture") })
        #expect(requests.methods.first == HelloMethod.name)
        #expect(count(requests, HelloMethod.name) == 1)
    }

    @Test func lookWithNoAppListsTheAppsAndTheirWindows() async throws {
        let requests = Requests()
        let run = try await serve([call("look", [:])], requests)
        #expect(run.answers.map(text) == ["Fixture: 2 windows, in front\nIdle: no windows"])
        #expect(run.answers.map(failed) == [false])
        #expect(requests.methods == [AppsMethod.name, WindowsMethod.name])
        #expect(requests.params(WindowsMethod.self).first?.app == nil)
    }

    @Test func doAnswersALineForEachLine() async throws {
        let requests = Requests()
        let run = try await serve([call("do", ["app": "Fixture", "lines": "look\n\nselect r2\n"])], requests)
        #expect(run.answers.map(text) == [listing + "\n= ok"])
        #expect(run.answers.map(failed) == [false])
        #expect(requests.params(ActMethod.self).map(\.element) == [ElementSelector(ref: "r2")])
    }

    @Test func aFailedLineStopsTheLinesBehindIt() async throws {
        let requests = Requests()
        let run = try await serve([call("do", ["app": "Fixture", "lines": "press x1\npress e1\nlook"])], requests)
        #expect(run.answers.map(text) == [["! No element x1. Take a new listing.", notRun, notRun].joined(separator: "\n")])
        #expect(run.answers.map(failed) == [true])
        #expect(count(requests, ActMethod.name) == 1)
        #expect(count(requests, SnapshotMethod.name) == 0)
    }

    @Test func linesThatLandLaterStartTheNextAnswer() async throws {
        let run = try await serve([
            call("do", ["app": "Fixture", "lines": "press e1"]),
            call("do", ["app": "Fixture", "lines": "look"], pause: 0.5),
        ])
        #expect(run.answers.map(text) == [#"= k1 text "0" → "1""#, #"~ after your last call: k1 text "0" → "2""# + "\n" + listing])
    }

    @Test func linesThatLandBetweenLinesOfOneCallStayAsTheyAre() async throws {
        let run = try await serve([call("do", ["app": "Fixture", "lines": "press s1\nlook"])])
        #expect(run.answers.map(text) == [["= ok", #"~ k1 text "0" → "late""#, listing].joined(separator: "\n")])
    }

    @Test func seeAnswersThePictureAndItsSize() async throws {
        let requests = Requests()
        let run = try await serve([
            call("see", ["app": "Fixture"]),
            call("see", ["app": "Fixture", "on": "e9"]),
            call("do", ["app": "Fixture", "lines": "click 100,50"]),
        ], requests)
        #expect(run.answers.map(kinds) == [["text", "image"], ["text", "image"], ["text"]])
        let image = try #require(content(run.answers[0]).last)
        #expect(image["data"]?.stringValue == tinyPNG && image["mimeType"]?.stringValue == "image/png")
        #expect(run.answers.map(texts) == [["= picture 400x300"], ["= picture 50x40"], ["= ok"]])
        #expect(requests.params(ScreenshotMethod.self).map(\.element) == [nil, "e9"])
        #expect(requests.params(PointerMethod.self).first?.point == Point(x: 211, y: 121))
    }

    @Test func seeTakesALabel() async throws {
        let requests = Requests()
        let run = try await serve([call("see", ["app": "Fixture", "on": "Canvas"])], requests)
        #expect(run.answers.map(texts) == [["= picture 50x40"]])
        #expect(requests.params(ReadMethod.self).first?.element == ElementSelector(text: "Canvas"))
        #expect(requests.params(ScreenshotMethod.self).first?.element == "e9")
    }

    @Test func seeInsideDoPlacesThePictureAmongTheLines() async throws {
        let run = try await serve([call("do", ["app": "Fixture", "lines": "look\nsee\nselect r2"])])
        let answer = try #require(run.answers.first)
        #expect(kinds(answer) == ["text", "image", "text"])
        #expect(texts(answer) == [listing + "\n= picture 400x300", "= ok"])
        #expect(content(answer)[1]["data"]?.stringValue == tinyPNG)
    }

    @Test func withNoPicturesNoLineGivesOne() async throws {
        let requests = Requests()
        let run = try await serve([call("do", ["app": "Fixture", "lines": "help\nhelp click\nsee"])], requests, pictures: false)
        #expect(run.answers.map(kinds) == [["text"]])
        #expect(!text(run.answers[0]).contains("see [<el>]") && !text(run.answers[0]).contains("click <x>,<y>"))
        #expect(text(run.answers[0]).hasSuffix("! see isn't offered here: pictures are turned off"))
        #expect(count(requests, ScreenshotMethod.name) == 0)
    }

    @Test func anotherAppOrWindowStartsAnotherSession() async throws {
        let requests = Requests()
        let run = try await serve([
            call("look", ["app": "Fixture"]),
            call("do", ["app": "Fixture", "lines": "press e1"]),
            call("look", ["app": "Notes"]),
            call("look", ["app": "Notes", "window": "Other"]),
            call("look", ["app": "Notes", "window": "Other"]),
        ], requests)
        #expect(count(requests, HelloMethod.name) == 3)
        #expect(text(run.answers[2]) == #"~ after your last call: k1 text "0" → "2""# + "\n" + listing + "\n" + otherWindow)
        #expect(requests.params(SnapshotMethod.self).map(\.target) == [
            Target(app: "Fixture"), Target(app: "Notes"), Target(app: "Notes", window: 8), Target(app: "Notes", window: 8),
        ])
        #expect(requests.params(WindowsMethod.self).map(\.app) == ["Fixture", "Notes", "Notes", "Notes", "Notes", "Notes"])
    }

    @Test func aWindowIDTakesAll32Bits() async throws {
        let requests = Requests()
        let run = try await serve([call("look", given: ["app": .string("Huge"), "window": .number(4_141_263_551)])], requests)
        #expect(run.answers.map(failed) == [false])
        #expect(requests.params(SnapshotMethod.self).map(\.target) == [Target(app: "Huge", window: 4_141_263_551)])
    }

    @Test func aTitleIsLookedUpOnEveryCall() async throws {
        let requests = Requests()
        let run = try await serve([
            call("do", ["app": "Moving", "window": "Report", "lines": "press a1"]), call("do", ["app": "Moving", "window": "Report", "lines": "press a1"]),
            call("do", ["app": "Moving", "window": "Report", "lines": "press a1"]),
        ], requests)
        #expect(run.answers.map(failed) == [false, false, false])
        #expect(requests.params(ActMethod.self).map(\.target.window) == [11, 12, 12])
        #expect(count(requests, HelloMethod.name) == 2)
    }

    @Test func aSessionThatCantStartKeepsWhatWasAnswered() async throws {
        let requests = Requests()
        let run = try await serve([
            call("do", ["app": "Fixture", "lines": "press e1"]),
            call("do", ["app": "Notes", "window": "Nope", "lines": "launch new\npress e1\nlook"], pause: 0.5),
        ], requests)
        #expect(failed(run.answers[1]) == true)
        let lines = text(run.answers[1]).split(separator: "\n").map(String.init)
        #expect(lines.count == 4)
        #expect(lines[0] == #"~ after your last call: k1 text "0" → "2""# && lines[1].hasPrefix("= launched another copy"))
        #expect(lines[2].hasPrefix("! No window of Notes has “Nope” in its title.") && lines[3] == notRun)
        #expect(count(requests, LaunchMethod.name) == 1)
    }

    @Test func aLineBreakInAQuotedTextRunsNothing() async throws {
        let requests = Requests()
        let run = try await serve([call("do", ["app": "Fixture", "lines": "paste \"Dear all,\nquit\nthanks\""])], requests)
        #expect(text(run.answers[0]).hasPrefix("! paste's text starts with a double quote") && text(run.answers[0]).hasSuffix(notRun))
        #expect(count(requests, QuitMethod.name) == 0 && count(requests, ActMethod.name) == 0)
        let list = try await serve([
            call("do", given: ["app": .string("Fixture"), "lines": .array([.string("paste \"Dear all,\nquit\nthanks\""), .string(""), .string("select r2")])]),
        ], requests)
        #expect(text(list.answers[0]) == "= ok\n= ok")
        #expect(requests.params(ActMethod.self).map(\.value) == ["Dear all,\nquit\nthanks", nil] && count(requests, QuitMethod.name) == 0)
    }

    @Test func aLossInThePreviousAppIsNoFailureOfTheNext() async throws {
        let connections = Mutex<[Int32]>([])
        let server = try standIn(Requests()) { descriptor in connections.withLock { $0.append(descriptor) } }
        defer { server.stop() }
        let path = server.path
        let calls = [call("do", ["app": "Fixture", "lines": "press h1"]), call("look", ["app": "Many"])]
        let cut: @Sendable (Int) -> Void = { index in
            guard index == 0 else { return }
            for descriptor in connections.withLock({ $0 }) { _ = shutdown(descriptor, Int32(SHUT_RDWR)) }
        }
        let run = try await serve(calls, answered: cut) { path }
        #expect(failed(run.answers[1]) == false)
        #expect(text(run.answers[1]).hasPrefix("~ after your last call: Lost the connection to the helper") && !text(run.answers[1]).contains("\n! "))
    }

    @Test func anAppLaunchedByItsPathIsWorkedInByItsProcess() async throws {
        let requests = Requests()
        let run = try await serve([
            call("do", ["app": "/Apps/Path.app", "lines": "launch\nlook\npress a1"]), call("look", ["app": "/Apps/Path.app"]), call("look", ["app": "/Apps/Path.app/"]),
        ], requests)
        #expect(run.answers.map(failed) == [false, false, true])
        #expect(requests.params(LaunchMethod.self).map(\.app) == ["/Apps/Path.app"])
        #expect(requests.params(SnapshotMethod.self).prefix(2).map(\.target.app) == ["1", "1"] && requests.params(ActMethod.self).map(\.target.app) == ["1"])
        #expect(text(run.answers[2]).hasSuffix("Start it with do and the line launch."))
    }

    @Test func aHashIsLookedForAsTextFirst() async throws {
        let requests = Requests()
        let run = try await serve([call("look", ["app": "Fixture", "find": "#general"]), call("look", ["app": "Fixture", "find": "#save"])], requests)
        #expect(run.answers.map(text) == [##"= c1 link "#general" (out of view)"##, #"= c2 button "Save" (out of view)"#])
        #expect(requests.params(FindMethod.self).map(\.identifier) == [nil, nil, "save"])
    }

    @Test func aCancelledCallRunsNoMoreLinesAndGetsNoAnswer() async throws {
        let requests = Requests()
        let server = try standIn(requests)
        defer { server.stop() }
        let path = server.path
        let answered = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, any Error>) in
            Thread {
                let tools = MCPServer(open: { try HarnessConnection.connect(socketPath: path) }, note: { _ in })
                let cancellations = tools.cancellations
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
                    cancellations.note(#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":1}}"#)
                }
                let started = Date()
                let answer = tools.handle(call("do", ["app": "Fixture", "lines": "press a1\nwait 20\npress a1"]).line)
                continuation.resume(returning: answer != nil || Date().timeIntervalSince(started) > 5)
            }.start()
        }
        #expect(!answered)
        #expect(count(requests, ActMethod.name) == 1)
    }

    @Test func aBareWaitSaysWhenTheWindowIsStillChanging() async throws {
        let requests = Requests()
        let run = try await serve([call("do", ["app": "Restless", "lines": "wait\nclipboard"])], requests)
        #expect(run.answers.map(text) == ["= still changing after 5 s\n= copied"])
        #expect(run.answers.map(failed) == [false])
        #expect(requests.params(WaitMethod.self).map(\.timeout) == [1, 1, 1, 1, 1])
    }

    @Test func aReplyWithNothingToSeeYetDoesNotReadAsDone() {
        let app = AppRef(name: "Fixture", bundleIdentifier: nil, pid: 1)
        var click = ActionResult(app: app, window: nil, element: nil, performed: "clicked the canvas", via: "background click", settledMilliseconds: 130)
        click.following = true
        ActionEffect.judgeEarly(&click)
        #expect(Lines.reply(click) == "sent; nothing has shown yet")
        let step = FlowResult.Step(
            phase: "steps", index: 1, summary: "click the canvas", status: .passed, milliseconds: 130, effect: FlowRunner.effect(of: click)
        )
        #expect(FlowRunner.line(step).hasPrefix("→ ") && FlowRunner.line(step).hasSuffix("sent, no effect seen yet"))
    }

    @Test func lookFindsAText() async throws {
        let requests = Requests()
        let run = try await serve([
            call("look", ["app": "Tabs", "find": "Tab"]), call("look", ["app": "Tabs", "find": "button \"Tab\""]),
            call("look", ["app": "Tabs", "find": "Tab", "inside": "e2"]), call("look", ["find": "Tab"]),
        ], requests)
        #expect(text(run.answers[0]) == #"= e4 button "Tab" (out of view) | e4 button "New Tab" (out of view)"#)
        #expect(requests.params(FindMethod.self).map(\.role) == [nil, "button"])
        #expect(text(run.answers[2]) == "! Give find or inside, not both: find searches the whole window.")
        #expect(text(run.answers[3]) == "! window, find and inside are of an app's window: give app too.")
        #expect(run.answers.map(failed) == [false, false, true, true])
    }

    @Test func linesThatNeedNoAppRunWithoutOne() async throws {
        let requests = Requests()
        let run = try await serve([
            call("do", ["lines": "clipboard\nhelp quit\nrecord stop\nwait 0.1\nbuild status build-0"]), call("do", ["lines": "clipboard\npress \"Save\""]),
        ], requests)
        let lines = text(run.answers[0]).split(separator: "\n").map(String.init)
        #expect(lines.count == 5 && lines[0] == "= copied" && lines[1].hasPrefix("= quit: ") && lines[3].hasPrefix("= ") && lines[4] == "! No build build-0 in this session.")
        #expect(text(run.answers[1]) == #"! Give app: press "Save" works in an app's window, and look with no app lists the running apps. Nothing was run."#)
        #expect(count(requests, ClipboardMethod.name) == 1 && count(requests, ActMethod.name) == 0)
    }

    @Test func helpNeedsNoHelper() throws {
        let server = MCPServer(open: { throw HarnessClientError.helperNotFound }, note: { _ in })
        let reply = try HarnessJSON.decoder.decode(JSONValue.self, from: server.handle(call("do", ["lines": "help\nhelp press"]).line) ?? Data())
        let answer = try #require(reply["result"])
        #expect(failed(answer) == false)
        #expect(text(answer).split(separator: "\n").count == 2 && text(answer).contains("\n= press <el>: press a button"))
        let unread = try HarnessJSON.decoder.decode(JSONValue.self, from: server.handle(call("do", ["lines": "help\npress\nhelp"]).line) ?? Data())
        let refused = try #require(unread["result"])
        #expect(failed(refused) == true && text(refused).hasSuffix(notRun) && text(refused).contains("\n! press needs an element"))
    }

    @Test func whatIsntReadySaysWhatTheUserMustDo() async throws {
        let run = try await serve(["Unpermitted", "Unshared", "Stopped"].map { call("look", ["app": $0]) })
        #expect(run.answers.map(failed) == [true, true, true])
        #expect(run.answers.map(text) == [
            "! Otto doesn't have Accessibility permission. Ask the user to run `otto doctor` and grant what it says is missing.",
            "! KDE didn't allow remote control. Run `otto permissions grant input` and allow it. Only the user can allow it; `otto doctor` says what else is missing.",
            "! The user stopped Test Agent. Ask them to resume it before trying again. Only they can, from Otto's menu or with `otto resume`; `otto doctor` says whether they have.",
        ])
    }

    @Test func anUnpairedCallerIsToldOnItsFirstCall() async throws {
        let run = try await serve([call("look", [:]), call("do", ["app": "Fixture", "lines": "look"])], gate: ClosedGate())
        #expect(run.answers.map(failed) == [true, true])
        for answer in run.answers {
            #expect(text(answer).hasPrefix("! Test Agent isn't allowed to use Otto: the user declined, or didn't answer the prompt within 2 minutes."))
            #expect(text(answer).hasSuffix("`otto doctor` says what they have allowed."))
        }
    }

    @Test func aMissingHelperIsToldOnTheFirstCall() throws {
        for error in [HarnessClientError.helperNotFound, .launchFailed("no"), .helperUnreachable(path: "/tmp/x", underlying: "refused")] {
            let server = MCPServer(open: { throw error }, note: { _ in })
            for made in [call("look", [:]), call("look", ["app": "Fixture"]), call("do", ["app": "Fixture", "lines": "press e1"]), call("see", ["app": "Fixture"])] {
                let reply = try HarnessJSON.decoder.decode(JSONValue.self, from: server.handle(made.line) ?? Data())
                let answer = try #require(reply["result"])
                #expect(failed(answer) == true)
                #expect(text(answer).hasPrefix("! Couldn't ") && text(answer).hasSuffix("Ask the user to run `otto doctor`, which checks how Otto is set up."))
            }
        }
    }

    @Test func aClosedConnectionGetsANewSessionAndTheLinesAgain() async throws {
        let requests = Requests()
        let connections = Mutex<[Int32]>([])
        let server = try standIn(requests) { descriptor in connections.withLock { $0.append(descriptor) } }
        defer { server.stop() }
        let path = server.path
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
            for descriptor in connections.withLock({ $0 }) { _ = shutdown(descriptor, Int32(SHUT_RDWR)) }
        }
        let run = try await serve([
            call("look", ["app": "Fixture"]),
            call("do", ["app": "Fixture", "lines": "look\nselect r2"], pause: 1.5),
        ]) { path }
        #expect(run.answers.map(text) == [listing, listing + "\n= ok"])
        #expect(run.answers.map(failed) == [false, false])
        #expect(count(requests, HelloMethod.name) == 2)
        #expect(count(requests, SnapshotMethod.name) == 2)
    }

    @Test func anActionInFlightWhenTheConnectionClosesIsNotRunAgain() async throws {
        let requests = Requests()
        let connections = Mutex<[Int32]>([])
        let server = try standIn(requests) { descriptor in connections.withLock { $0.append(descriptor) } }
        defer { server.stop() }
        let path = server.path
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) {
            for descriptor in connections.withLock({ $0 }) { _ = shutdown(descriptor, Int32(SHUT_RDWR)) }
        }
        let run = try await serve([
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
        #expect(count(requests, HelloMethod.name) == 2)
    }

    @Test func aReadInFlightWhenTheConnectionClosesRunsAgain() async throws {
        let requests = Requests()
        let connections = Mutex<[Int32]>([])
        let server = try standIn(requests) { descriptor in connections.withLock { $0.append(descriptor) } }
        defer { server.stop() }
        let path = server.path
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) {
            for descriptor in connections.withLock({ $0 }) { _ = shutdown(descriptor, Int32(SHUT_RDWR)) }
        }
        let run = try await serve([call("do", ["app": "Fixture", "lines": "look\nwait Slow\nselect r2"])]) { path }
        #expect(run.answers.map(text) == [[listing, #"= e8 text "Slow""#, "= ok"].joined(separator: "\n")])
        #expect(run.answers.map(failed) == [false])
        #expect(count(requests, WaitMethod.name) == 2)
        #expect(count(requests, HelloMethod.name) == 2)
    }

    @Test func launchStartsAnAppThatIsntRunning() async throws {
        let requests = Requests()
        let run = try await serve([call("do", ["app": "Gone", "lines": "launch\nlook"])], requests)
        #expect(run.answers.map(text) == [#"= launched; window "Fixture""# + "\n" + listing])
        #expect(run.answers.map(failed) == [false])
        let launch = try #require(requests.params(LaunchMethod.self).first)
        #expect(launch.app == "Gone" && !launch.activate && launch.timeout == 15)
    }

    @Test func aChangeThatLandsWhileTheNextCallsFirstLineRunsIsMarked() async throws {
        let run = try await serve([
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
        let run = try await serve([call("do", ["app": "Empty", "lines": "launch\nlook"])], requests)
        #expect(run.answers.map(text) == [#"= launched; window "Fixture""# + "\n" + listing])
        #expect(requests.params(LaunchMethod.self).map(\.app) == ["Empty"])
    }

    @Test func launchAsksARunningAppWithNoWindowToOpenOne() async throws {
        let requests = Requests()
        let run = try await serve([call("do", ["app": "Windowless", "lines": "launch"])], requests)
        #expect(run.answers.map(text) == [#"= already running; opened window "Untitled""#])
        #expect(run.answers.map(failed) == [false])
        #expect(requests.params(LaunchMethod.self).map(\.openWindow) == [true])
    }

    @Test func lookNamesTheAppsOtherWindows() async throws {
        let requests = Requests()
        let run = try await serve([
            call("look", ["app": "Notes"]),
            call("look", ["app": "Many"]),
            call("look", ["app": "Notes", "inside": "e2"]),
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
        let run = try await serve([call("do", ["app": "Closed", "lines": "launch\nlook"])], requests)
        #expect(run.answers.map(text) == [["= already running, with no window; a menu command may open one, like menu File > New", "! Closed has no windows. It may be closed, or a menu bar app."].joined(separator: "\n")])
        #expect(run.answers.map(failed) == [true])
        #expect(requests.params(LaunchMethod.self).map(\.app) == ["Closed"])
    }

    @Test func pressWithAKeysNameSendsTheKeyUnlessALabelIsExactlyThat() async throws {
        let requests = Requests()
        let run = try await serve([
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
        let run = try await serve([call("do", ["app": "Unsearchable", "lines": "press tab\nlook"])], requests)
        #expect(run.answers.map(text) == [[#"! tab is a key: write key tab, or press "tab" for an element with that label"#, notRun].joined(separator: "\n")])
        #expect(count(requests, ActMethod.name) == 0)
    }

    @Test func launchForARunningAppLaunchesNothing() async throws {
        let requests = Requests()
        let run = try await serve([call("do", ["app": "Fixture", "lines": "launch\nlook\n: launch"])], requests)
        #expect(run.answers.map(text) == [["= already running", listing, "= already running"].joined(separator: "\n")])
        #expect(requests.params(LaunchMethod.self).allSatisfy { $0 == LaunchMethod.Params(app: "Fixture", openWindow: true) })
    }

    @Test func launchForAnAppThatWasClosingStartsIt() async throws {
        let run = try await serve([call("do", ["app": "Closing", "lines": "launch"])])
        #expect(run.answers.map(text) == [#"= launched; window "Fixture""#])
    }

    @Test func aFailedLaunchStopsTheLinesBehindIt() async throws {
        let requests = Requests()
        let run = try await serve([call("do", ["app": "Broken", "lines": "launch\nlook"])], requests)
        #expect(run.answers.map(text) == [["! Couldn't start Broken.", notRun].joined(separator: "\n")])
        #expect(run.answers.map(failed) == [true])
        #expect(count(requests, SnapshotMethod.name) == 0)
    }

    @Test func anAppThatIsntRunningIsToldToLaunch() async throws {
        let run = try await serve([call("look", ["app": "Gone"]), call("see", ["app": "Gone"])])
        #expect(run.answers.map(failed) == [true, true])
        #expect(text(run.answers[0]) == "! No app matching “Gone” has an accessibility tree. Apps that do: Fixture. Start it with do and the line launch.")
        #expect(text(run.answers[1]) == text(run.answers[0]))
        let other = try await serve([call("do", ["app": "Fixture", "lines": "press x2"])])
        #expect(!text(other.answers[0]).contains("launch"))
    }
}

private let stood = " (read from where the list stood, not from its top: scroll it up and read again for anything above)"

@Suite struct DoLinesTests {
    /// The lines of what one `do` with `lines` answered, whether it failed, and what it asked of
    /// the helper.
    private func run(_ lines: String, app: String = "Fixture") async throws -> (lines: [String], failed: Bool?, requests: Requests) {
        let requests = Requests()
        let run = try await serve([call("do", ["app": app, "lines": lines])], requests)
        return (text(run.answers[0]).split(separator: "\n").map(String.init), failed(run.answers[0]), requests)
    }

    @Test func lookInsideAnElementNamedByItsLabel() async throws {
        let done = try await run("look \"Canvas\"\nlook e2")
        #expect(done.lines == [listing, listing])
        #expect(done.requests.params(ReadMethod.self).map(\.visible) == [true])
        #expect(done.requests.params(SnapshotMethod.self).map(\.root) == ["e9", "e2"])
    }

    @Test func findAsksForTheFormWritten() async throws {
        let done = try await run("find Tab\nfind button \"Tab\"\nfind Nothing", app: "Tabs")
        let both = #"= e4 button "Tab" (out of view) | e4 button "New Tab" (out of view)"#
        #expect(done.lines == [both, both, #"= nothing matches "Nothing""#])
        #expect(done.requests.params(FindMethod.self).map(\.role) == [nil, "button", nil])
        #expect(done.requests.params(FindMethod.self).allSatisfy { $0.limit == 20 && !$0.exact })
    }

    @Test func aTableReadWholeIsntScrolled() async throws {
        let done = try await run("read #table")
        #expect(done.lines == ["= Key; a; b"])
        #expect(count(done.requests, CollectMethod.name) == 0)
        #expect(done.requests.params(ReadMethod.self).first?.visible == nil)
    }

    @Test func aTableNotReadWholeIsScrolledToItsEnd() async throws {
        let done = try await run("read #long")
        #expect(done.lines == ["= 5 rows, to the end of the list\(stood): r1 Item 1; r2 Item 2; r3 Item 3; r4 Item 4; r5 Item 5"])
        let asked = done.requests.params(CollectMethod.self)
        #expect(asked.map(\.continue) == [nil, true, true])
        #expect(asked.allSatisfy { $0.item == ElementSelector(role: "row") && $0.within == "t2" && $0.until == nil })
    }

    @Test func aListThatShowsPartOfItselfIsScrolled() async throws {
        let done = try await run("read #feed")
        #expect(done.lines.first?.hasPrefix("= 5 items, to the end of the list\(stood): r1 Item 1;") == true)
        #expect(done.requests.params(CollectMethod.self).allSatisfy { $0.item.role == "AXGroup" && $0.within == "l1" })
    }

    @Test func aListWithNoGroupsIsReadByWhatItShows() async throws {
        let done = try await run("read #plain max 5")
        #expect(done.lines == ["= 1 text, to the end of the list\(stood): r1 Apple"])
        #expect(done.requests.params(CollectMethod.self).map(\.item.role) == ["AXGroup", "AXStaticText"])
    }

    @Test func aListReadFromItsTopSaysNothingOfWhereItStarted() async throws {
        let done = try await run("read #hidden max 2")
        #expect(done.lines == ["= 1 item, to the end of the list: r1 Apple"])
        #expect(done.requests.params(ActMethod.self).map(\.action) == [.scrollTo])
    }

    @Test func selectWithAnOptionAndChooseFile() async throws {
        let done = try await run("select \"Size\" Extra large\nselect k3 \"Small \"\nselect \"notes.txt\"\nchoose-file ~/Pictures/my photo.png")
        #expect(done.failed == false)
        let asked = done.requests.params(ActMethod.self)
        #expect(asked.map(\.action) == [.select, .select, .select, .chooseFile])
        #expect(asked.map(\.option) == ["Extra large", "Small ", nil, nil])
        #expect(asked.map(\.value) == [nil, nil, nil, "~/Pictures/my photo.png"])
        #expect(asked[0].element == ElementSelector(text: "Size") && asked[3].element == nil)
    }

    @Test func anElementItsRefStillReachesCanBeGone() async throws {
        let done = try await run("expect k9 gone\nexpect k9 enabled within 0.1")
        #expect(done.lines == ["= gone", "! nothing matches k9 (waited 0.1 s)"])
        #expect(done.requests.params(FindMethod.self).first?.text == "Closed")
    }

    @Test func untilAndMaxScrollAnyList() async throws {
        let done = try await run("read #table until Total max 1\nread \"Notes\" max 3\nlook")
        #expect(done.lines == [
            "= 1 row, with maybe more below; read <el> more goes on\(stood): r1 Item 1",
            #"! until and max go with a list or a table, and "Notes" holds none; read it without them"#, notRun,
        ])
        #expect(done.requests.params(CollectMethod.self).first?.until == "Total")
        #expect(done.requests.params(ReadMethod.self).map(\.visible) == [true, true])
    }

    @Test func readPage() async throws {
        let done = try await run("read page")
        #expect(done.lines == [#"= Body\ntext"#])
        #expect(done.requests.params(ReadMethod.self).first?.page == true && done.requests.params(ReadMethod.self).first?.element == nil)
    }

    @Test func waitForAnElementToGo() async throws {
        let done = try await run("wait gone button \"Saved\" within 3\nwait gone Loading")
        #expect(done.lines == ["= gone; it wasn't there at the first look", #"! "Loading" is still there after 10 s"#])
        let asked = done.requests.params(WaitMethod.self)
        #expect(asked.map(\.gone) == [true, true] && asked.map(\.timeout) == [3, 10] && asked.map(\.element.role) == ["button", nil])
    }

    @Test func expectWaitsForTheState() async throws {
        let done = try await run("expect switch \"Wi-Fi\" on\nexpect #wifi off within 0.1\nlook")
        #expect(done.lines == [#"= e4 switch "Wi-Fi" on"#, #"! e4 switch "Wi-Fi" on is on (waited 0.1 s)"#, notRun])
        #expect(done.failed == true)
        #expect(done.requests.params(FindMethod.self).count >= 3)
        let gone = try await run("expect \"Nothing\" gone\nexpect e5 enabled\nexpect \"Nothing\" visible within 0.1")
        #expect(gone.lines == ["= gone", "= e5 textarea", #"! nothing matches "Nothing" (waited 0.1 s)"#])
    }

    @Test func theNewActions() async throws {
        let done = try await run("focus #name\nscroll-to \"Row 9\"\npaste a b\nreload")
        #expect(done.lines == ["= ok", "= ok", "= ok", "= ok"])
        let acts = done.requests.params(ActMethod.self)
        #expect(acts.map(\.action) == [.focus, .scrollTo, .paste, .key])
        #expect(acts.map(\.value) == [nil, nil, "a b", Lines.shortcutKey + "+r"])
        #expect(acts.map(\.element) == [ElementSelector(identifier: "name"), ElementSelector(text: "Row 9"), nil, nil])
    }

    @Test func theNewPointerLines() async throws {
        let done = try await run("hover \"Help\" 2\nsee\nlong-press 10,20\nswipe e1 up 50\nclick cmd e1\nscroll real e1 down\ndrag opt e1 to #bin")
        #expect(done.lines.filter { $0 == "= ok" }.count == 6)
        let sent = done.requests.params(PointerMethod.self)
        #expect(sent.map(\.action) == [.hover, .longPress, .swipe, .click, .scroll, .drag])
        #expect(sent[0].hold == 2 && sent[1].hold == 1 && sent[1].point == Point(x: 10.5, y: 20.5))
        #expect(sent[2].dx == 0 && sent[2].dy == -50 && sent[2].duration == 0.3)
        #expect(sent[3].modifiers == ["cmd"] && sent[3].real == nil && sent[4].real == true && sent[4].dy == -300)
        #expect(sent[5].modifiers == ["opt"] && sent[5].to == ElementSelector(identifier: "bin"))
    }

    @Test func menusWindowsAndTheClipboard() async throws {
        let done = try await run(
            "menus\nmenus File > Open Recent\nmenus extras > Wi-Fi\nmenu extras > Wi-Fi > Off\nwindows\nwindow move 5,6\nwindow resize 70x80\nclipboard"
        )
        #expect(done.lines == ["= New ⌘N", "= New ⌘N", "= New ⌘N", "= ok", #"= 7 "Fixture" 400x300 at 0,0 focused main"#, "= ok", "= ok", "= copied"])
        let menus = done.requests.params(MenuMethod.self)
        #expect(menus.map(\.path) == [[], ["File", "Open Recent"], ["Wi-Fi"]] && menus.map(\.extras) == [nil, nil, true])
        #expect(done.requests.params(MenuSelectMethod.self).first.map { $0.path == ["Wi-Fi", "Off"] && $0.extras == true } == true)
        let windows = done.requests.params(WindowActionMethod.self)
        #expect(windows[0].x == 5 && windows[0].y == 6 && windows[0].width == nil)
        #expect(windows[1].width == 70 && windows[1].height == 80 && windows[1].x == nil)
    }

    @Test func aReadThatWouldCutTheRunningActionWaitsForItsEnd() async throws {
        let done = try await run("press e1\nwindows")
        #expect(done.lines == [#"= k1 text "0" → "1""#, #"~ k1 text "0" → "2""#, #"= 7 "Fixture" 400x300 at 0,0 focused main"#])
    }

    @Test func tabsByTitleAndClosingOne() async throws {
        let done = try await run("tabs\ntab Inbox\ntab t9\nclose-tab \"inb\"\nclose-tab t9")
        #expect(done.lines == [
            #"= t8 tab "Inbox" | t9 tab "Other" selected | showing https://example.com"#, "= ok", "= ok", "= ok",
            #"= closed tab "Other"; “Inbox” shows now."#,
        ])
        #expect(done.requests.params(ActMethod.self).map(\.element?.ref) == ["t8", "t9", "b8"])
        #expect(done.requests.params(CloseTabMethod.self).map(\.tab) == ["t9"])
        #expect(count(done.requests, TabsMethod.name) == 5)
        let none = try await run("tab Archive\nlook")
        #expect(none.lines == [#"! no tab matches "Archive"; there are t8 tab "Inbox"; t9 tab "Other" selected"#, notRun])
    }

    @Test func launchWithOptionsAlwaysLaunches() async throws {
        let done = try await run("launch /tmp/a.txt https://a.com appearance=dark arg=-x\nlook\nlaunch new")
        #expect(done.lines == ["= launched; window \"Fixture\"", listing, "= launched another copy, pid 1; window \"Fixture\""])
        let launches = done.requests.params(LaunchMethod.self)
        #expect(launches.first?.open == ["/tmp/a.txt", "https://a.com"] && launches.first?.appearance == "dark" && launches.first?.arguments == ["-x"])
        #expect(launches.first?.openWindow == nil && launches.last?.newInstance == true && launches.last?.openWindow == true)
    }

    @Test func filesOpenInTheWindowTheCallNames() async throws {
        let requests = Requests()
        _ = try await serve([call("do", ["app": "Notes", "window": "Other", "lines": "launch /tmp/a.txt"])], requests)
        #expect(requests.params(LaunchMethod.self).map(\.window) == [8])
    }

    @Test func aMalformedLaunchIsAFailedLine() async throws {
        let done = try await run("look\nlaunch Notes\nlook")
        #expect(done.lines.count == 3 && done.lines[1].hasPrefix("! launch starts the app the lines are for") && done.lines[2] == notRun)
        #expect(count(done.requests, LaunchMethod.name) == 0)
    }

    @Test func quitFailsWhenTheAppStays() async throws {
        let done = try await run("quit force\nquit\nlook")
        #expect(done.lines == ["= Fixture quit.", "! Fixture is still running; it may be asking to save changes. look shows what it asks; quit force kills it, and unsaved work is lost.", notRun])
        #expect(done.requests.params(QuitMethod.self).map(\.force) == [true, false])
    }

    @Test func recording() async throws {
        let done = try await run("record start /tmp/a.mov max=5\nrecord start\nrecord stop rec-1")
        #expect(done.lines.first == "= recording rec-1 to /tmp/a.mov; record stop ends it")
        #expect(done.lines.last == "= rec-1: /tmp/a.mov (2 s, 10 bytes)")
        let started = done.requests.params(RecordStartMethod.self)
        #expect(started.map(\.maxSeconds) == [5, 600])
        #expect(started.last?.path.hasSuffix(".mov") == true && started.last?.path.contains("Fixture-") == true)
        #expect(done.requests.params(RecordStopMethod.self).map(\.id) == ["rec-1"])
    }

    @Test func aDeviceIsTheOneNamedAsTheApp() async throws {
        let done = try await run("device button home", app: "sim:iPhone 18")
        #expect(done.lines == ["= button done | one | two"])
        #expect(done.requests.params(SimulatorMethod.self) == [.init(action: .button, device: "iPhone 18", button: .home)])
        let other = try await run("device boot\nlook")
        #expect(other.lines.first?.hasPrefix("! device works on the device named as the app: sim:<device>") == true && other.lines.last == notRun)
        let listed = try await serve([call("do", ["lines": "device list"])])
        #expect(text(listed.answers[0]) == "= simulators, as app sim:<name>: list done | one | two | Android, as app android:<name>: adb isn't installed")
        let unknown = try await run("build status build-0")
        #expect(unknown.lines == ["! No build build-0 in this session."])
    }

    @Test func helpInsideDo() async throws {
        let done = try await run("help\nhelp wait\nhelp dance")
        #expect(done.lines.count == 3)
        #expect(done.lines[0].hasPrefix("= look: list the window, each element as") && done.lines[0].contains(" | close-tab <el>: close a tab | "))
        #expect(done.lines[1].hasPrefix("= wait [gone] <text>: ") && done.lines[1].contains("example: wait gone"))
        #expect(done.lines[2].hasPrefix("! \"dance\" isn't a command"))
    }

    @Test func closeTabTakesOnlyATabAndOnlyItsCloseButton() async throws {
        let button = try await run("close-tab k5")
        #expect(button.lines == [#"! k5 isn't a tab of this window; there are t8 tab "Inbox"; t9 tab "Other" selected"#])
        let named = try await run("close-tab #anything")
        #expect(named.lines.first?.hasPrefix("! e5 isn't a tab of this window") == true)
        let muted = try await run("close-tab t9")
        #expect(count(muted.requests, CloseTabMethod.name) == 1)
        for done in [button, named, muted] { #expect(count(done.requests, ActMethod.name) == 0) }
    }

    @Test func theOnlyTabOfAWindowShowsAlreadyAndIsNotClosed() async throws {
        let done = try await run("tab Other\nclose-tab t9\nlook", app: "Single")
        #expect(done.lines == [
            #"= t9 tab "Other" selected; it is the window's only tab"#,
            #"! t9 tab "Other" selected is the window's only tab, and the window would close with it: window close does that"#, notRun,
        ])
        #expect(count(done.requests, ActMethod.name) == 0 && count(done.requests, CloseTabMethod.name) == 0)
    }

    @Test func aRefIsLookedForInItsOwnWindow() async throws {
        let done = try await run("expect k8 visible within 0.1\nlook")
        #expect(done.lines.first?.contains("nothing matches") == false)
        #expect(done.requests.params(FindMethod.self).allSatisfy { $0.target.window == 8 && $0.text == "Loose text" })
        let here = try await run("expect k8 enabled\nexpect k7 gone\nwait gone k7\nexpect k6 gone\nwait gone k6")
        #expect(here.lines == [#"= k8 text "Loose text""#, "= gone", "= gone", "= gone", "= gone"])
        let stays = try await run("expect k8 gone within 0.1")
        #expect(stays.lines == [#"! still there: k8 text "Loose text" (waited 0.1 s)"#])
    }

    @Test func aListThatMayNotBeScrolledIsGivenAsFarAsItWasRead() async throws {
        let done = try await run("read #locked\nread #locked max 9")
        #expect(done.lines.first?.hasPrefix("= part (note:") == true)
        #expect(done.lines.first?.hasSuffix("(note: this is only part of the list, which couldn't be scrolled: Fixture is read-only)") == true)
        #expect(done.lines.last == "! Fixture is read-only.")
    }

    @Test func readMoreGoesOnWhereTheLastReadStopped() async throws {
        let done = try await run("read #table max 2\nread #table more max 2\nread #table more\nread #table more")
        #expect(done.lines == [
            "= 2 rows, with maybe more below; read <el> more goes on\(stood): r1 Item 1; r2 Item 2",
            "= 2 rows, with maybe more below; read <el> more goes on: r3 Item 3; r4 Item 4", "= 1 row, to the end of the list: r5 Item 5",
            "= nothing more: the list was read to its end",
        ])
        #expect(done.requests.params(CollectMethod.self).map(\.continue) == [nil, true, true, true])
        let early = try await run("read #table more")
        #expect(early.lines == ["! there is no read of #table to go on from: write read #table first, with until or max for a part of it"])
    }

    @Test func aDragHoldsAsLongAsItIsTold() async throws {
        let done = try await run("drag e1 to e2 hold 2\ndrag e1 to e2")
        #expect(done.requests.params(PointerMethod.self).map(\.hold) == [2, 0.3])
    }

    @Test func aPlainReadOfAListTheHelperGaveWholeHasNoNote() async throws {
        let done = try await run("read #plain")
        #expect(done.lines == ["= part"])
        #expect(count(done.requests, CollectMethod.name) == 0)
    }

    @Test func aPagesItemsAreCountedInThePage() async throws {
        let done = try await run("read page max 2", app: "Web")
        #expect(done.lines.first?.hasPrefix("= 2 articles,") == true)
        #expect(done.requests.params(CollectMethod.self).map(\.item.role) == ["article"])
    }

    @Test func aPointBelongsToItsWindowsPicture() async throws {
        let requests = Requests()
        let run = try await serve([
            call("see", ["app": "Fixture", "on": "e9"]),
            call("look", ["app": "Notes"]),
            call("do", ["app": "Fixture", "lines": "click 100,50"]),
            call("do", ["app": "Notes", "window": "Other", "lines": "click 100,50\nlook"]),
        ], requests)
        #expect(text(run.answers[2]) == "= ok")
        let clicks = requests.params(PointerMethod.self)
        #expect(clicks.map(\.point) == [Point(x: 211, y: 121)] && clicks.map(\.target.window) == [7])
        #expect(text(run.answers[3]).hasPrefix("! 100,50 is a pixel of a picture, and none of this window has been taken: take one with see"))
        #expect(text(run.answers[3]).hasSuffix(notRun))
    }

    @Test func aPictureOfTheFocusedWindowServesTheWindowNamed() async throws {
        let requests = Requests()
        _ = try await serve([
            call("see", ["app": "Fixture", "on": "e9"]), call("do", ["app": "Fixture", "window": "Fixture", "lines": "click 100,50"]),
        ], requests)
        #expect(requests.params(PointerMethod.self).map(\.point) == [Point(x: 211, y: 121)])
    }

    @Test func aLaunchIsntSentTwice() async throws {
        let requests = Requests()
        let connections = Mutex<[Int32]>([])
        let server = try standIn(requests) { descriptor in connections.withLock { $0.append(descriptor) } }
        defer { server.stop() }
        let path = server.path
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) {
            for descriptor in connections.withLock({ $0 }) { _ = shutdown(descriptor, Int32(SHUT_RDWR)) }
        }
        let run = try await serve([call("do", ["app": "Sluggish", "lines": "launch new\nlook"])]) { path }
        #expect(text(run.answers[0]) == "! Lost the connection to the helper while launching, so it may or may not have launched; look before writing it again.\n" + notRun)
        #expect(count(requests, LaunchMethod.name) == 1)
    }

    @Test func textInThePixelsIsAnsweredWithPoints() async throws {
        let done = try await run("find ocr Drawn\nclick 211,101\nfind ocr Missing")
        #expect(done.lines == [#"= "Drawn" at 211,101 in "Drawn here""#, "= ok", #"= no text drawn in the window holds "Missing""#])
        #expect(done.requests.params(FindMethod.self).first?.ocr == true)
        #expect(done.requests.params(PointerMethod.self).first?.point == Point(x: 211.5, y: 101.5))
    }

    @Test func waitingForTextInThePixels() async throws {
        let done = try await run("wait ocr Total within 5\nclick 111,61\nwait ocr \"Never \"")
        #expect(done.lines == [
            #"= "Total" at 111,61 in "Total 42""#, "= ok", #"! "Never " wasn't drawn in the window in 2 s; the last text read there was "Name | Sum 42""#,
        ])
        let asked = done.requests.params(WaitMethod.self)
        #expect(asked.map(\.element) == [ElementSelector(text: "Total", ocr: true), ElementSelector(text: "Never ", ocr: true)])
        #expect(asked.map(\.timeout) == [5, 10] && asked.allSatisfy { !$0.gone })
        #expect(done.requests.params(PointerMethod.self).first?.point == Point(x: 111.5, y: 61.5))
    }

    @Test func realTypingAndARealClickOnAnExtra() async throws {
        let done = try await run("type real \"a\\nb\"\ntype real thing\nmenu real extras > Timer > Start\nmenu extras > Timer")
        #expect(done.lines == ["= ok", "= ok", "= ok", "= ok"])
        let typed = done.requests.params(ActMethod.self)
        #expect(typed.map(\.action) == [.type, .type] && typed.map(\.value) == ["a\nb", "real thing"] && typed.map(\.real) == [true, false])
        let chosen = done.requests.params(MenuSelectMethod.self)
        #expect(chosen.map(\.path) == [["Timer", "Start"], ["Timer"]] && chosen.map(\.extras) == [true, true] && chosen.map(\.real) == [true, nil])
    }

    @Test func aRealKeyAndADropElsewhere() async throws {
        let done = try await run("key real cmd+s\ndrag e1 to \"Trash\" in Other\ndrag e1 to e2 in Fixture\ndrag e1 to e2 in 8", app: "Notes")
        #expect(done.lines == ["= ok", "= ok", "= ok", "= ok"])
        #expect(done.requests.params(ActMethod.self).first.map { $0.real && $0.action == .key && $0.value == "cmd+s" } == true)
        #expect(done.requests.params(PointerMethod.self).map(\.toTarget) == [Target(app: "Notes", window: 8), Target(app: "Notes", window: 7), Target(app: "1", window: 8)])
        let app = try await run("drag e1 to e2 in Many\ndrag e1 to e2 in Gone")
        #expect(app.requests.params(PointerMethod.self).map(\.toTarget) == [Target(app: "Many")])
        #expect(app.lines.last == #"! no window here and no running app with a window is called "Gone""#)
    }
}
