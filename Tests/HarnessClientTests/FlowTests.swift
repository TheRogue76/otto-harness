import Foundation
@testable import HarnessClient
import HarnessProtocol
import Testing

/// Answers helper calls from a closure, recording what was asked.
private final class FakeHelper: HarnessCalling, @unchecked Sendable {
    var calls: [(method: String, params: JSONValue)] = []
    let answer: (String, JSONValue, Int) throws -> JSONValue

    init(answer: @escaping (String, JSONValue, Int) throws -> JSONValue) {
        self.answer = answer
    }

    func call<M: RPCMethod>(_ method: M.Type, _ params: M.Params, timeout: TimeInterval?) throws -> M.Result {
        let encoded = try JSONValue(encoding: params)
        calls.append((M.name, encoded))
        let count = calls.filter { $0.method == M.name }.count
        return try answer(M.name, encoded, count).decode(as: M.Result.self)
    }
}

private let app = AppRef(name: "Calculator", bundleIdentifier: "com.apple.calculator", pid: 7)
private let window = WindowInfo(
    id: 1, app: app, title: "Calculator", frame: Rect(x: 0, y: 0, width: 200, height: 300), onScreen: true,
    minimized: false, focused: true, main: true, subrole: nil, hasSheet: false
)

private func actionResult() throws -> JSONValue {
    try JSONValue(encoding: ActionResult(app: app, window: window, element: nil, performed: "pressed", via: "AX"))
}

private func found(_ nodes: [UINode]) throws -> JSONValue {
    try JSONValue(encoding: FindMethod.Result(window: window, matches: nodes.map { .init(node: $0, path: []) }, notices: []))
}

private func display(_ value: String) -> UINode {
    UINode(ref: "b5", role: "AXStaticText", value: value, hit: Point(x: 10, y: 10))
}

private func message(_ yaml: String) -> String? {
    do {
        _ = try FlowParser.parse(yaml)
        return nil
    } catch {
        return (error as? FlowError)?.description
    }
}

private func commands(_ steps: [FlowStep]) -> [Lines.Command] {
    steps.compactMap { step in
        if case .line(_, let command) = step.action { return command }
        return nil
    }
}

private func run(_ flow: Flow, _ helper: FakeHelper) -> FlowResult {
    FlowRunner(caller: helper, artifactsRoot: NSTemporaryDirectory() + "step5-tests").run(flow)
}

