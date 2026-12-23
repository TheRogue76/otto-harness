import CoreGraphics
import Foundation
import HarnessCore
import HarnessProtocol
import ImageIO

/// Device screenshots rendered with Core Graphics and read with on-device text recognition.
public struct MacScreenImaging: ScreenImaging {
    public init() {}

    /// The screenshot cropped to `request.crop` at the captured resolution, then made to fit
    /// `request.maxSize` on its longest edge, with labels and a grid drawn; `scale` is the result's
    /// pixels per point of what it shows.
    public func render(_ png: Data, request: ScreenRender) throws -> RenderedScreen {
        var image = try Self.decode(png)
        let captured = CGFloat(image.width) / max(request.screenSize.width, 1)
        var crop: Rect?
        if let frame = request.crop {
            let pixels = CGRect(x: frame.minX * captured, y: frame.minY * captured, width: frame.width * captured, height: frame.height * captured).integral
                .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            if !pixels.isNull, pixels.width > 0, pixels.height > 0, let cropped = image.cropping(to: pixels) {
                image = cropped
                crop = Rect(
                    x: pixels.minX / captured, y: pixels.minY / captured,
                    width: CGFloat(cropped.width) / captured, height: CGFloat(cropped.height) / captured
                )
            }
        }
        let longest = max(image.width, image.height)
        if request.maxSize > 0, longest > request.maxSize {
            image = ScreenshotService.resized(image, by: CGFloat(request.maxSize) / CGFloat(longest)) ?? image
        }
        let shownWidth = crop.map { CGFloat($0.width) } ?? request.screenSize.width
        let scale = shownWidth > 0 ? CGFloat(image.width) / shownWidth : captured
        let origin = crop.map { CGPoint(x: $0.x, y: $0.y) } ?? .zero
        if let spacing = request.grid {
            image = ScreenshotService.draw(grid: CGFloat(spacing), on: image, scale: scale, origin: origin)
        }
        if let labels = request.labels {
            image = ScreenshotService.draw(labels: labels, on: image, scale: scale, origin: origin)
        }
        return RenderedScreen(png: try ScreenshotService.png(image), width: image.width, height: image.height, scale: Double(scale), crop: crop)
    }

    public func findText(_ query: String?, exact: Bool, inPNG png: Data, size: CGSize) throws -> [TextMatch] {
        try OCRService.find(query, exact: exact, image: Self.decode(png), size: size)
    }

    static func decode(_ png: Data) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ScreenImagingError.unreadable
        }
        return image
    }
}
