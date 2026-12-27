import AppKit
import CoreText
import Foundation
import HarnessProtocol
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers
import HarnessCore

/// Captures exactly one window (never other apps' pixels), optionally cropped.
public enum ScreenshotService {
    public static func capture(_ params: ScreenshotMethod.Params) async throws -> ScreenshotMethod.Result {
        if params.target.androidDevice != nil { return try await AndroidService.screenshot(params) }
        if params.target.simulatorDevice == nil, !CGPreflightScreenCaptureAccess() {
            throw RPCError(code: RPCErrorCode.permissionMissing, message: "\(HarnessProduct.displayName) doesn't have Screen Recording permission. Ask the user to run `\(HarnessProduct.commandName) doctor` and grant what it says is missing.")
        }
        let (app, window) = try await TargetResolver.resolve(TargetResolver.target(params.target, holding: params.element))
        var notices = await Notices.collect(for: window.info)
        let space = window.space
        let longest = Int(bounded: max(space.size.width, space.size.height).rounded())
        var visible: Rect?
        if let ref = params.element {
            let element = try Snapshotter.element(for: ref, app: app)
            guard let global = ElementResolver.visibleFrame(element, frame: AX.frame(element), clip: space.frame) else {
                throw notVisible(ref)
            }
            visible = space.local(global)
        }
        let onePixelAPoint = params.points == true && longest > 0
        let size: Int
        if visible != nil {
            size = onePixelAPoint ? longest : 0
        } else {
            size = onePixelAPoint ? (params.maxSize > 0 ? min(params.maxSize, longest) : longest) : params.maxSize
        }
        var image = try await image(of: window, app: app, maxSize: size)
        if SettingsStore.shared.hidesPasswords, !window.isSimulator, let hidden = hidingPasswords(in: image, of: window, app: app) {
            image = hidden.image
            notices.append(hidden.notice)
        }
        var scale = CGFloat(image.width) / max(space.size.width, 1)

        if !window.isSimulator, window.info.minimized || !window.info.onScreen, isBlank(image) {
            notices.append(Notice(kind: "blank", message: "The image is blank: the window is minimized or on another Space."))
        }

        var crop: Rect? = nil
        if let ref = params.element, let visible {
            let pixels = CGRect(x: visible.x * scale, y: visible.y * scale, width: visible.width * scale, height: visible.height * scale).integral
                .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            guard !pixels.isNull, pixels.width > 0, pixels.height > 0, let cropped = image.cropping(to: pixels) else { throw notVisible(ref) }
            let cut = Rect(
                x: pixels.minX / scale, y: pixels.minY / scale,
                width: CGFloat(cropped.width) / scale, height: CGFloat(cropped.height) / scale
            )
            image = cropped
            let edge = max(image.width, image.height)
            if params.maxSize > 0, edge > params.maxSize, let smaller = resized(image, by: CGFloat(params.maxSize) / CGFloat(edge)) {
                image = smaller
            }
            scale = CGFloat(image.width) / CGFloat(cut.width)
            crop = cut
        }

        if params.points == true, abs(scale - 1) > 0.01 {
            let rounded = (Double(scale) * 1000).rounded() / 1000
            let message = crop.map { corner in
                "The element is larger than max_size, so the image has \(rounded) px per point, not 1: divide coordinates read off it by \(rounded) and add the crop's corner (\(Int(corner.x)),\(Int(corner.y))) to get window points for pointer."
            } ?? "The window is larger than max_size, so the image has \(rounded) px per point, not 1: pass scale \(rounded) to pointer with coordinates read off it, or divide them by \(rounded)."
            notices.append(Notice(kind: "scaled", message: message))
        }

        return ScreenshotMethod.Result(
            window: window.info, pngBase64: try png(image).base64EncodedString(), width: image.width,
            height: image.height, scale: (Double(scale) * 1000).rounded() / 1000, crop: crop, notices: notices
        )
    }

    /// The picture with its password fields blacked out, or all of it for an app that keeps
    /// passwords; nil when there is nothing to hide.
    static func hidingPasswords(in image: CGImage, of window: WindowService.Window, app: AppRef) -> (image: CGImage, notice: Notice)? {
        let size = CGSize(width: image.width, height: image.height)
        if Secrets.isKept(by: app.bundleIdentifier), let black = covering([CGRect(origin: .zero, size: size)], of: image) {
            return (black, Notice(kind: "hidden", message: "\(app.name) keeps passwords, so its picture is black. The user can turn that off in \(HarnessProduct.displayName)'s rules."))
        }
        let fields = Secrets.fields(in: ElementResolver.read(window))
        let areas = Secrets.areas(of: fields, in: window.space.frame, pixels: size)
        guard !areas.isEmpty, let covered = covering(areas, of: image) else { return nil }
        return (covered, Notice(kind: "hidden", message: areas.count == 1 ? "The password field is blacked out." : "\(areas.count) password fields are blacked out."))
    }

