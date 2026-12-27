import Foundation
import HarnessCore
import HarnessImaging
import HarnessProtocol
import Testing
@testable import HarnessLinux

struct LinuxScreenImagingTests {
    private let tsv = """
        level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext
        1\t1\t0\t0\t0\t0\t0\t0\t1080\t2400\t-1\t
        4\t1\t1\t1\t1\t0\t100\t200\t300\t40\t-1\t
        5\t1\t1\t1\t1\t1\t100\t200\t120\t40\t96\tTap
        5\t1\t1\t1\t1\t2\t240\t200\t160\t40\t95\tme
        5\t1\t2\t1\t1\t1\t500\t900\t200\t50\t91\tGREET
        """

    @Test func groupsWordsIntoLines() {
        let lines = LinuxScreenImaging.lines(fromTSV: tsv)
        #expect(lines.map(\.text) == ["Tap me", "GREET"])
    }

    @Test func matchesLikeTheMacDoes() throws {
        let lines = LinuxScreenImaging.lines(fromTSV: tsv)
        let all = lines.compactMap { LinuxScreenImaging.match(nil, exact: false, in: $0, pointsPerPixel: 0.5) }
        #expect(all.map(\.text) == ["Tap me", "GREET"])
        #expect(all[0].frame == CGRect(x: 50, y: 100, width: 150, height: 20))
        let part = try #require(LinuxScreenImaging.match("me", exact: false, in: lines[0], pointsPerPixel: 1))
        #expect(part.text == "me" && part.line == "Tap me")
        #expect(part.frame == CGRect(x: 240, y: 200, width: 160, height: 40))
        #expect(LinuxScreenImaging.match("tap me", exact: true, in: lines[0], pointsPerPixel: 1)?.text == "Tap me")
        #expect(LinuxScreenImaging.match("tap", exact: true, in: lines[0], pointsPerPixel: 1) == nil)
        #expect(LinuxScreenImaging.match("nothing", exact: false, in: lines[0], pointsPerPixel: 1) == nil)
    }

    @Test func rendersResizedAndCropped() throws {
        let png = PNG.encode(Bitmap(width: 400, height: 800, color: .white))
        let imaging = LinuxScreenImaging(path: "/nonexistent")
        let whole = try imaging.render(png, request: ScreenRender(maxSize: 400, screenSize: CGSize(width: 400, height: 800)))
        #expect(whole.width == 200 && whole.height == 400)
        #expect(whole.scale == 0.5)
        let cropped = try imaging.render(png, request: ScreenRender(
            maxSize: 0, screenSize: CGSize(width: 400, height: 800), crop: CGRect(x: 100, y: 200, width: 50, height: 60)
        ))
        #expect(cropped.width == 50 && cropped.height == 60)
        #expect(cropped.crop == Rect(x: 100, y: 200, width: 50, height: 60))
        #expect(cropped.scale == 1)
        let small = try imaging.render(png, request: ScreenRender(
            maxSize: 400, screenSize: CGSize(width: 400, height: 800), crop: CGRect(x: 100, y: 200, width: 50, height: 60)
        ))
        #expect(small.width == 50 && small.height == 60)
        #expect(small.scale == 1)
        #expect(small.crop == Rect(x: 100, y: 200, width: 50, height: 60))
        let long = try imaging.render(png, request: ScreenRender(
            maxSize: 100, screenSize: CGSize(width: 400, height: 800), crop: CGRect(x: 0, y: 100, width: 400, height: 200)
        ))
        #expect(long.width == 100 && long.height == 50)
        #expect(long.scale == 0.25)
        #expect(long.crop == Rect(x: 0, y: 100, width: 400, height: 200))
        let sharp = PNG.encode(Bitmap(width: 800, height: 1600, color: .white))
        let doubled = try imaging.render(sharp, request: ScreenRender(
            maxSize: 400, screenSize: CGSize(width: 400, height: 800), crop: CGRect(x: 100, y: 200, width: 50, height: 60)
        ))
        #expect(doubled.width == 100 && doubled.height == 120)
        #expect(doubled.scale == 2)
        let screen = CGSize(width: 400, height: 800)
        let fractional = try imaging.render(png, request: ScreenRender(maxSize: 768, screenSize: screen, crop: CGRect(x: 10.5, y: 20.25, width: 15.5, height: 9.5)))
        #expect(fractional.width == 16 && fractional.height == 10)
        #expect(fractional.crop == Rect(x: 10, y: 20, width: 16, height: 10))
        #expect(fractional.scale == 1)
        let sharpFraction = try imaging.render(sharp, request: ScreenRender(maxSize: 768, screenSize: screen, crop: CGRect(x: 10, y: 20, width: 10.25, height: 5)))
        #expect(sharpFraction.width == 21 && sharpFraction.height == 10)
        #expect(sharpFraction.crop == Rect(x: 10, y: 20, width: 10.5, height: 5))
        #expect(sharpFraction.scale == 2)
        let pastTheEdge = try imaging.render(png, request: ScreenRender(maxSize: 768, screenSize: screen, crop: CGRect(x: 380, y: -10, width: 50, height: 40)))
        #expect(pastTheEdge.width == 20 && pastTheEdge.height == 30)
        #expect(pastTheEdge.crop == Rect(x: 380, y: 0, width: 20, height: 30))
        #expect(pastTheEdge.scale == 1)
        let outside = try imaging.render(png, request: ScreenRender(maxSize: 768, screenSize: screen, crop: CGRect(x: 500, y: 10, width: 20, height: 20)))
        #expect(outside.crop == nil && outside.width == 384)
        #expect(throws: ScreenImagingError.self) { try imaging.render(Data("nope".utf8), request: ScreenRender(maxSize: 0, screenSize: .zero)) }
    }

    @Test func saysHowToInstallTesseract() async {
        let imaging = LinuxScreenImaging(path: "/nonexistent")
        await #expect(throws: RPCError.self) {
            try await imaging.findText("x", exact: false, inPNG: PNG.encode(Bitmap(width: 1, height: 1)), size: CGSize(width: 1, height: 1))
        }
    }
}

struct AbsentWindowTests {
    @Test func aPictureOfAWindowThatIsntShowingSaysSoInSway() {
        var window = CompositorWindow(title: "Trails", frame: CGRect(x: 0, y: 0, width: 800, height: 600), focused: false, visible: true)
        #expect(LinuxDesktop.absent(window, from: "Sway") == nil)
        window.visible = false
        #expect(LinuxDesktop.absent(window, from: "Sway")?.kind == "covered")
        #expect(LinuxDesktop.absent(window, from: "GNOME Shell") == nil)
    }
}
