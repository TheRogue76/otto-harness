import CoreGraphics
@testable import HarnessMac
import Testing

@Suite struct HidingTests {
    @Test func onlyTheAreaTurnsBlack() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        func context() throws -> CGContext {
            try #require(CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 40, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        }
        let white = try context()
        white.setFillColor(CGColor(gray: 1, alpha: 1))
        white.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        let image = try #require(white.makeImage())
        let covered = try #require(ScreenshotService.covering([CGRect(x: 2, y: 1, width: 3, height: 2)], of: image))
        let read = try context()
        read.draw(covered, in: CGRect(x: 0, y: 0, width: 10, height: 10))
        let bytes = try #require(read.data).assumingMemoryBound(to: UInt8.self)
        var black: Set<[Int]> = []
        for y in 0..<10 { for x in 0..<10 where bytes[y * 40 + x * 4] < 128 { black.insert([x, y]) } }
        #expect(black == [[2, 1], [3, 1], [4, 1], [2, 2], [3, 2], [4, 2]])
    }
}