struct FlowParserTests {
    @Test func aStepIsALineToItsEnd() throws {
        let flow = try FlowParser.parse("""
        name: Multiply
        app: Calculator
        vars:
          digit: "4"
        steps:
          # A comment has a line of its own.
          - press #AllClear
          - type 3${digit}
          - expect #note "Note: it's #1"
          - 'press "Save"'
          - "key cmd+s"

          - click right #canvas
        teardown:
          - quit
        """, overrides: ["digit": "5"])
        #expect(flow.name == "Multiply")
        #expect(commands(flow.steps) == [
            .act(.press, element: .identifier("AllClear"), text: nil), .act(.type, element: nil, text: "35"),
            .expect(.identifier("note"), HarnessClient.Expectation(value: "Note: it's #1")), .act(.press, element: .label("Save"), text: nil),
            .act(.key, element: nil, text: "cmd+s"), .click(.rightClick, .element(.identifier("canvas")), real: false),
        ])
        #expect(flow.steps.map(\.summary) == [
            "press #AllClear", "type (2 characters)", #"expect #note "Note: it's #1""#, #"press "Save""#, "key cmd+s", "click right #canvas",
        ])
        #expect(commands(flow.teardown) == [.quit(force: false)])
    }

    @Test func aStepThatNeedsMoreIsAMapping() throws {
        let flow = try FlowParser.parse("""
        app: test-app
        setup:
          - do: launch new arg="--folder=/tmp/a b"
            app: Harness Fixture
            as: test-app
          - shell: |
              cat <<X
              - press #nothing
              X
            platform: linux
        steps:
          - do: press #delete
            only_if: #delete
            window: New message
          - { do: 'press "OK"', only_if: '"OK"', platform: [macos, linux] }
          - do: window activate
            refused: true
          - do: see
            as: other-desktop
        teardown:
          - do: quit
            if_launched: true
        """)
        #expect(flow.setup[0].app == "Harness Fixture" && flow.setup[0].name == "test-app")
        #expect(flow.setup[0].summary == #"launch new arg="--folder=/tmp/a b" as test-app"#)
        #expect(flow.setup[1].action == .shell("cat <<X\n- press #nothing\nX\n") && flow.setup[1].platforms == ["linux"])
        #expect(flow.steps[0].onlyIf == .identifier("delete") && flow.steps[0].window == "New message")
        #expect(flow.steps[0].summary == "press #delete (only if #delete)")
        #expect(flow.steps[1].onlyIf == .label("OK") && flow.steps[1].platforms == ["macos", "linux"])
        #expect(flow.steps[2].mustBeRefused && flow.steps[2].summary == "window activate (must be refused)")
        #expect(flow.steps[3].name == "other-desktop")
        #expect(flow.teardown[0].onlyIfLaunched)
    }

    @Test func aLineIsReadWholeHoweverTheFileIsLaidOut() throws {
        let save = Lines.Command.act(.press, element: .identifier("save"), text: nil)
        for text in [
            "app: X\nsteps:\n- press #save\n", "app: X\nsteps:\n  -   press #save\n", "app: X\nsteps:\n  -\tpress #save\n", "app: X\nsteps :\n  - press #save\n",
            "app: X\n\"steps\":\n  - press #save\n", "app: X\n'steps':   \n  - press #save  \n", "  app: X\n  steps:\n    - press #save\n", "---\napp: X\nsteps:\n  - press #save\n",
            "app: X\nsteps:\n  - do:\tpress #save\n", "app: X\nsteps:\n  -\n    do: press #save\n", "app: X\nsteps:\n  -\n    # why\n    platform: [macos, linux]\n    do: press #save\n",
            "app: X\nsteps:\n  - \"do\": press #save\n", "app: X\nsteps:\n  - >-\n    press #save\n", "app: X\nsteps:\n  - do: >-\n      press\n      #save\n",
            "app: X\r\nsteps:\r\n  - press #save\r\n", "app: X\nsteps:\n  - 'press #save'\n", "app: X\nsteps:\n  - { do: 'press #save', platform: [macos,\n      linux] }\n",
        ] {
            #expect(try commands(FlowParser.parse(text).steps) == [save], "\(text)")
        }
        let shell = try FlowParser.parse("app: X\nsteps:\n  - shell: |\n      ls # all\n      - press #x\n  - press #save\n  - do: type a\n    only_if: #save\n")
        #expect(shell.steps[0].action == .shell("ls # all\n- press #x\n") && commands(shell.steps).first == save && shell.steps[2].onlyIf == .identifier("save"))
    }

    @Test func whatYAMLWouldCutIsRefusedWithItsLine() {
        for text in [
            "app: X\nsteps:\n  - shell: ls # all\n", "app: X\nsteps:\n  - shell: grep \" #\" a\n", "app: X\nsteps:\n  - !!str press #save\n", "app: X\nsteps:\n  - &a press #save\n",
            "app: X\nsteps:\n  - \"wait 1\" # a while\n",
        ] {
            #expect(message(text)?.hasPrefix("line 3: YAML takes what follows the # for a comment") == true, "\(text): \(message(text) ?? "read")")
        }
        #expect(message("app: X\nsteps:\n  - do: wait 1\n    platform: linux # there\n")?.hasPrefix("line 4: YAML") == true)
        #expect(message("app: X\nsteps:\n\t- press #save\n")?.hasPrefix("line 3 is indented with a tab") == true)
    }

    @Test func aGuardThatCantBeReadIsRefused() throws {
        func guarded(_ text: String) -> String { "app: X\nsteps:\n  - do: press #a\n    only_if: \(text)\n" }
        for text in ["buton \"Delete\"", "Delete", "\"button \\\"Delete\\\"\"", "\"\"", "button \"Delete\" now", "k12", "#", "~"] {
            #expect(message(guarded(text))?.contains("`only_if") == true, "\(text)")
        }
        let read: [(String, Lines.Target)] = [
            ("\"Delete\"", .label("Delete")), ("menuitem exactly \"Delete\"", .exactly("Delete", role: "menuitem")), ("window", .kind("window")), ("'\"Delete\"'", .label("Delete")),
            ("ocr \"Total\"", .drawn("Total")), ("\"Delete #1\"", .label("Delete #1")),
        ]
        for (text, target) in read { #expect(try FlowParser.parse(guarded(text)).steps[0].onlyIf == target, "\(text)") }
        #expect(message("app: X\nsteps:\n  - { do: 'press #a', only_if: \"Delete\" }\n")?.contains("isn't an element as a line names one") == true)
    }

    @Test func whatIsNamedAndEmptyIsRefused() {
        for key in ["app", "window", "as"] {
            #expect(message("app: X\nvars:\n  id: \"\"\nsteps:\n  - do: launch new\n    \(key): \"${id}\"\n")?.contains("`\(key)` is there and empty") == true, "\(key)")
        }
        #expect(message("app: \"\"\nsteps:\n  - press #a\n") == "`app` is there and empty")
    }

    @Test func aValueInQuotesStaysWhatItIs() throws {
        let odd = #"a "b" \ c"#
        let flow = try FlowParser.parse("""
        app: X
        steps:
          - type real "${text}"
          - expect "${text}" "${text}"
          - type ${text}
          - set #a "x\\"${text}"
          - 'press "${text}"'
          - shell: echo '${text}'
        """, overrides: ["text": odd])
        #expect(commands(flow.steps) == [
            .real(.type, odd), .expect(.label(odd), HarnessClient.Expectation(value: odd)), .act(.type, element: nil, text: odd),
            .act(.setValue, element: .identifier("a"), text: "x\"" + odd), .act(.press, element: .label(odd), text: nil),
        ])
        #expect(flow.steps.last?.action == .shell("echo '\(odd)'"))
    }

    @Test func aShellStepsGuardLooksWhereItSays() throws {
        let helper = FakeHelper { method, params, _ in try found(method == FindMethod.name && params["target"]?["app"]?.stringValue == "Other" ? [display("1")] : []) }
        let flow = try FlowParser.parse("app: X\nsteps:\n  - shell: exit 0\n    app: Other\n    window: 9\n    only_if: #a\n  - shell: exit 1\n    only_if: #a\n")
        let result = run(flow, helper)
        #expect(result.steps.map(\.status) == [.passed, .skipped])
        #expect(helper.calls.first?.params["target"]?["window"]?.numberValue == 9)
        #expect(message("app: X\nsteps:\n  - shell: ls\n    app: Other\n")?.contains("`app` beside `shell` says where `only_if` looks") == true)
        #expect(message("steps:\n  - shell: ls\n    only_if: #a\n")?.contains("`only_if` needs an app") == true)
    }

    @Test func mistakesSayWhereAndWhy() {
        #expect(message("app: X\nsteps:\n  - press\n") == #"step 1 in steps: `press`: press needs an element: "# + Lines.elementNeeded)
        #expect(message("app: X\nsteps:\n  - wait 1\n  - pres #save\n")?.hasPrefix(#"step 2 in steps: `pres #save`: "pres" isn't a command; did you mean press? The commands are look, "#) == true)
        #expect(message("app: X\nsteps:\n  - press #save # now\n")?.contains("press takes one element; nothing goes after #save") == true)
        #expect(message("steps:\n  - press #save\n")?.contains("say which app") == true)
        #expect(message("app: X\nsteps:\n  - type ${secret}\n")?.contains("unknown variable `${secret}`") == true)
        #expect(message("app: X\nvars:\n  text_1: null\nsteps:\n  - type ${text_1}\n")?.contains("pass --var text_1=") == true)
        #expect(message("app: X\nstep:\n  - press #save\n")?.contains("unknown key `step`") == true)
        #expect(message("app: X\nsteps: []\n")?.contains("no `steps`") == true)
        #expect(message("app: X\nsteps:\n  - do: press #a\n    timeout: 3\n")?.contains("unknown key `timeout`; beside `do` or `shell` a step takes app, as, if_launched, only_if, platform, refused, window") == true)
        #expect(message("app: X\nsteps:\n  - do: press #a\n    as: b\n")?.contains("`as` names the copy") == true)
        #expect(message("app: X\nsteps:\n  - do: press #a\n    if_launched: true\n")?.contains("`if_launched` goes with quit") == true)
        #expect(message("app: X\nsteps:\n  - shell: ls\n    refused: true\n")?.contains("`refused` goes with a line") == true)
        #expect(message("app: X\nsteps:\n  - do: press #a\n    only_if: button \"Save\n")?.contains("isn't an element as a line names one") == true)
    }

    @Test func aFlowWrittenForAnOlderVersionSaysHowTheyAreWrittenNow() {
        for step in ["press: { id: OK }", "launch: Notes", "menu: [File, Save]", "wait: { seconds: 2 }"] {
            #expect(message("app: X\nsteps:\n  - \(step)\n") == "step 1 in steps: " + FlowParser.stepsAreLines, "\(step)")
        }
        #expect(FlowParser.stepsAreLines.contains("since Otto 3") && FlowParser.stepsAreLines.contains("docs/moving-to-3.md#flows"))
    }

    @Test func variablesCanUseOtherVariables() throws {
        let flow = try FlowParser.parse("app: X\nvars:\n  folder: \"${home}/sandbox\"\n  file: \"${folder}/a.txt\"\nsteps:\n  - type ${file}\n")
        #expect(commands(flow.steps) == [.act(.type, element: nil, text: HarnessPaths.homeDirectory + "/sandbox/a.txt")])
        #expect(throws: FlowError.self) { try FlowParser.parse("app: X\nvars:\n  a: \"${b}\"\n  b: \"${a}\"\nsteps:\n  - type ${a}\n") }
    }

    @Test func flowDirIsAbsolute() throws {
        let flow = try FlowParser.parse("app: X\nsteps:\n  - type ${flow_dir}\n", path: "flows/tier-c/page.yaml")
        guard case .act(.type, _, let value?)? = commands(flow.steps).first else {
            Issue.record("expected a type line")
            return
        }
        #expect(value.hasPrefix("/") && value.hasSuffix("/flows/tier-c"))
    }

    @Test func readsTheRunScopedPolicy() throws {
        let flow = try FlowParser.parse("app: Mail\nprivate: true\npolicy:\n  read_only: [Mail, Messages]\nsteps:\n  - expect outline\n")
        #expect(flow.isPrivate)
        #expect(flow.restrictions == PolicyRestrictions(readOnly: ["Mail", "Messages"]))
    }
}

