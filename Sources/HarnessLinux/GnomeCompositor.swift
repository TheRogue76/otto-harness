#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessDBus
import HarnessImaging
import HarnessProtocol
import Synchronization

/// Calls to xdg-desktop-portal, whose methods answer later through a `Response` signal on a
/// request object.
enum Portal {
    static let destination = "org.freedesktop.portal.Desktop"
    static let path = "/org/freedesktop/portal/desktop"

    /// Calls a portal method whose last argument is an options dictionary, adding a request
    /// token, and returns the results of its response; throws when the user cancels, or the
    /// portal fails or goes away. Some portals reply to the call itself only once the user has answered, so
    /// the call gets the whole timeout too.
    static func request(
        _ interface: String, _ method: String, _ arguments: [DBusValue], options: [String: DBusValue],
        on connection: DBusConnection, timeout: Duration = .seconds(60)
    ) async throws -> [String: DBusValue] {
        let isAllowed = interface == "org.freedesktop.portal.Screenshot" ? await LinuxPermissions.screenshotsAllowed(connection) : false
        if !isAllowed { try LinuxDryRun.check() }
        let token = "harness\(UInt32.random(in: 0...UInt32.max))"
        let sender = (connection.uniqueName ?? "").dropFirst().replacingOccurrences(of: ".", with: "_")
        let handle = "/org/freedesktop/portal/desktop/request/\(sender)/\(token)"
        let rule = "type='signal',interface='org.freedesktop.portal.Request',member='Response',path='\(handle)'"
        let departure = BusNameWatch.rule(for: destination)
        try await connection.addMatch(rule)
        try await connection.addMatch(departure)
        let answer = Mutex<CheckedContinuation<[DBusValue], any Error>?>(nil)
        let handler = connection.onSignal { message in
            if BusNameWatch.change(in: message) == .init(name: destination, isOwned: false) {
                answer.withLock { $0.take() }?.resume(throwing: DBusError.closed)
            }
            guard message.path == handle, message.member == "Response" else { return }
            answer.withLock { $0.take() }?.resume(returning: message.body)
        }
        var all = options
        all["handle_token"] = .string(token)
        let request = arguments + [.properties(all)]
        let reply = await Result { try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[DBusValue], any Error>) in
            answer.withLock { $0 = continuation }
            Task {
                do {
                    _ = try await connection.call(destination, path, interface, method, request, timeout: timeout)
                } catch {
                    answer.withLock { $0.take() }?.resume(throwing: error)
                    return
                }
                try? await Task.sleep(for: timeout)
                answer.withLock { $0.take() }?.resume(throwing: DBusError.timedOut)
            }
        } }
        connection.removeSignalHandler(handler)
        try? await connection.removeMatch(rule)
        try? await connection.removeMatch(departure)
        let body = try reply.get()
        guard body.count == 2, let code = body[0].int else {
            throw RPCError(code: RPCErrorCode.failed, message: "The \(method) portal answered in a way the harness can't read.")
        }
        switch code {
        case 0: return body[1].dictionary ?? [:]
        case 1: throw RPCError(code: RPCErrorCode.permissionMissing, message: "The \(method) request was cancelled; allow it when the desktop asks.")
        default: throw RPCError(code: RPCErrorCode.failed, message: "The \(method) portal failed.")
        }
    }
}

/// GNOME: windows from the harness's Shell extension, the screen from the Screenshot portal, and
/// real input through the RemoteDesktop portal (`PortalInput`).
struct GnomeCompositor: Compositor {
    static let busName = HarnessProduct.gnomeExtensionBusName
    static let objectPath = HarnessProduct.gnomeExtensionObjectPath
    static let interface = HarnessProduct.gnomeExtensionBusName

    var name: String { "GNOME" }

    /// Whether the extension is running on the session bus.
    static func available(on connection: DBusConnection) async -> Bool {
        let owner = try? await connection.call(
            "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner", [.string(busName)]
        ).first?.bool
        return owner == true
    }

    /// The version of the extension that comes with this helper.
    static let newestExtension = 10

