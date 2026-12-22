import AppKit
import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import HarnessMac

/// A picture `width` × `height` pixels, white with `text` drawn in black, then `pixel` (when given)
/// set to red.
private func picture(_ text: String, width: Int = 480, height: Int = 120, pixel: (x: Int, y: Int)? = nil) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
        .font: CTFontCreateWithName("Helvetica" as CFString, 36, nil), .foregroundColor: CGColor(red: 0, green: 0, blue: 0, alpha: 1),
    ]))
    context.textPosition = CGPoint(x: 20, y: CGFloat(height) / 2 - 12)
    CTLineDraw(line, context)
    if let pixel {
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: pixel.x, y: pixel.y, width: 1, height: 1))
    }
    return context.makeImage()!
}

struct OCRTests {
    @Test func linesReadTopToBottomThenLeftToRight() {
        let lines: [(box: CGRect, text: String)] = [
            (CGRect(x: 0.6, y: 0.80, width: 0.2, height: 0.04), "Sign in"),
            (CGRect(x: 0.1, y: 0.10, width: 0.3, height: 0.04), "Footer"),
            (CGRect(x: 0.1, y: 0.81, width: 0.3, height: 0.04), "Example"),
            (CGRect(x: 0.1, y: 0.50, width: 0.8, height: 0.05), "Access Temporarily Blocked"),
        ]
        #expect(OCRService.inReadingOrder(lines) == ["Example", "Sign in", "Access Temporarily Blocked", "Footer"])
        #expect(OCRService.inReadingOrder([]) == [])
    }

    @Test func aMissingOrEmptyBoxFallsBackToTheLinesBox() {
        let line = CGRect(x: 0.1, y: 0.5, width: 0.8, height: 0.05)
        #expect(OCRService.usableBox(nil, line: line) == line)
        #expect(OCRService.usableBox(.zero, line: line) == line)
        let part = CGRect(x: 0.3, y: 0.5, width: 0.2, height: 0.05)
        #expect(OCRService.usableBox(part, line: line) == part)
        #expect(OCRService.windowRect(line, size: CGSize(width: 1000, height: 800)).minX == 100)
    }

    @Test func picturesShareAKeyOnlyWhenTheirPixelsMatch() throws {
        let key = try #require(OCRService.pictureKey(of: picture("Hello, Otto")))
        #expect(OCRService.pictureKey(of: picture("Hello, Otto")) == key)
        #expect(OCRService.pictureKey(of: picture("Hello, Otto", pixel: (400, 10))) != key)
        #expect(OCRService.pictureKey(of: picture("Hello, Otto", width: 481)) != key)
    }

    @Test func aSecondReadingOfTheSamePixelsGivesTheSameResult() throws {
        let image = picture("Hello, Otto")
        OCRService.recognitions.forget(try #require(OCRService.pictureKey(of: image)))
        let size = CGSize(width: 240, height: 60)
        let first = try OCRService.read("Otto", exact: false, image: image, size: size)
        let second = try OCRService.read("Otto", exact: false, image: picture("Hello, Otto"), size: size)
        #expect(first.reused == 0)
        #expect(second.reused > 0)
        #expect(second.matches == first.matches)
        #expect(second.lines == first.lines)
        let full = CGSize(width: 480, height: 120)
        let other = try OCRService.read("Hello", exact: false, image: image, size: full)
        let fresh = try OCRService.recognizeNow(image).lines.compactMap {
            OCRService.match("Hello", exact: false, in: $0.text, lineBox: $0.box, size: full)
        }
        #expect(other.reused > 0)
        #expect(!fresh.isEmpty)
        #expect(other.matches == fresh)
    }
}