struct FlowRunnerTests {
    @Test func expectWaitsForTheValue() throws {
        let helper = FakeHelper { method, _, count in
            method == FindMethod.name ? try found([display(count < 3 ? "\u{200E}40" : "\u{200E}408")]) : try actionResult()
        }
        let result = run(try FlowParser.parse("app: Calculator\nsteps:\n  - press #Equals\n  - expect text \"40\" \"408\"\n"), helper)
        #expect(result.passed)
        #expect(helper.calls.filter { $0.method == FindMethod.name }.count == 3)
    }

    @Test func stepsAndFlowsCanBeForOnePlatform() throws {
        let other = FlowRunner.platform == "linux" ? "macos" : "linux"
        let helper = FakeHelper { _, _, _ in try actionResult() }
        let flow = try FlowParser.parse("app: Calculator\nsteps:\n  - press #A\n  - do: press #B\n    platform: \(other)\n  - do: press #C\n    platform: [macos, linux]\n")
        #expect(flow.steps[1].summary.hasSuffix("(\(other) only)"))
        let result = run(flow, helper)
        #expect(result.passed)
        #expect(result.steps.map(\.status) == [.passed, .skipped, .passed])
        #expect(result.steps[1].message == "runs only on \(other)")

        let skipped = run(try FlowParser.parse("app: Calculator\nplatforms: [\(other)]\nsteps:\n  - press #A\n"), helper)
        #expect(skipped.passed && skipped.skipped == "runs only on \(other)" && skipped.steps.isEmpty)
        #expect(helper.calls.count == 2)
        #expect(JUnitReport.xml([skipped]).contains(#"<skipped message="runs only on \#(other)"/>"#))

        #expect(throws: FlowError.self) { try FlowParser.parse("app: X\nplatforms: windows\nsteps:\n  - press #A\n") }
        #expect(throws: FlowError.self) { try FlowParser.parse("app: X\nsteps:\n  - do: press #A\n    platform: [beos]\n") }
    }

