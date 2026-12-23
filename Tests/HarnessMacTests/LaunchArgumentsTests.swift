import Foundation
@testable import HarnessClient
import HarnessProtocol
import Testing
@testable import HarnessCore
@testable import HarnessMac

struct LaunchArgumentsTests {
    @Test func presetsBecomeArgumentsForThatApp() throws {
        let params = LaunchMethod.Params(app: "TextEdit", appearance: "dark", language: "fr", locale: "fr_FR")
        #expect(try LaunchArguments.presets(params) == [
            "-AppleInterfaceStyle", "Dark", "-NSRequiresAquaSystemAppearance", "NO", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
        ])
        #expect(try LaunchArguments.presets(LaunchMethod.Params(app: "TextEdit", appearance: "light")) == ["-NSRequiresAquaSystemAppearance", "YES"])
        #expect(try LaunchArguments.presets(LaunchMethod.Params(app: "TextEdit")).isEmpty)
    }

    @Test func badPresetsAreRefused() {
        #expect(throws: RPCError.self) { try LaunchArguments.presets(LaunchMethod.Params(app: "x", appearance: "sepia")) }
        #expect(throws: RPCError.self) { try LaunchArguments.presets(LaunchMethod.Params(app: "x", language: "fr) (de")) }
        #expect(throws: RPCError.self) { try LaunchArguments.presets(LaunchMethod.Params(app: "x", locale: "f")) }
        #expect(throws: Never.self) { try LaunchArguments.presets(LaunchMethod.Params(app: "x", language: "pt-BR", locale: "zh_Hant_TW")) }
    }

    @Test func chromiumAppsKeepWorkingWhenCovered() throws {
        let plain = LaunchMethod.Params(app: "Visual Studio Code", arguments: ["--new-window"])
        #expect(try LaunchArguments.all(plain, engine: .electron) == ["--new-window", LaunchArguments.keepAwake])
        #expect(try LaunchArguments.all(plain, engine: nil) == ["--new-window"])
        var optedOut = plain
        optedOut.allowIdleWhenCovered = true
        #expect(try LaunchArguments.all(optedOut, engine: .electron) == ["--new-window"])
        let already = LaunchMethod.Params(app: "Chrome", arguments: [LaunchArguments.keepAwake, LaunchArguments.pageTree])
        #expect(try LaunchArguments.all(already, engine: .chromium) == [LaunchArguments.keepAwake, LaunchArguments.pageTree])
    }

    @Test func browsersAndCEFAppsStartWithTheirPageTrees() throws {
        let chrome = LaunchMethod.Params(app: "Google Chrome", arguments: ["https://example.com"])
        #expect(try LaunchArguments.all(chrome, engine: .chromium) == ["https://example.com", LaunchArguments.keepAwake, LaunchArguments.pageTree])
        #expect(try LaunchArguments.all(chrome, engine: .cef).contains(LaunchArguments.pageTree))
        #expect(try !LaunchArguments.all(chrome, engine: .electron).contains(LaunchArguments.pageTree))
        var optedOut = chrome
        optedOut.allowIdleWhenCovered = true
        #expect(try LaunchArguments.all(optedOut, engine: .chromium) == ["https://example.com", LaunchArguments.pageTree])
    }

    @Test func theNapArgumentComesFirst() throws {
        let params = LaunchMethod.Params(app: "TextEdit", arguments: ["-x"], appearance: "light")
        #expect(try LaunchArguments.all(params, engine: nil, nap: true) == ["-NSAppSleepDisabled", "YES", "-NSRequiresAquaSystemAppearance", "YES", "-x"])
        #expect(try LaunchArguments.all(LaunchMethod.Params(app: "Fixture", arguments: ["--menu-extra"]), engine: nil, nap: true) == ["-NSAppSleepDisabled", "YES", "--menu-extra"])
        #expect(try LaunchArguments.all(params, engine: nil, nap: false) == ["-NSRequiresAquaSystemAppearance", "YES", "-x"])
        #expect(try LaunchArguments.all(params, engine: nil) == ["-NSRequiresAquaSystemAppearance", "YES", "-x"])
        let menuExtra = LaunchMethod.Params(app: "Fixture", arguments: ["--menu-extra"], appearance: "dark")
        #expect(try LaunchArguments.all(menuExtra, engine: nil) == ["-AppleInterfaceStyle", "Dark", "-NSRequiresAquaSystemAppearance", "NO", "--menu-extra"])
    }

    @Test func aBundlesFactsDecideTheNapArgument() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nap-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        func bundle(_ name: String, id: String, executable: Data?, folders: [String] = []) throws -> URL {
            let url = folder.appendingPathComponent("\(name).app")
            let contents = url.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
            for path in folders {
                try FileManager.default.createDirectory(at: contents.appendingPathComponent(path), withIntermediateDirectories: true)
            }
            let info: [String: Any] = ["CFBundleIdentifier": id, "CFBundleExecutable": name, "CFBundlePackageType": "APPL"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
            if let executable { try executable.write(to: contents.appendingPathComponent("MacOS/\(name)")) }
            return url
        }
        var cocoa = Data(repeating: 0xCF, count: 4096)
        cocoa.append(Data("/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit".utf8))
        let editor = try bundle("Editor", id: "com.example.Editor", executable: cocoa)
        let script = try bundle("Script", id: "com.example.Script", executable: Data("#!/bin/sh\necho hi\n".utf8))
        let missing = try bundle("Missing", id: "com.example.Missing", executable: nil)
        let java = try bundle("Tool", id: "com.example.Tool", executable: cocoa, folders: ["Java"])
        let qt = try bundle("Viewer", id: "com.example.Viewer", executable: cocoa, folders: ["Frameworks/QtCore.framework"])
        let toolbox = try bundle("Toolbox", id: "com.example.Toolbox", executable: cocoa, folders: ["jre"])
        let webView = try bundle("Chat", id: "com.example.Chat", executable: cocoa, folders: ["Frameworks/MSWebView2.framework"])
        let sparkle = try bundle("Notes", id: "com.example.Notes", executable: cocoa, folders: ["Frameworks/Sparkle.framework"])
        var stub = Data(repeating: 0xCF, count: 4096)
        stub.append(Data("@rpath/Fixture.debug.dylib /usr/lib/libSystem.B.dylib".utf8))
        var catalyst = Data(repeating: 0xCF, count: 4096)
        catalyst.append(Data("/System/iOSSupport/System/Library/Frameworks/UIKit.framework/UIKit".utf8))
        let debugBuild = try bundle("Fixture", id: "com.example.Fixture", executable: stub)
        try catalyst.write(to: debugBuild.appendingPathComponent("Contents/MacOS/Fixture.debug.dylib"))
        let plainDebugBuild = try bundle("Plain", id: "com.example.Plain", executable: stub)
        try Data(repeating: 0xCF, count: 4096).write(to: plainDebugBuild.appendingPathComponent("Contents/MacOS/Plain.debug.dylib"))

        let facts = LaunchArguments.facts(of: editor)
        #expect(facts.identifier == "com.example.Editor")
        #expect(facts.executableStart.map(NapArgument.namesCocoa) == true)
        #expect(facts.contents.contains("MacOS") && facts.contents.contains("Info.plist"))
        #expect(facts.plugIns.isEmpty && facts.frameworks.isEmpty)
        #expect(LaunchArguments.facts(of: missing).executableStart == nil)
        #expect(LaunchArguments.facts(of: java).contents.contains("Java"))
        #expect(LaunchArguments.facts(of: qt).frameworks == ["QtCore.framework"])

        let plain = LaunchMethod.Params(app: "Editor")
        func applies(_ url: URL, _ params: LaunchMethod.Params, engine: HiddenTrees.Engine? = nil, remembered: Set<String> = []) -> Bool {
            LaunchArguments.napApplies(params, engine: engine, facts: LaunchArguments.facts(of: url), remembered: remembered)
        }
        #expect(applies(editor, plain))
        #expect(!applies(script, plain))
        #expect(!applies(missing, plain))
        #expect(!applies(java, plain))
        #expect(!applies(qt, plain))
        #expect(!applies(toolbox, plain))
        #expect(!applies(webView, plain))
        #expect(applies(sparkle, plain))
        #expect(LaunchArguments.facts(of: debugBuild).debugLibraryStart != nil)
        #expect(LaunchArguments.facts(of: editor).debugLibraryStart == nil)
        #expect(applies(debugBuild, plain))
        #expect(!applies(plainDebugBuild, plain))
        #expect(!applies(editor, plain, engine: .electron))
        #expect(!applies(editor, plain, remembered: ["com.example.Editor"]))
        #expect(!applies(editor, LaunchMethod.Params(app: "Editor", allowIdleWhenCovered: true)))
        #expect(!applies(editor, LaunchMethod.Params(app: "Editor", arguments: ["-NSAppSleepDisabled", "NO"])))
    }

    @Test func appsThatQuitWithTheNapArgumentAreRemembered() {
        let quitters = NapQuitters()
        #expect(quitters.all.isEmpty)
        quitters.remember("com.example.Strict")
        quitters.remember("com.example.Strict")
        #expect(quitters.all == ["com.example.Strict"])
    }

    @Test func flowsTakeThePresets() throws {
        let flow = try FlowParser.parse("""
            name: Dark French TextEdit
            app: TextEdit
            setup:
              - launch: { app: TextEdit, appearance: dark, language: fr, allow_idle_when_covered: true }
            steps:
              - wait: { role: window }
            """)
        guard case let .launch(params, _) = flow.setup.first?.action else {
            Issue.record("expected a launch step")
            return
        }
        #expect(params.appearance == "dark")
        #expect(params.language == "fr")
        #expect(params.allowIdleWhenCovered == true)
        #expect(throws: FlowError.self) {
            try FlowParser.parse("name: x\napp: TextEdit\nsteps:\n  - launch: { app: TextEdit, appearance: sepia }\n")
        }
    }
}

struct ScreenLockTests {
    @Test func aLockedOrSwitchedAwaySessionCounts() {
        #expect(ScreenLock.isLocked(["CGSSessionScreenIsLocked": true, "kCGSSessionOnConsoleKey": true]))
        #expect(ScreenLock.isLocked(["kCGSSessionOnConsoleKey": false]))
        #expect(!ScreenLock.isLocked(["kCGSSessionOnConsoleKey": true]))
        #expect(!ScreenLock.isLocked([:]))
    }
}
