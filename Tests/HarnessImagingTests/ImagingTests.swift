import Foundation
import Testing
@testable import HarnessImaging

struct PNGTests {
    @Test func decodesAnRGBImageThatUsesEveryRowFilter() throws {
        let data = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAMAAAAFCAIAAAAPE8H1AAAAMElEQVR42mNgEDnBZXRCJOAEo5HIAi45BiBiMmK4AUHMKVwicvxvgIgFyONiYAAiACy4Cz14JbTdAAAAAElFTkSuQmCC"))
        let image = try PNG.decode(data)
        #expect(image.width == 3 && image.height == 5)
        for y in 0..<5 {
            for x in 0..<3 {
                let expected = Bitmap.Color(red: UInt8(10 * x + 50 * y), green: UInt8(20 + 30 * x), blue: UInt8(200 - 40 * y))
                #expect(image.color(x: x, y: y) == expected, "pixel \(x),\(y)")
            }
        }
        #expect(try PNG.size(of: data) == (3, 5))
    }

    @Test func decodesAPaletteWithTransparency() throws {
        let data = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAMAAABFaP0WAAAACVBMVEX/AAAA/wAAAP8tSs2KAAAAAnRSTlP/gAgPs2oAAAAOSURBVHjaY2BgZGBiAAAADgAE2+AyjgAAAABJRU5ErkJggg=="))
        let image = try PNG.decode(data)
        #expect(image.color(x: 0, y: 0) == Bitmap.Color(red: 255, green: 0, blue: 0))
        #expect(image.color(x: 1, y: 0) == Bitmap.Color(red: 0, green: 255, blue: 0, alpha: 128))
        #expect(image.color(x: 0, y: 1) == Bitmap.Color(red: 0, green: 0, blue: 255))
    }

    @Test func roundTripsWithEveryFilter() throws {
        var pixels: [UInt8] = []
        for index in 0..<(7 * 6) { pixels += [UInt8(index * 5 % 256), UInt8(index * 11 % 256), UInt8(255 - index), UInt8(index % 2 == 0 ? 255 : 90)] }
        let image = Bitmap(width: 7, height: 6, pixels: pixels)
        for filter in PNG.Filter.allCases {
            #expect(try PNG.decode(PNG.encode(image, filters: [filter])) == image, "\(filter)")
        }
        #expect(try PNG.decode(PNG.encode(image, filters: PNG.Filter.allCases)) == image)
        #expect(try PNG.decode(PNG.encode(image)) == image)
    }

    @Test func refusesWhatIsntAPNG() {
        #expect(throws: PNG.DecodeError.notPNG) { try PNG.decode(Data("hello".utf8)) }
        var broken = [UInt8](PNG.encode(Bitmap(width: 2, height: 2, color: .white)))
        broken.removeLast(30)
        #expect(throws: PNG.DecodeError.self) { try PNG.decode(Data(broken)) }
    }
}

struct BitmapTests {
    @Test func shrinksByAveraging() {
        let row: [UInt8] = [255, 255, 255, 255] + [0, 0, 0, 255] + [0, 0, 0, 255] + [0, 0, 0, 255]
        let image = Bitmap(width: 4, height: 2, pixels: row + row)
        let half = image.resized(by: 0.5)
        #expect(half.width == 2 && half.height == 1)
        #expect(half.color(x: 0, y: 0) == Bitmap.Color(red: 128, green: 128, blue: 128))
        #expect(half.color(x: 1, y: 0) == Bitmap.Color(red: 0, green: 0, blue: 0))
        #expect(image.resized(by: 2).width == 8)
    }

    @Test func cropsAndClips() throws {
        let image = Bitmap(width: 10, height: 10, color: .white)
        let cropped = try #require(image.cropped(x: 8, y: -2, width: 5, height: 5))
        #expect(cropped.width == 2 && cropped.height == 3)
        #expect(image.cropped(x: 20, y: 0, width: 5, height: 5) == nil)
    }
}