    @Test func aFlowSkipsWhileTheUsersCopyOfAnAppRuns() throws {
        let flow = try FlowParser.parse("app: Spotify\nskip_if_running: [Spotify]\nsteps:\n  - press \"Search\"\n")
        #expect(flow.skipIfRunning == ["Spotify"])
        func run(_ names: [String]) throws -> (FlowResult, [String]) {
            let helper = FakeHelper { method, _, _ in
                guard method == AppsMethod.name else { return try actionResult() }
                let apps = names.enumerated().map {
                    AppsMethod.App(name: $1, bundleIdentifier: nil, pid: Int32($0 + 1), active: false, hidden: false, activationPolicy: "regular", windowCount: 0)
                }
                return try JSONValue(encoding: AppsMethod.Result(apps: apps))
            }
            let result = FlowRunner(caller: helper, artifactsRoot: NSTemporaryDirectory()).run(flow)
            return (result, helper.calls.map(\.method))
        }
        let (skipped, asked) = try run(["Finder", "Spotify"])
        #expect(skipped.skipped?.hasPrefix("Spotify is already running") == true)
        #expect(asked == [AppsMethod.name])
        #expect(try run(["Finder"]).0.skipped == nil)
    }

    @Test func aFlowCanNeedARecentMacOS() throws {
        let flow = try FlowParser.parse("app: X\nmin_macos: 27\nsteps:\n  - press \"A\"\n")
        #expect(flow.minimumMacOS == 27)
        #if os(macOS)
        #expect(FlowRunner.platformSkip(flow, macOS: 26) == "runs only on macOS 27 or later")
        #expect(FlowRunner.platformSkip(flow, macOS: 27) == nil)
        #expect(FlowRunner.platformSkip(flow, macOS: 28) == nil)
        #else
        #expect(FlowRunner.platformSkip(flow, macOS: 26) == nil)
        #endif
        #expect(throws: FlowError.self) { try FlowParser.parse("app: X\nmin_macos: soon\nsteps:\n  - press \"A\"\n") }
    }

    @Test func setupFailureSkipsStepsButNotTeardown() throws {
        let helper = FakeHelper { method, _, _ in
            if method == WindowsMethod.name { throw RPCError(code: RPCErrorCode.failed, message: "No running app matches \"Nope\".") }
            if method == LaunchMethod.name { throw RPCError(code: RPCErrorCode.failed, message: "no such app") }
            if method == QuitMethod.name { return try JSONValue(encoding: QuitMethod.Result(app: app, quit: true, message: "quit")) }
            return try actionResult()
        }
        let result = run(try FlowParser.parse("app: Nope\nsetup:\n  - launch\nsteps:\n  - press #OK\nteardown:\n  - quit\n"), helper)
        #expect(!result.passed)
        #expect(result.steps.map(\.status) == [.failed, .skipped, .passed])
        #expect(result.failure == "setup 1 (launch): no such app")
        #expect(helper.calls.map(\.method) == [WindowsMethod.name, LaunchMethod.name, ScreenshotMethod.name, SnapshotMethod.name, QuitMethod.name])
    }