    /// `image` with `areas` of it, measured from its top left, painted black.
    static func covering(_ areas: [CGRect], of image: CGImage) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        for area in areas { context.fill(CGRect(x: area.minX, y: CGFloat(image.height) - area.maxY, width: area.width, height: area.height)) }
        return context.makeImage()
    }

    /// The refusal for an element with no part showing in the window.
    static func notVisible(_ ref: String) -> RPCError {
        RPCError(code: RPCErrorCode.failed, message: "\(ref) isn't visible in the window, so there's nothing to crop to.")
    }

    /// A window as ScreenCaptureKit lists it, with the displays listed alongside.
    struct Lookup {
        var window: SCWindow
        var displays: [SCDisplay]
    }

    /// The facts a lookup was made under: the window's frame, and where the window server drew it.
    struct LookupBasis: Equatable {
        var frame: CGRect
        var drawn: CGRect
    }

    /// Recent lookups by window, for a run of pictures of one window to list the system's windows once.
    static let lookups = KeptValues<CGWindowID, LookupBasis, Lookup>(capacity: 16, lifetime: .seconds(2))

    /// The window's pixels (and nothing else), at most `maxSize` pixels on the longest edge (0: native).
    /// With `reuse`, a lookup of the window from the last two seconds stands in for listing the
    /// system's windows again while the window keeps its frame and drawn place.
    static func image(of window: WindowService.Window, app: AppRef, maxSize: Int, reuse: Bool = false) async throws -> CGImage {
        if let device = window.info.simulator {
            return try await simulatorImage(device, maxSize: maxSize)
        }
        guard CGPreflightScreenCaptureAccess() else {
            throw RPCError(code: RPCErrorCode.permissionMissing, message: "\(HarnessProduct.displayName) doesn't have Screen Recording permission. Ask the user to run `\(HarnessProduct.commandName) doctor` and grant what it says is missing.")
        }
        if window.info.otherSpace == true {
            guard let image = SkyLight.captureWindow(window.info.id) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\(app.name)'s window \(window.info.id) is on another Space (desktop) that isn't showing, and the window server gave no picture of it.")
            }
            let longest = max(image.width, image.height)
            guard maxSize > 0, longest > maxSize else { return image }
            return resized(image, by: CGFloat(maxSize) / CGFloat(longest)) ?? image
        }
        let id = window.info.id
        let shown = window.info.onScreen && !window.info.minimized
        let drawn = shown || reuse ? WindowService.drawnFrame(of: id) : nil
        let basis = drawn.map { LookupBasis(frame: window.info.frame.cgRect, drawn: $0) }
        var lookup: Lookup
        let kept = reuse ? basis.flatMap { lookups.value(for: id, basis: $0) } : nil
        if let kept {
            lookup = kept
        } else {
            lookup = try await lookUp(window, app: app)
            if reuse, let basis { lookups.keep(lookup, for: id, basis: basis) }
        }
        if shown, let drawn, !WindowService.matches(drawn: drawn, frame: window.info.frame.cgRect) {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(app.name)'s window is drawn smaller than its frame, as in Stage Manager's strip, so a picture of it would be a thumbnail. Bring it forward first (window activate), or use look, which reads it in full."
            )
        }
        guard kept != nil else { return try await image(of: window, lookup: lookup, maxSize: maxSize) }
        do {
            return try await image(of: window, lookup: lookup, maxSize: maxSize)
        } catch {
            lookups.forget(id)
            lookup = try await lookUp(window, app: app)
            if let basis { lookups.keep(lookup, for: id, basis: basis) }
            return try await image(of: window, lookup: lookup, maxSize: maxSize)
        }
    }

    /// Lists the system's windows and finds this one.
    static func lookUp(_ window: WindowService.Window, app: AppRef) async throws -> Lookup {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let scWindow = content.windows.first(where: { $0.windowID == window.info.id }) else {
            throw RPCError(code: RPCErrorCode.failed, message: "Window \(window.info.id) of \(app.name) can't be captured right now (it may be closing).")
        }
        return Lookup(window: scWindow, displays: content.displays)
    }

    /// Captures a window found by `lookup`, which the window server draws at its own frame when it
    /// shows it, at most `maxSize` pixels on the longest edge (0: native).
    static func image(of window: WindowService.Window, lookup: Lookup, maxSize: Int) async throws -> CGImage {
        let frame = window.info.frame
        let configuration = SCStreamConfiguration()
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        let filter: SCContentFilter
        if window.info.onScreen, !window.info.minimized,
           let display = lookup.displays.first(where: { $0.frame.contains(frame.cgRect) }) {
            filter = SCContentFilter(display: display, including: [lookup.window])
            configuration.sourceRect = frame.cgRect.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        } else {
            filter = SCContentFilter(desktopIndependentWindow: lookup.window)
        }
        let nativeScale = CGFloat(filter.pointPixelScale)
        var scale = nativeScale
        let longest = max(frame.width, frame.height) * nativeScale
        if maxSize > 0, longest > CGFloat(maxSize) {
            scale = nativeScale * CGFloat(maxSize) / longest
        }
        configuration.width = max(1, Int(bounded: (frame.width * scale).rounded()))
        configuration.height = max(1, Int(bounded: (frame.height * scale).rounded()))
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    /// The simulator's screen in its own pixels, at most `maxSize` pixels on the longest edge.
    static func simulatorImage(_ device: SimulatorInfo, maxSize: Int) async throws -> CGImage {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(HarnessProduct.commandName)-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        try await Simctl.run(["io", device.udid, "screenshot", "--type=png", url.path], timeout: 30)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
            throw RPCError(code: RPCErrorCode.failed, message: "simctl wrote a picture of \(device.name) that couldn't be read.")
        }
        let longest = max(image.width, image.height)
        guard maxSize > 0, longest > maxSize else { return image }
        return resized(image, by: CGFloat(maxSize) / CGFloat(longest)) ?? image
    }

    static func resized(_ image: CGImage, by factor: CGFloat) -> CGImage? {
        let width = max(1, Int(bounded: (CGFloat(image.width) * factor).rounded()))
        let height = max(1, Int(bounded: (CGFloat(image.height) * factor).rounded()))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    static func png(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw RPCError(code: RPCErrorCode.internalError, message: "can't encode PNG")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw RPCError(code: RPCErrorCode.internalError, message: "can't encode PNG")
        }
        return data as Data
    }

    /// Whether the image is blank or one solid color.
    static func isBlank(_ image: CGImage) -> Bool {
        let side = 16
        var pixels = [UInt32](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn && Set(pixels).count <= 2
    }
}

