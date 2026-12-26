import Foundation
@testable import HarnessLinux
import Testing

struct StartAtLoginTests {
    @Test func turnsOnAndOff() throws {
        let config = FileManager.default.temporaryDirectory.appendingPathComponent("start-at-login-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: config) }
        let environment = ["XDG_CONFIG_HOME": config]
        let appID = "io.github.therogue76.Otto"
        #expect(!StartAtLogin.isOn(appID: appID, environment: environment))

        try StartAtLogin.set(true, appID: appID, appName: "Otto", executable: "/usr/bin/otto-helper", environment: environment)
        #expect(StartAtLogin.isOn(appID: appID, environment: environment))
        let entry = try String(contentsOfFile: "\(config)/autostart/\(appID).desktop", encoding: .utf8)
        #expect(entry.contains("Exec=/usr/bin/otto-helper") && entry.contains("Name=Otto"))

        try StartAtLogin.set(false, appID: appID, appName: "Otto", executable: "/usr/bin/otto-helper", environment: environment)
        #expect(!StartAtLogin.isOn(appID: appID, environment: environment))
    }

    @Test func glyphTakesTheColourAndTheAttentionDot() {
        let plain = TrayIcon.glyph(color: "#bebebe", dot: false)
        #expect(plain.contains("stroke=\"#bebebe\"") && !plain.contains("#FF450F"))
        #expect(TrayIcon.glyph(color: "#ffffff", dot: true).contains("fill=\"#FF450F\""))
    }
}
