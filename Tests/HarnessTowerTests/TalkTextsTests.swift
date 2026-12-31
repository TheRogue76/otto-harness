import Foundation
import HarnessClient
import HarnessProtocol
@testable import HarnessTower
import Testing

struct TalkTextsTests {
    private func talk(_ thinker: String = "none", provider: String? = nil, address: String = "", isOn: Bool = true, keys: String? = nil) -> TowerState.Talk {
        .init(isOn: isOn, keys: keys, suggestedKeys: "Ctrl+Alt+Space", thinker: thinker, provider: provider, address: address)
    }

    @Test func theSwitchNamesTheKeysTheBarHasOrWouldAskFor() {
        #expect(TalkTexts.title(of: talk(keys: "Super+O")) == "Ask Otto with Super+O")
        #expect(TalkTexts.title(of: talk()) == "Ask Otto")
        #expect(TalkTexts.title(of: talk(isOn: false)) == "Ask Otto with Ctrl+Alt+Space")
    }

    @Test func whatStopsTheBarIsSaidBeforeWhatIsWrongWithItsKeys() {
        var state = talk()
        #expect(TalkTexts.problem(of: state) == nil)
        state.shortcutProblem = "The keys are taken."
        #expect(TalkTexts.problem(of: state) == "The keys are taken. The Ask Otto button in the panel opens the bar too.")
        state.unavailable = "This desktop has no bar."
        #expect(TalkTexts.problem(of: state) == "This desktop has no bar.")
    }

    @Test func aDesktopWithoutShortcutsLeadsToTheSetupThatShowsHow() {
        var state = talk()
        state.canAskForKeys = false
        #expect(TalkTexts.problem(of: state)?.contains("Go through the setup again") == true)
        state.isOn = false
        #expect(TalkTexts.problem(of: state) == nil)
    }

    @Test func alwaysListeningNamesTheKeysAndWhatAHeadsetDoesMeanwhile() {
        #expect(SpeechTexts.always(isOn: false, keys: nil, isHeadset: true) == "Off, the microphone is on only while you hold the shortcut.")
        let isOn = SpeechTexts.always(isOn: true, keys: "Ctrl+Alt+Space", isHeadset: true)
        #expect(isOn.hasPrefix("Press Ctrl+Alt+Space to start and again to stop."))
        #expect(isOn.hasSuffix("Your Bluetooth headset plays music in call quality meanwhile."))
        #expect(SpeechTexts.always(isOn: true, keys: nil, isHeadset: false).hasSuffix("With a Bluetooth headset, music plays in call quality meanwhile."))
        #expect(SpeechTexts.always(isOn: true, keys: nil, isHeadset: false, escapeWaits: true).hasSuffix("Escape stops it too once you have logged out and back in."))
        #expect(!SpeechTexts.always(isOn: false, keys: nil, isHeadset: false, escapeWaits: true).contains("Escape"))
        #expect(!SpeechTexts.hears(isAlways: true).contains("hold"))
    }

    @Test func theBarAndTheCardSayWhichKeysDoWhat() {
        #expect(SpeechTexts.stops("Escape") == "Escape to stop")
        #expect(SpeechTexts.stops(nil).isEmpty)
        #expect(SpeechTexts.asksMore(isAlways: true, keys: "Ctrl+Alt+Space") == "Go on talking to ask more")
        #expect(SpeechTexts.asksMore(isAlways: false, keys: "Ctrl+Alt+Space") == "Ctrl+Alt+Space to ask more")
        #expect(SpeechTexts.asksMore(isAlways: false, keys: nil).isEmpty)
    }

    @Test func theProviderInUseIsKnownByItsToolOrItsAddress() {
        #expect(TalkTexts.current(talk()) == nil)
        #expect(TalkTexts.current(talk("claudeCode")) == .claude)
        #expect(TalkTexts.current(talk("openCode", provider: "deepSeek")) == .deepSeek)
        #expect(TalkTexts.current(talk("openCode")) == .openRouter)
        #expect(TalkTexts.current(talk("openCode", provider: "claude")) == .openRouter)
        #expect(TalkTexts.current(talk("codex")) == .openAI)
        #expect(TalkTexts.current(talk("model", address: "https://api.openai.com/v1")) == .openAI)
        #expect(TalkTexts.current(talk("model", address: "http://localhost:11434/v1")) == .local)
    }

    @Test func aProviderIsInUseTheWayItWasPicked() {
        let key = talk("model", address: "https://api.anthropic.com/v1")
        #expect(TalkTexts.isInUse(.claude, .key, key))
        #expect(!TalkTexts.isInUse(.claude, .tool, key))
        #expect(TalkTexts.isInUse(.claude, .tool, talk("claudeCode")))
        #expect(!TalkTexts.isInUse(.openRouter, .tool, talk("openCode", provider: "deepSeek")))
        #expect(TalkTexts.isInUse(.openAI, .tool, talk("codex", provider: "openAI")))
        #expect(!TalkTexts.isInUse(.openAI, .key, talk("codex", provider: "openAI")))
    }

