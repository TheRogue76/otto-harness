import ArgumentParser
import Foundation
import HarnessClient
import HarnessProtocol

/// Which element to act on: a ref from `snapshot`/`find`, or what it says and is.
struct ElementOptions: ParsableArguments {
    @Argument(help: "Ref from snapshot or find, e.g. k12.")
    var ref: String?

    @Option(help: "Match label, value or identifier containing this text.")
    var text: String?

    @Option(help: "Role, e.g. button, textfield, switch, tab.")
    var role: String?

    @Option(name: .customLong("id"), help: "Exact accessibility identifier.")
    var identifier: String?

    @Flag(help: "--text must match the whole label, value or identifier.")
    var exact = false

    @Flag(help: "Find --text in the window's pixels with text recognition (for the pointer commands).")
    var ocr = false

    var selector: ElementSelector? {
        let selector = ElementSelector(ref: ref, text: text, role: role, identifier: identifier, exact: exact, ocr: ocr ? true : nil)
        return selector.isEmpty ? nil : selector
    }
}

/// Shared runner for the element actions.
struct ElementActionRunner {
    static func run(
        _ action: ElementAction, target: TargetOptions, element: ElementSelector?, value: String? = nil, option: String? = nil,
        count: Int = 1, real: Bool = false, output: OutputOptions
    ) throws {
        try reportingErrors(json: output.json) {
            let connection = try HarnessConnection.openAnnouncingPairing()
            let params = ActMethod.Params(
                target: target.target, element: element, action: action, value: value, option: option, count: count, real: real
            )
            let result = try connection.call(ActMethod.self, params)
            output.json ? try Output.json(result) : print(Render.action(result))
        }
    }
}

struct Press: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Press a button, checkbox, tab, menu button or any element with a press action (through AX; your cursor stays put)."
    )
    @OptionGroup var element: ElementOptions
    @OptionGroup var target: TargetOptions
    @OptionGroup var output: OutputOptions

    func run() throws {
        try ElementActionRunner.run(.press, target: target, element: element.selector, output: output)
    }
}

struct SetValue: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "set-value",
        abstract: "Set a field's text, a switch or checkbox (on or off), a slider, a stepper or a pop-up button."
    )
    @OptionGroup var element: ElementOptions
    @Option(name: .shortAndLong, help: "The new value.")
    var value: String
    @OptionGroup var target: TargetOptions
    @OptionGroup var output: OutputOptions

    func run() throws {
        try ElementActionRunner.run(.setValue, target: target, element: element.selector, value: value, output: output)
    }
}

struct Focus: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Give an element keyboard focus.")
    @OptionGroup var element: ElementOptions
    @OptionGroup var target: TargetOptions
    @OptionGroup var output: OutputOptions

    func run() throws {
        try ElementActionRunner.run(.focus, target: target, element: element.selector, output: output)
    }
}

struct Select: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Select a row, tab or item, or with --option choose in a pop-up button, menu button or combo box."
    )
    @OptionGroup var element: ElementOptions
    @Option(help: "The option to choose, by its name; an option that isn't there is refused with the ones that are.")
    var option: String?
    @OptionGroup var target: TargetOptions
    @OptionGroup var output: OutputOptions

    func run() throws {
        try ElementActionRunner.run(.select, target: target, element: element.selector, option: option, output: output)
    }
}

struct ChooseFile: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "choose-file",
        abstract: "Answer an app's open file dialog with a file or folder, in the background where the dialog takes that."
    )
    @Argument(help: "The file's path.")
    var path: String
    @OptionGroup var target: TargetOptions
    @OptionGroup var output: OutputOptions

    func run() throws {
        try ElementActionRunner.run(
            .chooseFile, target: target, element: nil, value: LaunchMethod.openItem(path), output: output
        )
    }
}

struct ScrollTo: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "scroll-to", abstract: "Scroll an element into view.")
    @OptionGroup var element: ElementOptions
    @OptionGroup var target: TargetOptions
    @OptionGroup var output: OutputOptions

    func run() throws {
        try ElementActionRunner.run(.scrollTo, target: target, element: element.selector, output: output)
    }
}

struct Increment: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Step a slider or stepper up.")
    @OptionGroup var element: ElementOptions
    @Option(help: "How many steps.")
    var count = 1
    @OptionGroup var target: TargetOptions
    @OptionGroup var output: OutputOptions

    func run() throws {
        try ElementActionRunner.run(.increment, target: target, element: element.selector, count: count, output: output)
    }
}

struct Decrement: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Step a slider or stepper down.")
    @OptionGroup var element: ElementOptions
    @Option(help: "How many steps.")
    var count = 1
    @OptionGroup var target: TargetOptions
    @OptionGroup var output: OutputOptions

    func run() throws {
        try ElementActionRunner.run(.decrement, target: target, element: element.selector, count: count, output: output)
    }
}