    @Test func aLaunchedCopyIsReachedByItsNameAndQuitOnlyThen() throws {
        let helper = FakeHelper { method, params, _ in
            switch method {
            case WindowsMethod.name: return try JSONValue(encoding: WindowsMethod.Result(windows: ["TextEdit", nil].contains(params["app"]?.stringValue) ? [window] : []))
            case LaunchMethod.name:
                let isNew = params["newInstance"]?.boolValue == true
                let started = AppRef(name: "TextEdit", bundleIdentifier: nil, pid: isNew ? 4242 : 7)
                return try JSONValue(encoding: LaunchMethod.Result(app: started, windows: [], alreadyRunning: !isNew, milliseconds: 1))
            case QuitMethod.name: return try JSONValue(encoding: QuitMethod.Result(app: app, quit: true, message: "quit"))
            default: return try actionResult()
            }
        }
        let result = run(try FlowParser.parse("""
        app: Finder
        setup:
          - do: launch new notes.txt
            app: TextEdit
            as: editor
          - do: launch
            app: TextEdit
        steps:
          - drag "a.txt" to 40,60 in editor
          - drag "a.txt" to 40,60 in 1
          - drag "a.txt" to 40,60
          - do: press #OK
            app: editor
        teardown:
          - do: quit
            app: editor
            if_launched: true
          - do: quit
            if_launched: true
        """, path: "/flows/drag.yaml"), helper)
        #expect(result.passed, "\(result.failure ?? "")")
        #expect(result.steps.last?.status == .skipped && result.steps.last?.message == "Finder was already running before this flow")
        let launches = helper.calls.filter { $0.method == LaunchMethod.name }
        #expect(launches.count == 2 && launches[0].params["open"] == .array([.string("/flows/notes.txt")]))
        #expect(launches[1].params["app"] == .string("TextEdit") && launches[1].params["newInstance"] == nil)
        let drags = try helper.calls.filter { $0.method == PointerMethod.name }.map { try $0.params.decode(as: PointerMethod.Params.self) }
        #expect(drags.map(\.toTarget) == [Target(app: "4242"), Target(app: "7", window: 1), nil])
        #expect(drags.allSatisfy { $0.target == Target(app: "Finder") && $0.toPoint == Point(x: 40, y: 60) })
        #expect(helper.calls.filter { $0.method == ActMethod.name }.map { $0.params["target"]?["app"]?.stringValue } == ["4242"])
        #expect(helper.calls.filter { $0.method == QuitMethod.name }.map { $0.params["app"]?.stringValue } == ["4242"])
    }

    @Test func onlyARefusalByThePolicyPassesARefusedStep() throws {
        let flow = try FlowParser.parse("app: Mail\npolicy:\n  read_only: [Mail]\nsteps:\n  - do: window minimize\n    refused: true\n")
        func outcome(_ answer: @escaping () throws -> JSONValue) -> FlowResult {
            run(flow, FakeHelper { method, params, _ in
                guard method == RestrictMethod.name else { return try answer() }
                return try JSONValue(encoding: RestrictMethod.Result(restrictions: try params.decode(as: PolicyRestrictions.self)))
            })
        }
        #expect(outcome { throw RPCError(code: RPCErrorCode.blockedByPolicy, message: "Mail is read-only.") }.passed)
        #expect(outcome { throw RPCError(code: RPCErrorCode.failed, message: "No window.") }.failure == "steps 1 (window minimize (must be refused)): No window.")
        #expect(outcome { try actionResult() }.failure?.hasSuffix("the policy didn't refuse it") == true)
    }

    @Test func aStepRunsOnlyWhenItsElementIsThere() throws {
        let helper = FakeHelper { method, params, _ in
            guard method == FindMethod.name else { return try actionResult() }
            return try found(params["identifier"]?.stringValue == "there" ? [display("1")] : [])
        }
        let result = run(try FlowParser.parse("app: X\nsteps:\n  - do: press #a\n    only_if: #there\n  - do: press #a\n    only_if: button \"Gone\"\n"), helper)
        #expect(result.steps.map(\.status) == [.passed, .skipped] && result.steps[1].message == #"button "Gone" isn't there"#)
    }

    @Test func aListIsCheckedByWhatTheLastReadGave() throws {
        let helper = FakeHelper { method, params, _ in
            if method == ReadMethod.name {
                let table = ReadMethod.Table(columns: ["Key"], rows: [["a", "1"], ["b", "2"]], first: 0, total: 2)
                return try JSONValue(encoding: ReadMethod.Result(app: app, window: window, element: UINode(ref: "t1", role: "AXTable"), text: nil, links: [], table: table, notices: []))
            }
            let isOn = params["continue"]?.boolValue == true
            let items = (isOn ? 3...4 : 1...2).map { CollectMethod.Item(ref: "r\($0)", text: "Item \($0) " + String(repeating: "x", count: 15_000), links: []) }
            return try JSONValue(encoding: CollectMethod.Result(app: app, window: window, items: items, stopped: isOn ? "end" : "max", started: "top", notices: []))
        }
        let result = run(try FlowParser.parse("""
        app: X
        steps:
          - read #table
          - expect items 2
          - expect last item "b | 2"
          - read every button "Item " max 2
          - expect first item "Item 1"
          - read every button "Item " more
          - expect first item "Item 3"
          - expect items 3
        """), helper)
        #expect(result.steps.map(\.status) == Array(repeating: .passed, count: 7) + [.failed])
        #expect(result.failure == "steps 8 (expect items 3): the last read gave 2 items, not 3")
        let collects = try helper.calls.filter { $0.method == CollectMethod.name }.map { try $0.params.decode(as: CollectMethod.Params.self) }
        #expect(collects.map(\.item) == Array(repeating: ElementSelector(text: "Item ", role: "button"), count: 2))
        #expect(collects.map(\.within) == [nil, nil] && collects.map(\.continue) == [nil, true])
    }

