import Foundation
import Testing
@testable import HarnessCore

private func executable(naming path: String?) -> Data {
    var bytes = Data(repeating: 0xCF, count: 3000)
    if let path { bytes.append(Data("/System/Library/Frameworks\(path)Versions/C/\(path.split(separator: ".").first ?? "")".utf8)) }
    bytes.append(Data(repeating: 0, count: 2000))
    return bytes
}

private let appKit = executable(naming: "/AppKit.framework/")
private let plain = executable(naming: nil)

private func applies(
    _ identifier: String? = "com.example.Editor", bytes: Data? = appKit, contents: [String] = ["MacOS", "Resources", "Info.plist"],
    plugIns: [String] = [], frameworks: [String] = [], hasEngine: Bool = false, allowIdle: Bool = false,
    arguments: [String] = [], remembered: Set<String> = []
) -> Bool {
    NapArgument.applies(
        to: NapArgument.BundleFacts(identifier: identifier, executableStart: bytes, contents: contents, plugIns: plugIns, frameworks: frameworks),
        hasEngine: hasEngine, allowIdleWhenCovered: allowIdle, arguments: arguments, remembered: remembered
    )
}

struct NapArgumentTests {
    @Test func theArgumentIsNamedWhateverFollowsIt() {
        #expect(NapArgument.arguments == ["-NSAppSleepDisabled", "YES"])
        #expect(NapArgument.bytesToRead == 524_288)
        #expect(NapArgument.isNamed(in: ["-NSAppSleepDisabled", "NO"]))
        #expect(NapArgument.isNamed(in: ["--new-window", "-NSAppSleepDisabled"]))
        #expect(!NapArgument.isNamed(in: ["-NSAppSleepDisabledX", "YES"]))
        #expect(!NapArgument.isNamed(in: []))
    }

    @Test func anExecutableNamesCocoaByAFrameworksPath() {
        #expect(NapArgument.namesCocoa(appKit))
        #expect(NapArgument.namesCocoa(executable(naming: "/SwiftUI.framework/")))
        #expect(NapArgument.namesCocoa(executable(naming: "/UIKit.framework/")))
        #expect(NapArgument.namesCocoa(executable(naming: "/Cocoa.framework/")))
        #expect(!NapArgument.namesCocoa(executable(naming: "/Foundation.framework/")))
        #expect(!NapArgument.namesCocoa(plain))
        #expect(!NapArgument.namesCocoa(Data()))
        #expect(!NapArgument.namesCocoa(Data("#!/bin/sh\nexec java -jar app.jar \"$@\"\n".utf8)))
    }

    @Test func bundlesHoldingAnotherRuntimeAreKnown() {
        #expect(NapArgument.holdsOtherRuntime(contents: ["Info.plist", "Java", "MacOS"], plugIns: [], frameworks: []))
        #expect(NapArgument.holdsOtherRuntime(contents: ["Info.plist", "runtime", "MacOS"], plugIns: [], frameworks: []))
        #expect(NapArgument.holdsOtherRuntime(contents: ["MacOS", "PlugIns"], plugIns: ["jdk-21.jdk"], frameworks: []))
        #expect(NapArgument.holdsOtherRuntime(contents: ["MacOS", "PlugIns"], plugIns: ["Contents.jre"], frameworks: []))
        #expect(NapArgument.holdsOtherRuntime(contents: ["MacOS", "Frameworks"], plugIns: [], frameworks: ["QtCore.framework", "QtGui.framework"]))
        #expect(NapArgument.holdsOtherRuntime(contents: ["MacOS", "Frameworks"], plugIns: [], frameworks: ["Python.framework"]))
        #expect(!NapArgument.holdsOtherRuntime(contents: ["MacOS", "Frameworks", "PlugIns"], plugIns: ["Share.appex"], frameworks: ["Sparkle.framework", "Quartz.framework"]))
        #expect(!NapArgument.holdsOtherRuntime(contents: [], plugIns: [], frameworks: []))
        #expect(NapArgument.holdsOtherRuntime(contents: ["Info.plist", "jre", "MacOS"], plugIns: [], frameworks: []))
        #expect(NapArgument.holdsOtherRuntime(contents: ["Info.plist", "jbr", "MacOS"], plugIns: [], frameworks: []))
        #expect(NapArgument.holdsOtherRuntime(contents: ["Info.plist", "JRE", "MacOS"], plugIns: [], frameworks: []))
        #expect(NapArgument.holdsOtherRuntime(contents: ["Info.plist", "jdk", "MacOS"], plugIns: [], frameworks: []))
        #expect(NapArgument.holdsOtherRuntime(contents: ["Info.plist", "java", "MacOS"], plugIns: [], frameworks: []))
        #expect(NapArgument.holdsOtherRuntime(contents: ["MacOS", "Frameworks"], plugIns: [], frameworks: ["MSWebView2.framework", "Sparkle.framework"]))
        #expect(!NapArgument.holdsOtherRuntime(contents: ["MacOS", "Frameworks", "Resources"], plugIns: [], frameworks: ["Sparkle.framework"]))
    }

