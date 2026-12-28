@testable import HarnessClient
import Testing

private func app(_ name: String) -> KnownApp { KnownApp(name: name, id: "id." + name) }

private let apps = ["Google Chrome", "Safari", "Trails", "Trails Dev", "Visual Studio Code", "WhatsApp", "Microsoft Word", "System Settings", "Notes", "Voice Memos"].map(app)

@Suite struct KnownAppTests {
    @Test(arguments: [
        ("Chrome", ["Google Chrome"]), ("chrome", ["Google Chrome"]), ("google chrome", ["Google Chrome"]), ("VS Code", ["Visual Studio Code"]),
        ("vs code", ["Visual Studio Code"]), ("code", ["Visual Studio Code"]), ("whats app", ["WhatsApp"]), ("Word", ["Microsoft Word"]), ("settings", ["System Settings"]),
        ("Trails", ["Trails", "Trails Dev"]), ("trails dev", ["Trails Dev"]), ("Safary", ["Safari"]), ("Photoshop", []), ("", []), ("note", []),
    ])
    func anAppIsFoundByWhatPeopleCallIt(said: String, names: [String]) {
        #expect(KnownApp.matching(said, in: apps).map(\.name) == names)
    }

    @Test(arguments: [
        ("Trails Dev", "Trails Dev"), ("the dev one", "Trails Dev"), ("dev.", "Trails Dev"), ("Trails", "Trails"), ("the first one", "Trails"), ("2", "Trails Dev"),
        ("number two please", "Trails Dev"), ("the normal one", "Trails"), ("one", "Trails"), ("the last one", "Trails Dev"),
    ])
    func anAnswerPicksOne(said: String, name: String) {
        #expect(KnownApp.picked(by: said, from: [app("Trails"), app("Trails Dev")])?.name == name)
    }

    @Test func anAnswerThatPicksNoneOrSeveralIsNone() {
        for said in ["the blue one", "three", "scroll down", ""] { #expect(KnownApp.picked(by: said, from: [app("Trails"), app("Trails Dev")]) == nil, "\(said)") }
        #expect(KnownApp.picked(by: "trails", from: [app("Trails Dev"), app("Trails Beta")]) == nil)
    }

    @Test func aModelNamesTheOneItMeans() throws {
        #expect(try TalkSession.find("Chrome", in: apps) == "id.Google Chrome")
        #expect(try TalkSession.find("Trails", in: apps) == "id.Trails")
        #expect(try TalkSession.find("Unheard Of", in: apps) == "Unheard Of")
        #expect(throws: LineProblem.self) { try TalkSession.find("Trails", in: [app("Trails Dev"), app("Trails Beta")]) }
    }

    @Test(arguments: ["Claude", "Claude desktop", "the Claude desktop app", "my Claude window"])
    func anAppIsFoundWithTheWordsAroundItsName(said: String) {
        let apps = [KnownApp(name: "Claude", id: "a.claude"), KnownApp(name: "Calendar", id: "a.calendar"), KnownApp(name: "Clock", id: "a.clock"), KnownApp(name: "Remote Desktop", id: "a.remote")]
        #expect(KnownApp.matching(said, in: apps).map(\.name) == ["Claude"])
    }

    @Test func aNameWithSuchAWordIsFoundFirst() {
        let apps = [KnownApp(name: "Trails", id: "a.trails"), KnownApp(name: "Remote Desktop", id: "a.remote")]
        #expect(KnownApp.matching("remote desktop", in: apps).map(\.name) == ["Remote Desktop"])
        #expect(KnownApp.matching("the app", in: apps).isEmpty)
    }
}
