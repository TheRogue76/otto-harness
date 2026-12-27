import Foundation
import HarnessCore
import HarnessImaging
import Testing
@testable import HarnessLinux

struct LinuxSecretsTests {
    private static let field = CGRect(x: 20, y: 40, width: 100, height: 30)
    private static let untold: CGRect? = nil

    private static func window(
        _ id: Int, _ appID: String, _ frame: CGRect = CGRect(x: 100, y: 100, width: 300, height: 200), stack: Int? = nil, visible: Bool = true
    ) -> CompositorWindow {
        CompositorWindow(id: id, title: appID, appID: appID, frame: frame, focused: false, visible: visible, stack: stack)
    }

    @Test func aFieldIsBlackedOutWithSomeToSpare() {
        #expect(LinuxSecrets.areas(before: ["/a": Self.field], after: ["/a": Self.field]) == [CGRect(x: 18, y: 38, width: 104, height: 34)])
        #expect(LinuxSecrets.areas(before: [:], after: [:]) == [])
    }

    @Test func aFieldThatMovedIsBlackedOutAllTheWay() throws {
        let areas = try #require(LinuxSecrets.areas(before: ["/a": Self.field], after: ["/a": Self.field.offsetBy(dx: 0, dy: 100)]))
        #expect(areas == [CGRect(x: 18, y: 38, width: 104, height: 134)])
    }

    @Test func aFieldThatCameOrWentCountsToo() {
        #expect(LinuxSecrets.areas(before: ["/a": Self.field], after: [:])?.count == 1)
        #expect(LinuxSecrets.areas(before: ["/a": Self.field], after: ["/b": Self.field])?.count == 2)
    }

    @Test func aFieldWhosePlaceCantBeToldHidesEverything() {
        #expect(LinuxSecrets.areas(before: ["/a": Self.untold], after: ["/a": Self.field]) == nil)
        #expect(LinuxSecrets.areas(before: ["/a": Self.field], after: ["/a": Self.field, "/b": Self.untold]) == nil)
    }

    private static func picture(_ width: Int, _ height: Int, scale: Double, cut: CGPoint = .zero) -> WindowPicture {
        WindowPicture(png: PNG.encode(Bitmap(width: width, height: height, color: .white)), scale: scale, cut: cut)
    }

    @Test func theRightPixelsAreBlackAtEveryScale() throws {
        for scale in [1.0, 1.25, 2.0] {
            let image = try PNG.decode(try LinuxSecrets.blackened(Self.picture(Int(200 * scale), Int(100 * scale), scale: scale), [Self.field]))
            #expect(image.color(x: Int(70 * scale), y: Int(55 * scale)) == .black)
            #expect(image.color(x: Int(20 * scale), y: Int(40 * scale)) == .black)
            #expect(image.color(x: Int(120 * scale) - 1, y: Int(70 * scale) - 1) == .black)
            #expect(image.color(x: Int(14 * scale), y: Int(55 * scale)) == .white)
            #expect(image.color(x: Int(70 * scale), y: Int(76 * scale)) == .white)
        }
    }

    @Test func aWindowPartlyOffTheScreenIsMeasuredFromItsOwnCorner() throws {
        let image = try PNG.decode(try LinuxSecrets.blackened(Self.picture(150, 100, scale: 1, cut: CGPoint(x: 50, y: 0)), [Self.field]))
        #expect(image.color(x: 0, y: 50) == .black)
        #expect(image.color(x: 60, y: 50) == .black)
        #expect(image.color(x: 80, y: 50) == .white)
    }

    @Test func withNoPlaceToGoByAllIsBlack() throws {
        let image = try PNG.decode(try LinuxSecrets.blackened(Self.picture(20, 10, scale: 2), nil))
        #expect(image == Bitmap(width: 20, height: 10, color: .black))
    }

    @Test func whatIsInFrontOfAWindowIsToldFromWhatIsBehind() {
        let own = Self.window(1, "org.example.Notes", stack: 1), front = Self.window(2, "org.example.Mail", stack: 2), back = Self.window(3, "org.example.Files", stack: 0)
        let apart = Self.window(4, "org.example.Maps", CGRect(x: 600, y: 100, width: 100, height: 100), stack: 3)
        let ours = Self.window(5, "io.github.therogue76.Otto.Marker", stack: 4)
        #expect(LinuxSecrets.over(own, in: [own, front, back, apart, ours]).map(\.id) == [2])
        #expect(LinuxSecrets.over(own, in: [own, Self.window(6, "org.example.Mail", stack: 5, visible: false)]).isEmpty)
    }

    @Test func anythingWhereAWindowOutOfSightWouldBeCounts() {
        let own = Self.window(1, "org.example.Notes", stack: 1, visible: false), back = Self.window(3, "org.example.Files", stack: 0)
        #expect(LinuxSecrets.over(own, in: [own, back]).map(\.id) == [3])
    }

    @Test func appsThatKeepPasswordsAreFoundInFrontOfAWindowEvenOneThatMoved() {
        let own = Self.window(1, "org.example.Notes", stack: 3), keeper = Self.window(2, "org.keepassxc.KeePassXC", stack: 1)
        #expect(LinuxSecrets.isKept(keeper))
        #expect(!LinuxSecrets.isKept(own))
        #expect(LinuxSecrets.keepers(over: own, in: [own, keeper]).isEmpty)
        var moved = own
        moved.frame.origin.x += 10
        #expect(LinuxSecrets.keepers(over: own, in: [moved, keeper]).map(\.id) == [2])
    }

    @Test func whatIsHiddenIsSaid() {
        #expect(LinuxSecrets.notice(fields: 0, covers: []) == nil)
        #expect(LinuxSecrets.notice(fields: 1, covers: [])?.message == "The password field is blacked out.")
        #expect(LinuxSecrets.notice(fields: 3, covers: [])?.message == "3 password fields are blacked out.")
        #expect(LinuxSecrets.notice(fields: 0, covers: ["Vault"])?.message == "“Vault” is in front of the window and shows passwords, so that part is black.")
    }
}