    @Test func appleAppsAndCocoaAppsGetTheArgument() {
        #expect(applies("com.apple.Safari", bytes: plain))
        #expect(applies("com.apple.TextEdit", bytes: nil))
        #expect(applies("com.example.Editor", bytes: appKit))
        #expect(applies(nil, bytes: appKit))
    }

    @Test func othersAreStartedAsBefore() {
        #expect(!applies("org.mozilla.firefox", bytes: plain))
        #expect(!applies("com.example.Script", bytes: Data("#!/bin/sh\nexec \"$(dirname \"$0\")/real\" \"$@\"\n".utf8)))
        #expect(!applies("com.example.iPadApp", bytes: nil))
        #expect(!applies("com.example.Empty", bytes: Data()))
        #expect(!applies(nil, bytes: nil))
    }

    @Test func anXcodeDebugBuildIsReadThroughItsDebugLibrary() {
        let stub = executable(naming: nil)
        var catalyst = Data(repeating: 0xCF, count: 3000)
        catalyst.append(Data("/System/iOSSupport/System/Library/Frameworks/UIKit.framework/UIKit".utf8))
        func debug(_ library: Data?, frameworks: [String] = []) -> Bool {
            NapArgument.applies(
                to: NapArgument.BundleFacts(identifier: "com.example.Fixture", executableStart: stub, frameworks: frameworks, debugLibraryStart: library),
                hasEngine: false, allowIdleWhenCovered: false, arguments: [], remembered: []
            )
        }
        #expect(debug(catalyst))
        #expect(debug(appKit))
        #expect(!debug(plain))
        #expect(!debug(nil))
        #expect(!debug(Data()))
        #expect(!debug(catalyst, frameworks: ["Python.framework"]))
    }

    @Test func eachRuleKeepsTheArgumentOff() {
        #expect(!applies(hasEngine: true))
        #expect(!applies("com.apple.Safari", hasEngine: true))
        #expect(!applies(allowIdle: true))
        #expect(!applies(arguments: ["-NSAppSleepDisabled", "NO"]))
        #expect(!applies(remembered: ["com.example.Editor"]))
        #expect(applies(remembered: ["com.example.Other"]))
        #expect(!applies("com.apple.Safari", remembered: ["com.apple.Safari"]))
        #expect(!applies("com.jetbrains.intellij", contents: ["Info.plist", "MacOS", "jbr"], plugIns: ["jbr.jdk"]))
        #expect(!applies("com.example.Java", contents: ["Info.plist", "Java", "MacOS"]))
        #expect(!applies("org.qt-project.Designer", frameworks: ["QtWidgets.framework"]))
        #expect(!applies("org.python.IDLE", frameworks: ["Python.framework"]))
        #expect(!applies("com.apple.Java", frameworks: ["Python.framework"]))
        #expect(applies("com.example.Editor", frameworks: ["Sparkle.framework"]))
        #expect(!applies("com.jetbrains.toolbox", contents: ["Info.plist", "MacOS", "jre"]))
        #expect(!applies("com.jetbrains.goland", contents: ["Info.plist", "MacOS", "jbr"]))
        #expect(!applies("com.example.Shouty", contents: ["Info.plist", "MacOS", "JRE"]))
        #expect(!applies("com.microsoft.teams2", frameworks: ["MSWebView2.framework"]))
    }
}