    @Test func aPictureIsSavedAmongTheArtifacts() throws {
        let picture = ScreenshotMethod.Result(window: window, pngBase64: Data("png".utf8).base64EncodedString(), width: 2, height: 2, scale: 1, crop: nil, labeledRefs: [], notices: [])
        let helper = FakeHelper { _, _, _ in try JSONValue(encoding: picture) }
        let result = run(try FlowParser.parse("name: Pictures \(UUID().uuidString)\napp: X\nsteps:\n  - do: see\n    as: other desktop\n  - see\n"), helper)
        let folder = try #require(result.artifacts)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        #expect(result.passed)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder).sorted() == ["other-desktop.png", "see-steps-2.png", "steps.txt"])
    }

    @Test func aWindowIsNamedByItsTitle() throws {
        let helper = FakeHelper { method, _, _ in
            method == WindowsMethod.name ? try JSONValue(encoding: WindowsMethod.Result(windows: [window])) : try actionResult()
        }
        #expect(run(try FlowParser.parse("app: X\nsteps:\n  - do: press #a\n    window: calc\n"), helper).passed)
        #expect(helper.calls.last?.params["target"]?["window"]?.numberValue == 1)
    }

    @Test func runScopedPolicyIsAppliedFirst() throws {
        let helper = FakeHelper { method, params, _ in
            guard method == RestrictMethod.name else { return try found([display("1")]) }
            return try JSONValue(encoding: RestrictMethod.Result(restrictions: try params.decode(as: PolicyRestrictions.self)))
        }
        #expect(run(try FlowParser.parse("app: Mail\npolicy:\n  read_only: [Mail]\nsteps:\n  - expect text\n"), helper).passed)
        #expect(helper.calls.first?.method == RestrictMethod.name)
    }

    @Test func junitEscapesAndCountsFailures() {
        let results = [
            FlowResult(name: "a <b>", path: "flows/a.yaml", passed: true, milliseconds: 1500, steps: []),
            FlowResult(name: "c", path: nil, passed: false, milliseconds: 500, steps: [], failure: "expected “1” & got \"2\""),
        ]
        let xml = JUnitReport.xml(results)
        #expect(xml.contains(#"tests="2" failures="1" skipped="0" time="2.0""#))
        #expect(xml.contains("a &lt;b&gt;"))
        #expect(xml.contains("&amp; got &quot;2&quot;"))
    }
}

struct FlowExportTests {
    private func entry(
        _ method: String, app: String? = "Notes", action: String? = nil, params: JSONValue? = nil,
        element: JournalEntry.Element? = nil, redacted: Int? = nil, value: String? = nil, error: RPCError? = nil
    ) -> JournalEntry {
        JournalEntry(
            time: Date(), session: "s", agent: "Claude Code", agentKey: "k", method: method, app: app, action: action,
            element: element, value: value, redactedLength: redacted, error: error, milliseconds: 1
        ).with(params: params)
    }