    @Test func theNoteSaysWhoGetsWhat() {
        let what = "gets your request, the names of your open apps and the text of the window you’re in."
        #expect(TalkTexts.note(talk()) { _ in true } == "Nothing leaves this computer.")
        #expect(TalkTexts.note(talk("claudeCode")) { _ in true } == "Claude Code \(what)")
        #expect(TalkTexts.note(talk("openCode")) { _ in true } == "OpenCode, and the model it uses, \(what)")
        #expect(TalkTexts.note(talk("codex", provider: "openAI")) { _ in true } == "Codex \(what)")
        #expect(TalkTexts.note(talk("model", address: "https://api.openai.com/v1")) { _ in false } == "OpenAI \(what)")
        #expect(TalkTexts.note(talk("model", address: "http://localhost:1234/v1")) { _ in false } == "Your server \(what)")
    }

    @Test func aToolThatIsGoneIsSaidToBe() {
        #expect(TalkTexts.note(talk("claudeCode")) { _ in false }.hasPrefix("Claude Code was picked and isn’t on this computer"))
    }

    @Test func withoutAKeyringTheWaysThatNeedNoneAreOffered() {
        #expect(TalkTexts.withoutKeyring(.claude, "No keyring.") == "No keyring. Use Claude Code, or a local model that needs no key.")
        #expect(TalkTexts.withoutKeyring(.openAI, "No keyring.") == "No keyring. Use Codex, or a local model that needs no key.")
        #expect(TalkTexts.withoutKeyring(.gemini, "No keyring.") == "No keyring. Use one of the tools, or a local model that needs no key.")
        #expect(TalkTexts.withoutKeyring(.local, "No keyring.") == "No keyring. A server that needs no key works all the same.")
    }

    @Test func theFieldSaysWhetherThereIsAKey() {
        #expect(TalkTexts.keyHint(.openAI, hasKey: true) == "Key kept in your keyring. Type to change it")
        #expect(TalkTexts.keyHint(.openAI, hasKey: false) == "Key, kept in your keyring")
        #expect(TalkTexts.keyHint(.local, hasKey: false) == "Key, only if your server needs one")
    }
}

struct ModelSearchTests {
    private let models = (0..<9).map { "trail-\($0.isMultiple(of: 2) ? "small" : "large")-\($0)" }

    @Test func theModelInUseComesFirstUntilSomethingIsTyped() {
        let shown = ModelSearch.shown(models, chosen: "trail-large-7", wanted: "")
        #expect(shown.count == ModelSearch.most)
        #expect(shown.first == "trail-large-7")
        #expect(Set(shown).count == shown.count)
        #expect(ModelSearch.shown(models, chosen: "trail-large-7", wanted: "small").first == "trail-small-0")
    }

    @Test func everyWordHasToBeThere() {
        #expect(ModelSearch.shown(models, chosen: nil, wanted: "LARGE trail 3") == ["trail-large-3"])
        #expect(ModelSearch.shown(models, chosen: nil, wanted: "orchard").isEmpty)
    }

    @Test func aModelInUseShowsBeforeTheListIsThere() {
        #expect(ModelSearch.shown([], chosen: "trail-large-7", wanted: "") == ["trail-large-7"])
        #expect(ModelSearch.shown([], chosen: "", wanted: "").isEmpty)
    }
}

struct ProviderLogoTests {
    private func folder(_ files: [String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("otto-logos-\(UUID().uuidString)")
        for file in files {
            let url = root.appendingPathComponent(file)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
        }
        return root
    }

    @Test func aLogoIsFoundBesideAnInstalledProgramAndInACheckout() throws {
        let installed = try folder(["share/otto-harness/providers/claude.svg", "libexec/otto-harness/otto-tower"])
        let checkout = try folder(["Resources/branding/providers/gemini.png", ".build/debug/otto-tower"])
        defer { for root in [installed, checkout] { try? FileManager.default.removeItem(at: root) } }
        #expect(ProviderLogo.file(.claude, program: installed.path + "/libexec/otto-harness/otto-tower") == installed.path + "/share/otto-harness/providers/claude.svg")
        #expect(ProviderLogo.file(.gemini, program: checkout.path + "/.build/debug/otto-tower") == checkout.path + "/Resources/branding/providers/gemini.png")
        #expect(ProviderLogo.file(.openAI, program: checkout.path + "/.build/debug/otto-tower") == nil)
    }

    @Test func everyProviderHasItsLogoInTheRepository() {
        for provider in AIProvider.allCases where provider != .local { #expect(ProviderLogo.file(provider, program: #filePath) != nil, "\(provider)") }
    }
}
