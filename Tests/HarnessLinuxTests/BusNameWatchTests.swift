import HarnessDBus
@testable import HarnessLinux
import Testing

struct BusNameWatchTests {
    private func signal(_ body: [DBusValue], sender: String = "org.freedesktop.DBus") -> DBusMessage {
        var message = DBusMessage(kind: .signal, path: "/org/freedesktop/DBus", interface: "org.freedesktop.DBus", member: "NameOwnerChanged", body: body)
        message.sender = sender
        return message
    }

    @Test func readsWhoHasANameNow() {
        let name = TrayIcon.hostName
        #expect(BusNameWatch.change(in: signal([.string(name), .string(""), .string(":1.7")])) == .init(name: name, isOwned: true))
        #expect(BusNameWatch.change(in: signal([.string(name), .string(":1.7"), .string(":1.9")])) == .init(name: name, isOwned: true))
        #expect(BusNameWatch.change(in: signal([.string(name), .string(":1.7"), .string("")])) == .init(name: name, isOwned: false))
    }

    @Test func believesOnlyTheBus() {
        #expect(BusNameWatch.change(in: signal([.string(TrayIcon.hostName), .string(""), .string(":1.7")], sender: ":1.7")) == nil)
        #expect(BusNameWatch.change(in: signal([.string(TrayIcon.hostName)])) == nil)
    }
}