    @Test func exportedFlowsParseAndReplayTheActions() throws {
        let press = JSONValue.object(["action": .string("press")])
        let entries = [
            entry(LaunchMethod.name, params: .object(["app": .string("Notes"), "activate": .bool(true), "open": .array([.string("/tmp/a b.txt")])])),
            entry(SnapshotMethod.name), entry(WaitMethod.name, params: .object(["element": .object(["exact": .bool(false)])])),
            entry(ActMethod.name, action: "press", params: press, element: .init(ref: "k3", role: "AXButton", label: "New \"Note\"", identifier: nil)),
            entry(ActMethod.name, action: "type", params: .object(["action": .string("type"), "real": .bool(true)]), redacted: 12),
            entry(ActMethod.name, action: "set-value", element: .init(ref: "k5", role: "AXTextField", label: "Name", identifier: "name"), redacted: 3),
            entry(ActMethod.name, action: "select", element: .init(ref: "k9", role: "AXPopUpButton", label: "Size", identifier: nil), redacted: 5),
            entry(ActMethod.name, action: "key", value: "cmd+s"),
            entry(ActMethod.name, action: "press", element: .init(ref: "k9", role: "AXButton", label: nil, identifier: nil)),
            entry(ActMethod.name, action: "press", element: .init(ref: "k4", role: "AXButton", label: "Gone", identifier: "gone"), error: RPCError(code: 1003, message: "no")),
            entry(MenuSelectMethod.name, params: .object(["app": .string("Notes"), "path": .array([.string("File"), .string("A > B")])])),
            entry(MenuSelectMethod.name, params: .object(["path": .array([.string("Timer")]), "extras": .bool(true), "real": .bool(true)])),
            entry(WaitMethod.name, params: .object(["element": .object(["text": .string("Saved"), "exact": .bool(false)]), "gone": .bool(true), "timeout": .number(30)])),
            entry(WindowActionMethod.name, action: "resize", params: .object(["width": .number(800), "height": .number(600)])),
        ]
        let yaml = FlowExporter.yaml(name: "Agent session", entries: entries)
        #expect(yaml.contains("text_1: null  # 12 characters were given"))
        #expect(yaml.contains("# 1 action couldn't be turned into lines"))
        #expect(throws: FlowError.self) { try FlowParser.parse(yaml) }
        let flow = try FlowParser.parse(yaml, overrides: ["text_1": "Hello there!", "text_2": "Ada", "option_3": "Large"])
        #expect(flow.app == "Notes")
        #expect(flow.steps.map { if case .line(let line, _) = $0.action { line } else { "" } } == [
            #"launch "/tmp/a b.txt" activate"#, #"press button exactly "New \"Note\"""#, #"type real "Hello there!""#, "set #name Ada",
            #"select popup exactly "Size" Large"#, "key cmd+s", #"menu File > "A > B""#, "menu real extras > Timer", #"wait gone "Saved" within 30"#,
            "window resize 800,600",
        ])
    }

    @Test func aCopyWithItsOwnProfileIsNeverReplayedInTheUsersCopy() throws {
        let entries = [
            entry(LaunchMethod.name, app: "Google Chrome", params: .object(["newInstance": .bool(true), "arguments": .number(3)])),
            entry(ActMethod.name, app: "Google Chrome", action: "press", params: .object(["target": .object(["app": .string("4242")])]), element: .init(ref: "k3", role: "AXButton", label: "Greet", identifier: nil)),
            entry(LaunchMethod.name, params: .object(["arguments": .number(1), "environment": .array([.string("DEBUG")])])),
            entry(QuitMethod.name, app: "Google Chrome", params: .object(["app": .string("4242")])),
        ]
        let yaml = FlowExporter.yaml(name: "Copy", entries: entries)
        #expect(yaml.contains("  - do: launch new ${arguments_1}\n    as: copy-1\n") && yaml.contains("arguments_1: null  # 3 arguments or variables were given to launch"))
        #expect(yaml.contains("  - do: press button exactly \"Greet\"\n    app: \"copy-1\"\n") && yaml.contains("  - do: quit\n    app: \"copy-1\"\n    if_launched: true\n"))
        #expect(throws: FlowError.self) { try FlowParser.parse(yaml) }
        let flow = try FlowParser.parse(yaml, overrides: ["arguments_1": "arg=--user-data-dir=/tmp/x arg=a arg=b", "arguments_2": "arg=c env=DEBUG=1"])
        guard case .launch(let line)? = commands(flow.steps).first else {
            Issue.record("not a launch")
            return
        }
        #expect(line.newInstance && line.arguments.first == "--user-data-dir=/tmp/x" && flow.steps.map(\.app) == [nil, "copy-1", "Notes", "copy-1"])
    }

    @Test func menuTitlesThatWouldBeReadAsSomethingElseAreInQuotes() throws {
        let paths = [["Go", "A>B"], ["extras", "Options"], ["real", "Time"], ["File", " Save"], ["Edit", "Say \"hi\""]]
        let yaml = FlowExporter.yaml(name: "Menus", entries: paths.map { path in
            entry(MenuSelectMethod.name, params: .object(["path": .array(path.map(JSONValue.string))]))
        })
        #expect(commands(try FlowParser.parse(yaml).steps) == paths.map { .menu($0) })
    }

    @Test func addressesAreExportedWithAWordOnWhatWasCut() {
        func entry(_ url: String, action: String = "go", tab: String? = nil) -> JournalEntry {
            var entry = JournalEntry(time: Date(), session: "s", agent: "a", agentKey: "k", method: NavigateMethod.name, app: "Browser", action: action, milliseconds: 1)
            entry.params = .object(["url": .string(url)])
            entry.element = tab.map { .init(ref: "t1", role: "AXRadioButton", label: $0, identifier: nil) }
            return entry
        }
        let yaml = FlowExporter.yaml(name: "x", entries: [
            entry("https://example.com/a"), entry("https://example.com/a?…", action: "open"), entry("https://example.com/b#…", tab: "The \"list\""),
        ])
        #expect(yaml.contains("\n  - go https://example.com/a\n"))
        #expect(yaml.contains("\n  - open https://example.com/a  # what followed the ? in the address isn't recorded"))
        #expect(yaml.contains("\n  - go https://example.com/b in \"The \\\"list\\\"\"  # what followed the # in"))
        #expect(!yaml.contains("couldn't be turned"))
        let quoted = FlowExporter.yaml(name: "x", entries: [entry("https://example.com/", tab: "Ada's list: open")])
        #expect(quoted.contains("\n  - 'go https://example.com/ in \"Ada''s list: open\"'\n"))
        var launch = entry("")
        launch.method = LaunchMethod.name
        launch.params = .object(["app": .string("Browser"), "open": .array([.string("https://example.com/a?…"), .string("/tmp/a.txt")])])
        #expect(FlowExporter.yaml(name: "x", entries: [launch]).contains("\n  - launch https://example.com/a /tmp/a.txt  # what followed the ?"))
    }

    @Test func aClosedTabIsExportedByItsTitle() throws {
        var closed = entry(CloseTabMethod.name, app: "Browser", params: .object(["tab": .string("t1")]))
        closed.element = .init(ref: "t1", role: "AXRadioButton", label: "The \"list\"", identifier: nil)
        let steps = try FlowParser.parse(FlowExporter.yaml(name: "x", entries: [closed])).steps
        #expect(commands(steps) == [.closeTab(.label("The \"list\""))])
    }

    @Test func pointerLinesKeepWhereTheyEnded() throws {
        func drag(_ fields: [String: JSONValue]) -> JournalEntry {
            let start: [String: JSONValue] = ["action": .string("drag"), "element": .object(["text": .string("a.txt"), "exact": .bool(false)]), "hold": .number(0.3)]
            return entry(PointerMethod.name, app: "Finder", action: "drag", params: .object(start.merging(fields) { $1 }))
        }
        let yaml = FlowExporter.yaml(name: "Drop", entries: [
            drag(["toPoint": .object(["x": .number(40), "y": .number(60)]), "toTarget": .object(["app": .string("TextEdit"), "window": .number(4_141_263_551)])]),
            drag(["to": .object(["identifier": .string("done"), "exact": .bool(false)]), "hold": .number(1)]),
            entry(PointerMethod.name, app: "Finder", action: "scroll", params: .object(["point": .object(["x": .number(5), "y": .number(6)]), "dy": .number(-300)])),
            entry(PointerMethod.name, app: "TextEdit", action: "click", params: .object(["point": .object(["x": .number(5), "y": .number(6)]), "modifiers": .array([.string("cmd")])])),
        ])
        #expect(yaml.contains(#"  - drag "a.txt" to 40,60 in 4141263551"#) && yaml.contains(#"  - drag "a.txt" to #done hold 1"#))
        #expect(yaml.contains("  - scroll 5,6 down 300") && yaml.contains("  - do: click cmd 5,6\n    app: \"TextEdit\""))
        #expect(try FlowParser.parse(yaml).steps.count == 4)
    }
}