    /// Whether GNOME runs an extension from before the one that comes with this helper, as it does after an
    /// update until the next login.
    static func isOutdated(_ version: Int?) -> Bool { version.map { $0 < newestExtension } ?? false }

    /// The version of the extension that runs; nil where none does.
    static func runningVersion() async -> Int? {
        guard let connection = try? await SessionBus.shared.connection() else { return nil }
        return try? await connection.property(busName, objectPath, interface, "Version").int
    }

    func call(_ method: String, _ arguments: [DBusValue] = []) async throws -> [DBusValue] {
        let connection = try await SessionBus.shared.connection()
        return try await connection.call(Self.busName, Self.objectPath, Self.interface, method, arguments)
    }

    func json(_ method: String) async throws -> Any {
        guard let text = try await call(method).first?.string else {
            throw RPCError(code: RPCErrorCode.failed, message: "The \(HarnessProduct.displayName) Shell extension sent nothing for \(method).")
        }
        return try JSONSerialization.jsonObject(with: Data(text.utf8))
    }

    func windows() async throws -> [CompositorWindow] {
        Self.windows(from: try await json("List"))
    }

    func scene() async throws -> Scene {
        async let layout = json("Layout") as? [String: Any]
        let windows = try await windows()
        return Scene(windows: windows, screens: Self.screens(from: try await layout ?? [:]))
    }

    /// The monitors in the extension's reply to `Layout`.
    static func screens(from layout: [String: Any]) -> [CGRect] {
        (layout["monitors"] as? [[String: Any]] ?? []).map { monitor in
            func number(_ key: String) -> Double { (monitor[key] as? NSNumber)?.doubleValue ?? 0 }
            return CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
        }
    }

    static func windows(from list: Any) -> [CompositorWindow] {
        (list as? [[String: Any]] ?? []).enumerated().map { position, window in
            func number(_ key: String) -> Double { (window[key] as? NSNumber)?.doubleValue ?? 0 }
            return CompositorWindow(
                id: (window["id"] as? NSNumber)?.intValue ?? 0, pid: (window["pid"] as? NSNumber).map { Int32(truncating: $0) },
                title: window["title"] as? String ?? "", appID: window["appId"] as? String,
                frame: CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height")),
                focused: window["focused"] as? Bool ?? false, visible: !(window["minimized"] as? Bool ?? false),
                output: (window["monitor"] as? NSNumber).map { "\($0.intValue)" }, surface: CompositorWindow.rect(window["surface"]),
                minimized: window["minimized"] as? Bool ?? false, stack: position
            )
        }
    }

    func activate(_ window: CompositorWindow) async throws {
        try await raise(window)
        try await Task.sleep(for: .milliseconds(120))
    }

    func raise(_ window: CompositorWindow) async throws {
        guard try await call("Activate", [.uint64(UInt64(clamping: window.id))]).first?.bool == true else {
            throw RPCError(code: RPCErrorCode.failed, message: "GNOME didn't bring the window to the front.")
        }
    }

    func placeBar(_ window: CompositorWindow, over front: CompositorWindow?) async throws {
        try await putBar(window, over: front)
        try await raise(window)
    }

    func placeBarAside(_ window: CompositorWindow, over front: CompositorWindow?) async throws {
        try await putBar(window, over: front)
        try await refocus(front, from: window)
    }

    private func putBar(_ window: CompositorWindow, over front: CompositorWindow?) async throws {
        let top = Self.topCentre(ofMonitor: (front ?? window).output, in: try await json("Layout") as? [String: Any] ?? [:])
        _ = try await call("PlaceNear", [.uint64(UInt64(clamping: window.id)), .int32(Int32(bounded: top.x)), .int32(Int32(bounded: top.y))])
        _ = try await call("KeepAbove", [.uint64(UInt64(clamping: window.id))])
    }

    /// The middle of the top edge of the monitor numbered `index`, or of the first one.
    static func topCentre(ofMonitor index: String?, in layout: [String: Any]) -> CGPoint {
        let monitors = layout["monitors"] as? [[String: Any]] ?? []
        let number = index.flatMap(Int.init) ?? 0
        guard let monitor = monitors.indices.contains(number) ? monitors[number] : monitors.first else { return .zero }
        func value(_ key: String) -> Double { (monitor[key] as? NSNumber)?.doubleValue ?? 0 }
        return CGPoint(x: value("x") + (value("width") / 2).rounded(), y: value("y") + 1)
    }