struct TypeText: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "type",
        abstract: "Type text at the cursor of the focused element (or --into a ref), without moving your cursor."
    )
    @Argument(help: "The text to type.")
    var text: String
    @Option(help: "Ref of the element to type into; defaults to the app's focused element.")
    var into: String?
    @Flag(help: "Send real keystrokes to the frontmost app (for apps that ignore the other ways).")
    var real = false
    @OptionGroup var target: TargetOptions
    @OptionGroup var output: OutputOptions

    func run() throws {
        try ElementActionRunner.run(
            .type, target: target, element: into.map { ElementSelector(ref: $0) }, value: text, real: real, output: output
        )
    }
}

struct Paste: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Paste text at the cursor of the focused element (or --into a ref) through the clipboard, for apps that ignore typing; your clipboard is put back."
    )
    @Argument(help: "The text to paste.")
    var text: String
    @Option(help: "Ref of the element to paste into; defaults to the app's focused element.")
    var into: String?
    @Flag(help: "Send ⌘V as a real keystroke to the frontmost app.")
    var real = false
    @OptionGroup var target: TargetOptions
    @OptionGroup var output: OutputOptions

    func run() throws {
        try ElementActionRunner.run(
            .paste, target: target, element: into.map { ElementSelector(ref: $0) }, value: text, real: real, output: output
        )
    }
}

struct ClipboardCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "clipboard",
        abstract: "Show what's on the clipboard: its types and its text (not text a password manager concealed)."
    )
    @OptionGroup var output: OutputOptions

    func run() throws {
        try reportingErrors(json: output.json) {
            let result = try HarnessConnection.openAnnouncingPairing().call(ClipboardMethod.self, .init())
            output.json ? try Output.json(result) : print(Render.clipboard(result))
        }
    }
}

struct Key: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Send a key or shortcut to an app, e.g. return, esc, cmd+s, ⇧⌘N (letters and digits follow the current keyboard layout)."
    )
    @Argument(help: "The key combination.")
    var combo: String
    @Flag(help: "Send a real keystroke to the frontmost app (reaches shortcuts background keys miss).")
    var real = false
    @OptionGroup var target: TargetOptions
    @OptionGroup var output: OutputOptions

    func run() throws {
        try ElementActionRunner.run(.key, target: target, element: nil, value: combo, real: real, output: output)
    }
}

struct MenuSelect: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "menu-select",
        abstract: "Choose a menu item by path, e.g. menu-select -a TextEdit Format Font Bold.",
        discussion: """
            Brings the app to the front first (most menu items act on its key window); your cursor doesn't move.
            With --extras, chooses from one of the app's menu bar extras (status items) instead, without \
            bringing it to the front: `menu-select --extras -a App Extra "Settings…"`. The extra's name may be \
            left out when the app has only one, and a path of just the extra presses it (for extras that open \
            a window or act on a click). Extras that ignore an accessibility press and open only on a click, \
            such as SwiftUI's window-style ones, need --real; the window they open then stays open.
            """
    )
    @Argument(help: "Menu titles down to the item; with --extras, the extra's name first.")
    var path: [String] = []
    @Option(name: .shortAndLong, help: "App name, bundle ID or pid.")
    var app: String
    @Flag(name: .customLong("no-activate"), help: "Don't bring the app to the front first.")
    var noActivate = false
    @Flag(help: "Choose from the app's menu bar extras (status items) instead of its menu bar.")
    var extras = false
    @Flag(help: "With --extras: click the extra with the real mouse, for extras that open only on a click (SwiftUI's window-style ones).")
    var real = false
    @OptionGroup var output: OutputOptions

    func validate() throws {
        guard !path.isEmpty || extras else {
            throw ValidationError("Give the menu path, e.g. File \"Save…\".")
        }
        if real, !extras { throw ValidationError("--real goes with --extras.") }
    }

    func run() throws {
        try reportingErrors(json: output.json) {
            let result = try HarnessConnection.openAnnouncingPairing().call(
                MenuSelectMethod.self,
                .init(app: app, path: path, activate: !noActivate, extras: extras ? true : nil, real: real ? true : nil)
            )
            output.json ? try Output.json(result) : print(Render.action(result))
        }
    }
}