private extension JournalEntry {
    func with(params: JSONValue?) -> JournalEntry {
        var copy = self
        copy.params = params
        return copy
    }
}

struct StepMarkTests {
    private func step(_ status: FlowResult.Step.Status = .passed, effect: String? = nil) -> FlowResult.Step {
        .init(phase: "steps", index: 1, summary: "press id=A", status: status, milliseconds: 12, effect: effect)
    }

    @Test func aStepShowsWhetherItsEffectWasSeen() {
        #expect(FlowRunner.line(step(effect: "confirmed")) == "✓ steps 1  press id=A  (12 ms)")
        #expect(FlowRunner.line(step()) == "✓ steps 1  press id=A  (12 ms)")
        #expect(FlowRunner.line(step(effect: "noChange")) == "→ steps 1  press id=A  (12 ms)  sent, but no change seen")
        #expect(FlowRunner.line(step(effect: "unverifiable")) == "→ steps 1  press id=A  (12 ms)  sent, no effect seen yet")
        #expect(FlowRunner.line(step(.failed)) == "✗ steps 1  press id=A  (12 ms)")
    }

    @Test func aStepWithNothingSeenDoesNotFailTheFlowAndIsInTheJSON() throws {
        let effects: [String?] = ["confirmed", "noChange", nil]
        let helper = FakeHelper { _, _, count in
            var result = ActionResult(app: app, window: window, element: nil, performed: "pressed", via: "AX")
            result.effect = effects[count - 1]
            return try JSONValue(encoding: result)
        }
        let result = run(try FlowParser.parse("app: Calculator\nsteps:\n  - press #A\n  - press #B\n  - press #C\n  - wait 0.01\n"), helper)
        #expect(result.passed)
        #expect(result.steps.map(\.effect) == ["confirmed", "noChange", "unverifiable", nil])
        #expect(String(decoding: try JSONEncoder().encode(result.steps[1]), as: UTF8.self).contains("\"effect\":\"noChange\""))
    }

    @Test func aResultWithoutAnEffectIsJudgedByItsChanges() {
        var result = ActionResult(app: app, window: window, element: nil, performed: "pressed", via: "at-spi")
        #expect(FlowRunner.effect(of: result) == "unverifiable")
        result.changes = [UIChange(kind: "changed", node: UINode(ref: "k1", role: "AXStaticText", value: "2"))]
        #expect(FlowRunner.effect(of: result) == "confirmed")
    }
}
