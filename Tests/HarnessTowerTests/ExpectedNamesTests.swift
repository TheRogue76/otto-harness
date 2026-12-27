import HarnessClient
import Testing
@testable import HarnessTower

struct ExpectedNamesTests {
    @Test func namesAreCleanedOrLeftOut() {
        #expect(ExpectedNames.cleaned("  Café   Fünf ") == "Cafe Funf")
        #expect(ExpectedNames.cleaned("Save as…") == "Save as")
        #expect(ExpectedNames.cleaned("Don’t Save") == "Don't Save")
        #expect(ExpectedNames.cleaned("Node.js") == "Node.js")
        for bad in ["", "12", "x", "7 8", "Open the file with another app", "日本語", "Save :3", "#a #b", "a/b", "Rock & Roll"] where bad != "Save :3" { #expect(ExpectedNames.cleaned(bad) == nil, "\(bad)") }
        #expect(ExpectedNames.cleaned("Save :3") == "Save 3")
    }

    @Test func theCommandsAreKnownAndCanBeSpelled() {
        for command in ExpectedNames.commands {
            #expect(ExpectedNames.cleaned(command) == command)
            #expect(SpokenRequest.understood(command) != nil || SpokenRequest.understood("\(command) Trail Maps") != nil, "\(command)")
        }
    }

    @Test func whatIsInFrontAndRunningComesFirst() {
        let apps = [KnownApp(name: "Maps", id: "maps", isRunning: false), KnownApp(name: "Files", id: "files", isRunning: true), KnownApp(name: "Trail", id: "trail", isRunning: true)]
        #expect(ExpectedNames.picked(apps: apps, front: "Trail", labels: ["Heron Pass", "maps", "3"]) == ExpectedNames.commands + ["Trail", "Files", "Heron Pass", "maps"])
        #expect(ExpectedNames.picked(apps: [], front: "Trail", labels: ["open", "next tab"]) == ExpectedNames.commands + ["Trail"])
        let many = (1...90).map { KnownApp(name: "App \($0)", id: "\($0)", isRunning: false) }
        #expect(ExpectedNames.picked(apps: many, front: nil, labels: ["Export"]).count == ExpectedNames.most)
    }
}