struct WindowCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "window",
        abstract: "Activate, move, resize, minimize, restore, full-screen or close a window."
    )
    @Argument(help: "One of: \(WindowActionMethod.Action.allCases.map(\.rawValue).joined(separator: ", ")).")
    var action: String
    @OptionGroup var target: TargetOptions
    @Option(help: "Left edge for move, in global points.") var x: Double?
    @Option(help: "Top edge for move, in global points.") var y: Double?
    @Option(help: "Width for resize, in points.") var width: Double?
    @Option(help: "Height for resize, in points.") var height: Double?
    @OptionGroup var output: OutputOptions

    func run() throws {
        guard let kind = WindowActionMethod.Action(rawValue: action) else {
            throw ValidationError("Unknown window action \(action).")
        }
        try reportingErrors(json: output.json) {
            let result = try HarnessConnection.openAnnouncingPairing().call(
                WindowActionMethod.self,
                .init(target: target.target, action: kind, x: x, y: y, width: width, height: height)
            )
            output.json ? try Output.json(result) : print(Render.windowAction(result))
        }
    }
}

struct Launch: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Launch an app (in the background unless --activate) and wait for its first window."
    )
    @Argument(help: "App name, bundle ID or path to an .app.")
    var app: String
    @Option(name: .customLong("open"), help: "A file or URL to open with it (repeatable); a running browser opens a URL in a new tab.")
    var files: [String] = []
    @Option(name: .customLong("arg"), help: "A launch argument (repeatable); write values starting with - as --arg=--flag.")
    var arguments: [String] = []
    @Option(name: .customLong("env"), help: "KEY=VALUE environment variable (repeatable).")
    var environment: [String] = []
    @Flag(help: "Bring it to the front.")
    var activate = false
    @Flag(help: "Start another copy even if it's running (for a browser with its own profile); target it by its pid.")
    var newInstance = false
    @Option(help: "Launch it in light or dark mode, whatever the system's set to.")
    var appearance: String?
    @Option(help: "Launch it in this language, e.g. fr or pt-BR.")
    var language: String?
    @Option(help: "Launch it with this locale, e.g. fr_FR.")
    var locale: String?
    @Flag(help: "Apps are launched so that they keep working while other windows cover them, until they quit (App Nap off for native Mac apps, occlusion throttling off for Chromium and Electron ones); this leaves that off.")
    var allowIdleWhenCovered = false
    @Option(help: "Seconds to wait for a window.")
    var timeout = 15.0
    @Option(name: .shortAndLong, help: "A running app's window to open --open's files or URLs in: its ID, or part of its title.")
    var window: String?
    @OptionGroup var output: OutputOptions

    func run() throws {
        var env: [String: String] = [:]
        for pair in environment {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { throw ValidationError("--env takes KEY=VALUE, got \(pair).") }
            env[parts[0]] = parts[1]
        }
        let paths = files.map { LaunchMethod.openItem($0) }
        try reportingErrors(json: output.json) {
            let connection = try HarnessConnection.openAnnouncingPairing()
            let windowID = try window.map { try WindowTitles.resolve($0, app: app, connection: connection) }
            let result = try connection.call(
                LaunchMethod.self,
                .init(
                    app: app, arguments: arguments, environment: env, open: paths, activate: activate, timeout: timeout,
                    newInstance: newInstance ? true : nil, appearance: appearance, language: language, locale: locale,
                    allowIdleWhenCovered: allowIdleWhenCovered ? true : nil, window: windowID
                )
            )
            output.json ? try Output.json(result) : print(Render.launch(result))
        }
    }
}

struct Quit: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Quit an app (asks it nicely unless --force).")
    @Argument(help: "App name, bundle ID or pid.")
    var app: String
    @Flag(help: "Kill it; unsaved work is lost.")
    var force = false
    @Option(help: "Seconds to wait for it to quit.")
    var timeout = 5.0
    @OptionGroup var output: OutputOptions

    func run() throws {
        try reportingErrors(json: output.json) {
            let result = try HarnessConnection.openAnnouncingPairing().call(
                QuitMethod.self, .init(app: app, force: force, timeout: timeout)
            )
            output.json ? try Output.json(result) : print(result.message)
            if !result.quit { throw ExitCode.failure }
        }
    }
}

struct Wait: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Wait until an element appears (or with --gone, disappears), or, naming none, until the window has stopped changing."
    )
    @OptionGroup var element: ElementOptions
    @OptionGroup var target: TargetOptions
    @Flag(help: "Wait for it to disappear.")
    var gone = false
    @Option(help: "Seconds before giving up.")
    var timeout = 10.0
    @OptionGroup var output: OutputOptions

    func run() throws {
        let selector = element.selector ?? ElementSelector()
        guard !gone || !selector.isEmpty else {
            throw ValidationError("Say what is to disappear: a ref, --text, --role or --id.")
        }
        try reportingErrors(json: output.json) {
            let result = try HarnessConnection.openAnnouncingPairing().call(
                WaitMethod.self, .init(target: target.target, element: selector, gone: gone, timeout: timeout)
            )
            output.json ? try Output.json(result) : print(selector.isEmpty ? Render.stillness(result) : Render.wait(result, gone: gone))
            if !result.satisfied { throw ExitCode.failure }
        }
    }
}