    /// Through the Shell extension's `Arrange`, which version 6 added.
    func arrange(_ window: CompositorWindow, _ change: WindowChange) async throws {
        let connection = try await SessionBus.shared.connection()
        let version = try? await connection.property(Self.busName, Self.objectPath, Self.interface, "Version").int
        guard (version ?? 0) >= 6 else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "Moving, resizing, minimizing, full-screening and closing windows on GNOME need version 6 of the \(HarnessProduct.displayName) extension, and this one is version \(version ?? 0). Update it in GNOME's Extensions app (or run scripts/install-gnome-extension.sh from a checkout), then log out and back in."
            )
        }
        let (action, x, y, width, height): (String, Double, Double, Double, Double)
        switch change {
        case .move(let point): (action, x, y, width, height) = ("move", point.x, point.y, 0, 0)
        case .resize(let size): (action, x, y, width, height) = ("resize", 0, 0, size.width, size.height)
        case .minimize: (action, x, y, width, height) = ("minimize", 0, 0, 0, 0)
        case .restore: (action, x, y, width, height) = ("restore", 0, 0, 0, 0)
        case .fullscreen(let on): (action, x, y, width, height) = (on ? "fullscreen" : "exit-fullscreen", 0, 0, 0, 0)
        case .close: (action, x, y, width, height) = ("close", 0, 0, 0, 0)
        }
        let done = try await call("Arrange", [
            .uint64(UInt64(clamping: window.id)), .string(action),
            .int32(Int32(bounded: x.rounded())), .int32(Int32(bounded: y.rounded())), .int32(Int32(bounded: width.rounded())), .int32(Int32(bounded: height.rounded())),
        ]).first?.bool
        guard done == true else { throw RPCError(code: RPCErrorCode.failed, message: "GNOME no longer has that window.") }
    }

    /// The window's own pixels from the Shell extension (version 7), so nothing in front of it
    /// shows, once the user has allowed screenshots through the portal; before that, or with an
    /// older extension, the part of a whole-screen shot from the portal it covers.
    func capture(_ window: CompositorWindow) async throws -> WindowPicture {
        let session = try await SessionBus.shared.connection()
        if let version = try? await session.property(Self.busName, Self.objectPath, Self.interface, "Version").int, version >= 7,
           await LinuxPermissions.screenshotsAllowed(session) {
            guard let path = try await call("CaptureWindow", [.uint64(UInt64(clamping: window.id))]).first?.string, !path.isEmpty else {
                throw RPCError(code: RPCErrorCode.failed, message: "GNOME has nothing to show of that window; it may be minimized.")
            }
            defer { try? FileManager.default.removeItem(atPath: path) }
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            let size = try PNG.size(of: data)
            return WindowPicture(png: data, scale: window.frame.width > 0 ? Double(size.width) / window.frame.width : 1, isAlone: true)
        }
        let layout = try await json("Layout") as? [String: Any] ?? [:]
        let stageWidth = (layout["width"] as? NSNumber)?.doubleValue ?? 0
        let connection = try await SessionBus.shared.connection()
        let data: Data
        do {
            data = try await PointingWindow.shared.cleared(in: window.frame) { try await Self.screenshot(on: connection) }
        } catch let error as RPCError where error.code == RPCErrorCode.permissionMissing {
            throw await LinuxPermissions.missing(
                "screenshots", "GNOME didn't allow the picture. Run `\(HarnessProduct.commandName) permissions grant screenshots` and choose Allow."
            )
        }
        return try Self.crop(data, to: window, stageWidth: stageWidth)
    }

    /// The part of a whole-screen PNG a window covers, given the screen's width in points.
    static func crop(_ data: Data, to window: CompositorWindow, stageWidth: Double) throws -> WindowPicture {
        let image = try PNG.decode(data)
        let scale = stageWidth > 0 ? Double(image.width) / stageWidth : 1
        guard let cropped = image.cropped(
            x: Int(bounded: (window.frame.minX * scale).rounded()), y: Int(bounded: (window.frame.minY * scale).rounded()),
            width: Int(bounded: (window.frame.width * scale).rounded()), height: Int(bounded: (window.frame.height * scale).rounded())
        ) else {
            throw RPCError(code: RPCErrorCode.failed, message: "The window is off the screen, so there's nothing to capture.")
        }
        return WindowPicture(png: PNG.encode(cropped), scale: scale, cut: CGPoint(x: max(0, -window.frame.minX), y: max(0, -window.frame.minY)))
    }

    func place(_ window: CompositorWindow, near point: CGPoint) async throws {
        var anchor = point
        if anchor == .zero, let layout = try? await json("Layout") as? [String: Any] {
            anchor = CGPoint(x: (layout["width"] as? NSNumber)?.doubleValue ?? 0, y: 0)
        }
        _ = try await call("PlaceNear", [.uint64(UInt64(clamping: window.id)), .int32(Int32(bounded: anchor.x)), .int32(Int32(bounded: anchor.y))])
    }

    var drawsMarkers: Bool { true }

    func outline(_ window: CompositorWindow, caption: String) async throws {
        _ = try await call("Outline", [.uint64(UInt64(clamping: window.id)), .string(caption)])
    }

    func placeInCorner(_ window: CompositorWindow, focused: CompositorWindow?) async throws {
        let layout = try await json("Layout") as? [String: Any] ?? [:]
        func edge(_ key: String) -> Int32 { Int32(bounded: ((layout[key] as? NSNumber)?.doubleValue ?? 0) - 1) }
        _ = try await call("PlaceNear", [.uint64(UInt64(clamping: window.id)), .int32(edge("width")), .int32(edge("height"))])
        _ = try? await call("KeepAbove", [.uint64(UInt64(clamping: window.id))])
        try await refocus(focused, from: window)
    }

    func ripple(_ window: CompositorWindow, at point: CGPoint) async throws {
        _ = try await call("Ripple", [.uint64(UInt64(clamping: window.id)), .int32(Int32(bounded: point.x.rounded())), .int32(Int32(bounded: point.y.rounded()))])
    }

    func devices() async throws -> any RealInput {
        do {
            return try await PortalInputSessions.shared.input()
        } catch let error as RPCError where error.code == RPCErrorCode.permissionMissing {
            throw await LinuxPermissions.missing(
                "input",
                "GNOME didn't allow the mouse and keyboard. Run `\(HarnessProduct.commandName) permissions grant input`, turn on Allow Remote Interaction and choose Share."
            )
        } catch DBusError.timedOut {
            throw await LinuxPermissions.missing("input", LinuxPermissions.unanswered(by: "GNOME"))
        }
    }

    /// Through the Shell extension's `Modifiers`, which version 10 added; before that only Otto's own shortcuts are known.
    func holdsModifiers() async -> Bool {
        if let held = await tellsModifiers() { held } else { await LinuxShortcuts.shared.isHeld() }
    }

    /// Whether a modifier is down; nil where the extension doesn't say.
    func tellsModifiers() async -> Bool? { try? await call("Modifiers").first?.int.map { $0 & Self.modifiers != 0 } }

    /// The Shell's bits for Shift, Control, Alt, Super and AltGr.
    static let modifiers = 1 | 1 << 2 | 1 << 3 | 1 << 6 | 1 << 7

    /// The whole screen as a PNG, from the Screenshot portal, which asks the user the first time.
    static func screenshot(on connection: DBusConnection, timeout: Duration = .seconds(60)) async throws -> Data {
        let results = try await Portal.request(
            "org.freedesktop.portal.Screenshot", "Screenshot", [.string("")], options: ["interactive": .boolean(false)], on: connection,
            timeout: timeout
        )
        guard let uri = results["uri"]?.string, let url = URL(string: uri), url.isFileURL else {
            throw RPCError(code: RPCErrorCode.failed, message: "The Screenshot portal gave no picture.")
        }
        let data = try Data(contentsOf: url)
        try? FileManager.default.removeItem(at: url)
        return data
    }
}
