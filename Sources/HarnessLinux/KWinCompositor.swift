#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessDBus
import HarnessImaging
import HarnessProtocol
import Synchronization

/// KDE: windows from KWin scripts, which report back over D-Bus; the screen from the Screenshot
/// portal and real input through the RemoteDesktop portal, as on GNOME.
struct KWinCompositor: Compositor {
    var name: String { "KDE" }

    /// Whether KWin is running on the session bus.
    static func available(on connection: DBusConnection) async -> Bool {
        let owner = try? await connection.call(
            "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner", [.string("org.kde.KWin")]
        ).first?.bool
        return owner == true
    }

    /// The script that lists windows and the screen's size.
    static let listing = """
        const shown = workspace.windowList().filter(w => w.normalWindow || w.dialog || w.utility);
        const screen = workspace.virtualScreenGeometry;
        const order = workspace.stackingOrder;
        const showing = workspace.currentDesktop;
        reply({
            width: screen.width, height: screen.height,
            screens: workspace.screens.map(s => [s.geometry.x, s.geometry.y, s.geometry.width, s.geometry.height]),
            windows: shown.map(w => ({
                id: w.internalId.toString(), pid: w.pid, title: w.caption, appId: w.desktopFileName || w.resourceClass,
                x: w.clientGeometry.x, y: w.clientGeometry.y, width: w.clientGeometry.width, height: w.clientGeometry.height,
                frame: [w.frameGeometry.x, w.frameGeometry.y, w.frameGeometry.width, w.frameGeometry.height],
                surface: w.bufferGeometry ? [w.bufferGeometry.x, w.bufferGeometry.y, w.bufferGeometry.width, w.bufferGeometry.height] : null,
                focused: w.active, minimized: w.minimized, fullscreen: w.fullScreen, output: w.output ? w.output.name : null,
                stack: order ? order.indexOf(w) : -1,
                elsewhere: Boolean(showing && w.desktops && !w.onAllDesktops && w.desktops.length && !w.desktops.some(d => d.id === showing.id)),
            })),
        });
        """

    func layout() async throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(try await KWinScripts.shared.run(Self.listing).utf8)) as? [String: Any] ?? [:]
    }

    func windows() async throws -> [CompositorWindow] {
        Self.windows(from: try await layout())
    }

    func scene() async throws -> Scene {
        let layout = try await layout()
        return Scene(windows: Self.windows(from: layout), screens: (layout["screens"] as? [Any] ?? []).compactMap(CompositorWindow.rect))
    }

    static func windows(from layout: [String: Any]) -> [CompositorWindow] {
        (layout["windows"] as? [[String: Any]] ?? []).map { window in
            func number(_ key: String) -> Double { (window[key] as? NSNumber)?.doubleValue ?? 0 }
            let key = window["id"] as? String ?? ""
            let client = CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
            let outer = CompositorWindow.rect(window["frame"]).flatMap { $0 == client ? nil : $0 }
            return CompositorWindow(
                id: id(for: key), pid: (window["pid"] as? NSNumber).map { Int32(truncating: $0) }, title: window["title"] as? String ?? "",
                appID: window["appId"] as? String,
                frame: client,
                focused: window["focused"] as? Bool ?? false, visible: !(window["minimized"] as? Bool ?? false),
                output: window["output"] as? String, key: key, outer: outer, surface: CompositorWindow.rect(window["surface"]),
                minimized: window["minimized"] as? Bool ?? false,
                fullscreen: window["fullscreen"] as? Bool, stack: (window["stack"] as? NSNumber).map(\.intValue).flatMap { $0 < 0 ? nil : $0 },
                isElsewhere: window["elsewhere"] as? Bool ?? false
            )
        }
    }

    /// A number for KWin's window UUID that stays the same while the window lives.
    static func id(for key: String) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in key.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return Int(hash & 0x7FFF_FFFF)
    }

    func activate(_ window: CompositorWindow) async throws {
        try await raise(window)
        try await Task.sleep(for: .milliseconds(120))
    }

    func raise(_ window: CompositorWindow) async throws {
        let key = (window.key ?? "").replacingOccurrences(of: "\"", with: "")
        let source = """
            const window = workspace.windowList().find(w => w.internalId.toString() === "\(key)");
            if (window) { workspace.activeWindow = window; }
            reply(Boolean(window));
            """
        guard try await KWinScripts.shared.run(source) == "true" else {
            throw RPCError(code: RPCErrorCode.failed, message: "KWin didn't bring the window to the front.")
        }
    }

    func placeBar(_ window: CompositorWindow, over front: CompositorWindow?) async throws {
        try await putBar(window, over: front, isAside: false)
    }

    func placeBarAside(_ window: CompositorWindow, over front: CompositorWindow?) async throws {
        try await putBar(window, over: front, isAside: true)
    }

    /// Puts the bar in place, with the focus, or beside the window the user is in. It is in the window switcher
    /// then, for users who go to it with the keyboard.
    private func putBar(_ window: CompositorWindow, over front: CompositorWindow?, isAside: Bool) async throws {
        func key(_ window: CompositorWindow?) -> String { (window?.key ?? "").replacingOccurrences(of: "\"", with: "") }
        let source = """
            const find = key => workspace.windowList().find(w => w.internalId.toString() === key);
            const bar = find("\(key(window))"), front = find("\(key(front))");
            if (bar) {
                bar.skipTaskbar = true;
                bar.skipSwitcher = \(!isAside);
                bar.skipPager = true;
                bar.onAllDesktops = true;
                bar.keepAbove = true;
                const area = workspace.clientArea(KWin.PlacementArea, front || bar);
                const frame = bar.frameGeometry;
                bar.frameGeometry = {x: Math.round(area.x + (area.width - frame.width) / 2), y: area.y + \(Int(BarWindow.gap)), width: frame.width, height: frame.height};
                if (\(!isAside)) {
                    workspace.activeWindow = bar;
                } else if (front && !front.minimized && workspace.activeWindow === bar) {
                    workspace.activeWindow = front;
                }
            }
            reply(Boolean(bar));
            """
        guard try await KWinScripts.shared.run(source) == "true" else {
            throw RPCError(code: RPCErrorCode.failed, message: "KWin didn't put the bar in place.")
        }
    }

    func arrange(_ window: CompositorWindow, _ change: WindowChange) async throws {
        let key = (window.key ?? "").replacingOccurrences(of: "\"", with: "")
        let body: String
        switch change {
        case .move(let point):
            body = """
                const frame = window.frameGeometry, client = window.clientGeometry;
                window.frameGeometry = {x: \(point.x) - (client.x - frame.x), y: \(point.y) - (client.y - frame.y), width: frame.width, height: frame.height};
                """
        case .resize(let size):
            body = """
                const frame = window.frameGeometry, client = window.clientGeometry;
                window.frameGeometry = {x: frame.x, y: frame.y, width: \(size.width) + frame.width - client.width, height: \(size.height) + frame.height - client.height};
                """
        case .minimize: body = "window.minimized = true;"
        case .restore: body = "window.minimized = false; workspace.activeWindow = window;"
        case .fullscreen(let on): body = "window.fullScreen = \(on);"
        case .close: body = "window.closeWindow();"
        }
        let source = """
            const window = workspace.windowList().find(w => w.internalId.toString() === "\(key)");
            if (window) {
                \(body)
            }
            reply(Boolean(window));
            """
        guard try await KWinScripts.shared.run(source) == "true" else {
            throw RPCError(code: RPCErrorCode.failed, message: "KWin no longer has that window.")
        }
    }

    func place(_ window: CompositorWindow, near point: CGPoint) async throws {
        let key = (window.key ?? "").replacingOccurrences(of: "\"", with: "")
        let source = """
            const window = workspace.windowList().find(w => w.internalId.toString() === "\(key)");
            if (window) {
                const area = workspace.clientArea(KWin.PlacementArea, window);
                const frame = window.frameGeometry;
                const anchorX = \(Int(bounded: point.x)) > 0 ? \(Int(bounded: point.x)) : area.x + area.width;
                const anchorY = \(Int(bounded: point.y));
                const x = Math.min(Math.max(anchorX - frame.width / 2, area.x + 8), area.x + area.width - frame.width - 8);
                const y = anchorY > area.y + area.height / 2 ? area.y + area.height - frame.height - 6 : area.y + 6;
                window.frameGeometry = {x: x, y: y, width: frame.width, height: frame.height};
            }
            reply(Boolean(window));
            """
        _ = try await KWinScripts.shared.run(source)
    }

    /// The script that keeps focus off the marker app's windows: loaded once, it stays in KWin
    /// and whenever one of them takes it gives focus straight back to the window that had it, or, when
    /// that is gone or minimized, to the one that had it before.
    static func focusGuard(appID: String) -> String {
        let quoted = appID.replacingOccurrences(of: "\"", with: "")
        return """
            const isMarker = w => w && (w.desktopFileName === "\(quoted)" || w.resourceClass === "\(quoted)");
            const isThere = w => !w.minimized && workspace.windowList().includes(w) && (w.onAllDesktops || w.desktops.includes(workspace.currentDesktop));
            let used = workspace.stackingOrder.filter(w => w.normalWindow && !isMarker(w));
            const giveBack = () => {
                const last = used.filter(isThere).pop();
                if (last && isMarker(workspace.activeWindow)) { workspace.activeWindow = last; }
            };
            const later = new QTimer();
            later.singleShot = true;
            later.interval = 0;
            later.timeout.connect(giveBack);
            const look = w => {
                if (!w) { return; }
                if (isMarker(w)) {
                    giveBack();
                    later.start();
                } else {
                    used = used.filter(other => other !== w).concat([w]);
                }
            };
            look(workspace.activeWindow);
            workspace.windowActivated.connect(look);
            workspace.windowRemoved.connect(w => { used = used.filter(other => other !== w); });
            workspace.windowAdded.connect(w => {
                if (isMarker(w)) { w.skipTaskbar = true; w.skipSwitcher = true; w.skipPager = true; }
            });
            """
    }

    func prepareMarker(appID: String) async throws {
        try await KWinScripts.shared.keep(Self.focusGuard(appID: appID), name: "\(HarnessProduct.linuxNameStem)-focus-guard-\(KWinCompositor.id(for: appID))")
    }

    /// Puts the marker round the target and directly above it in the stacking order: raised to
    /// the top, then every window that was above the target raised again in turn. The window
    /// that had focus gets it back, in case the marker took it when it appeared.
    func cover(_ target: CompositorWindow, with marker: CompositorWindow, frame: CGRect, focused: CompositorWindow?) async throws {
        func key(_ window: CompositorWindow?) -> String { (window?.key ?? "").replacingOccurrences(of: "\"", with: "") }
        let source = """
            const find = key => workspace.windowList().find(w => w.internalId.toString() === key);
            const marker = find("\(key(marker))"), target = find("\(key(target))"), focused = find("\(key(focused))");
            if (marker && target) {
                marker.skipTaskbar = true;
                marker.skipSwitcher = true;
                marker.skipPager = true;
                marker.desktops = target.desktops;
                marker.frameGeometry = {x: \(Int(bounded: frame.minX.rounded())), y: \(Int(bounded: frame.minY.rounded())), width: \(Int(bounded: frame.width.rounded())), height: \(Int(bounded: frame.height.rounded()))};
                const order = workspace.stackingOrder;
                const above = order.slice(order.indexOf(target) + 1).filter(w => w !== marker);
                workspace.raiseWindow(marker);
                for (const window of above) { workspace.raiseWindow(window); }
                if (focused && !focused.minimized && workspace.activeWindow === marker) { workspace.activeWindow = focused; }
            }
            reply(Boolean(marker && target));
            """
        guard try await KWinScripts.shared.run(source) == "true" else {
            throw RPCError(code: RPCErrorCode.failed, message: "KWin didn't put the marker in place.")
        }
    }

    func placeInCorner(_ window: CompositorWindow, focused: CompositorWindow?) async throws {
        func key(_ window: CompositorWindow?) -> String { (window?.key ?? "").replacingOccurrences(of: "\"", with: "") }
        let source = """
            const find = key => workspace.windowList().find(w => w.internalId.toString() === key);
            const panel = find("\(key(window))"), focused = find("\(key(focused))");
            if (panel) {
                const area = workspace.clientArea(KWin.PlacementArea, focused || panel);
                const frame = panel.frameGeometry;
                panel.skipTaskbar = true;
                panel.skipSwitcher = true;
                panel.skipPager = true;
                panel.onAllDesktops = true;
                panel.keepAbove = true;
                panel.frameGeometry = {x: area.x + area.width - frame.width - 24, y: area.y + area.height - frame.height - 24, width: frame.width, height: frame.height};
                if (focused && !focused.minimized && workspace.activeWindow === panel) { workspace.activeWindow = focused; }
            }
            reply(Boolean(panel));
            """
        _ = try await KWinScripts.shared.run(source)
    }

    /// The window's own pixels through KWin's `ScreenShot2`, so nothing in front of it shows, once
    /// the user has allowed screenshots through the portal; before that, or where KWin won't hand
    /// them to the helper, the part of a whole-screen shot from the portal it covers.
    func capture(_ window: CompositorWindow) async throws -> WindowPicture {
        if let own = await captureWindow(window) { return own }
        let stageWidth = (try await layout()["width"] as? NSNumber)?.doubleValue ?? 0
        let connection = try await SessionBus.shared.connection()
        let data: Data
        do {
            data = try await PointingWindow.shared.cleared(in: window.frame) { try await GnomeCompositor.screenshot(on: connection) }
        } catch let error as RPCError where error.code == RPCErrorCode.permissionMissing {
            throw await LinuxPermissions.missing(
                "screenshots", "KDE didn't allow the picture. Run `\(HarnessProduct.commandName) permissions grant screenshots` and allow it."
            )
        } catch let error as RPCError where error.code == RPCErrorCode.failed {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "KDE couldn't take the picture (\(error.message)). KWin takes pictures only while it composites with OpenGL, so in a session it paints in software, such as a virtual machine without 3D acceleration, it can't."
            )
        }
        return try GnomeCompositor.crop(data, to: window, stageWidth: stageWidth)
    }

    /// The window's client area, without KWin's title bar, from `ScreenShot2.CaptureWindow`, which
    /// writes the raw pixels into a pipe; nil when KWin refuses, as it does for a client it doesn't
    /// trust.
    func captureWindow(_ window: CompositorWindow) async -> WindowPicture? {
        guard let key = window.key, let connection = try? await SessionBus.shared.connection(),
              await LinuxPermissions.screenshotsAllowed(connection), let (readEnd, writeEnd) = try? UnixPipe.make() else { return nil }
        let reading = Task { try await UnixPipe.readAll(readEnd, timeout: .seconds(10)) }
        let options = DBusValue.properties(["include-decoration": .boolean(false), "include-shadow": .boolean(false), "native-resolution": .boolean(true)])
        let reply = try? await connection.callForReply(
            "org.kde.KWin", "/org/kde/KWin/ScreenShot2", "org.kde.KWin.ScreenShot2", "CaptureWindow",
            [.string(key), options, .unixFD(0)], fds: [writeEnd], timeout: .seconds(10)
        )
        UnixPipe.close(writeEnd)
        guard let reply, let results = reply.body.first?.dictionary, let raw = try? await reading.value else {
            reading.cancel()
            return nil
        }
        guard let width = results["width"]?.int, let height = results["height"]?.int, width > 0, height > 0,
              let bitmap = Self.bitmap(raw, width: width, height: height, stride: results["stride"]?.int ?? width * 4, format: results["format"]?.int ?? 6)
        else { return nil }
        return WindowPicture(png: PNG.encode(bitmap), scale: window.frame.width > 0 ? Double(width) / window.frame.width : 1, isAlone: true)
    }

    /// Raw pixels in one of the QImage formats KWin writes as red, green, blue and alpha: 4 to 6
    /// are blue, green, red, alpha in memory; 16 to 18 are already red, green, blue, alpha.
    static func bitmap(_ raw: Data, width: Int, height: Int, stride: Int, format: Int) -> Bitmap? {
        guard stride >= width * 4, raw.count >= stride * (height - 1) + width * 4 else { return nil }
        let swapped: Bool
        switch format {
        case 4, 5, 6: swapped = true
        case 16, 17, 18: swapped = false
        default: return nil
        }
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let bytes = [UInt8](raw)
        for row in 0..<height {
            for column in 0..<width {
                let from = row * stride + column * 4, to = (row * width + column) * 4
                pixels[to] = bytes[from + (swapped ? 2 : 0)]
                pixels[to + 1] = bytes[from + 1]
                pixels[to + 2] = bytes[from + (swapped ? 0 : 2)]
                pixels[to + 3] = format == 4 || format == 16 ? 255 : bytes[from + 3]
            }
        }
        return Bitmap(width: width, height: height, pixels: pixels)
    }

    /// What KWin says, which it does to an installed Otto; otherwise only Otto's own shortcuts are known.
    func holdsModifiers() async -> Bool {
        if let isHeld = await HeldKeys.shared.kwinHolds() { return isHeld }
        return await LinuxShortcuts.shared.isHeld()
    }

    func devices() async throws -> any RealInput {
        do {
            return try await PortalInputSessions.shared.input()
        } catch let error as RPCError where error.code == RPCErrorCode.permissionMissing {
            throw await LinuxPermissions.missing(
                "input", "KDE didn't allow remote control. Run `\(HarnessProduct.commandName) permissions grant input` and allow it."
            )
        } catch DBusError.timedOut {
            throw await LinuxPermissions.missing("input", LinuxPermissions.unanswered(by: "KDE"))
        }
    }
}

/// Runs short scripts in KWin. A script can't return a value, so each one calls back into the
/// helper over D-Bus with `reply(value)`, which arrives as JSON.
actor KWinScripts {
    static let shared = KWinScripts()
    static let path = "\(HarnessProduct.linuxObjectPath)/KWin"
    static let interface = "\(HarnessProduct.linuxAppID).KWin"

    /// Scripts waiting for their reply, by token.
    final class Waiting: Sendable {
        let byToken = Mutex<[String: CheckedContinuation<String, any Error>]>([:])

        func take(_ token: String) -> CheckedContinuation<String, any Error>? {
            byToken.withLock { $0.removeValue(forKey: token) }
        }

        func isWaiting(for token: String) -> Bool { byToken.withLock { $0[token] != nil } }
    }

    private let waiting = Waiting()
    private var exported: DBusConnection?
    /// The scripts being loaded, by name.
    private var loading: [String: Task<Void, any Error>] = [:]

    /// Loads a script that stays in KWin, unless one of that name is already loaded; two calls at once load
    /// it once.
    func keep(_ source: String, name: String) async throws {
        if let loading = loading[name] { return try await loading.value }
        let mine = Task { try await load(source, name: name) }
        loading[name] = mine
        defer { loading[name] = nil }
        try await mine.value
    }

    /// Loads a script that stays in KWin until `unload`, in place of one of that name.
    func replace(_ source: String, name: String) async throws {
        await unload(name)
        try await load(source, name: name)
    }

    /// Takes a script that stays in KWin out of it.
    func unload(_ name: String) async {
        guard let connection = try? await SessionBus.shared.connection() else { return }
        _ = try? await connection.call("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "unloadScript", [.string(name)])
    }

    private func load(_ source: String, name: String) async throws {
        let connection = try await SessionBus.shared.connection()
        let kwin = (name: "org.kde.KWin", scripting: "org.kde.kwin.Scripting")
        if try await connection.call(kwin.name, "/Scripting", kwin.scripting, "isScriptLoaded", [.string(name)]).first?.bool == true { return }
        let file = try write(source, named: name)
        defer { try? FileManager.default.removeItem(atPath: file) }
        guard let id = try await connection.call(kwin.name, "/Scripting", kwin.scripting, "loadScript", [.string(file), .string(name)]).first?.int,
              id >= 0 else {
            throw RPCError(code: RPCErrorCode.failed, message: "KWin didn't load the harness's script.")
        }
        _ = try await connection.call(kwin.name, "/Scripting/Script\(id)", "org.kde.kwin.Script", "run")
    }

    /// Writes a script where KWin can read it, in the harness's own runtime folder.
    private func write(_ source: String, named name: String) throws -> String {
        let runtime = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"].flatMap { $0.isEmpty ? nil : $0 } ?? NSTemporaryDirectory()
        let folder = "\(runtime)/\(HarnessProduct.folderName)/kwin-scripts"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = "\(folder)/\(name).js"
        try Data(source.utf8).write(to: URL(fileURLWithPath: file))
        return file
    }

    /// Runs a script and returns what it replied. Once in a while KWin's reply never comes, so a
    /// script that doesn't answer in half the time runs once more; every script the helper runs
    /// can safely run twice.
    func run(_ body: String, timeout: Duration = .seconds(5)) async throws -> String {
        do {
            return try await attempt(body, timeout: timeout / 2)
        } catch let error as RPCError where error.message == Self.silent {
            return try await attempt(body, timeout: timeout)
        }
    }

    static let silent = "KWin's script didn't answer."
    /// How long a script gets to answer before KWin is asked to run all it has loaded.
    static let patience = Duration.milliseconds(100)

    private func attempt(_ body: String, timeout: Duration) async throws -> String {
        let connection = try await SessionBus.shared.connection()
        if exported !== connection {
            let waiting = waiting
            connection.export(Self.path) { message in
                guard message.member == "Reply", message.body.count == 2, let token = message.body[0].string, let value = message.body[1].string else {
                    return nil
                }
                waiting.take(token)?.resume(returning: value)
                return []
            }
            exported = connection
        }
        guard let unique = connection.uniqueName else { throw DBusError.closed }
        let token = "harness\(UInt32.random(in: 0...UInt32.max))"
        let source = """
            function reply(value) {
                callDBus("\(unique)", "\(Self.path)", "\(Self.interface)", "Reply", "\(token)", JSON.stringify(value));
            }
            \(body)
            """
        let file = try write(source, named: token)
        defer { try? FileManager.default.removeItem(atPath: file) }
        let kwin = (name: "org.kde.KWin", scripting: "org.kde.kwin.Scripting")
        guard let id = try await connection.call(kwin.name, "/Scripting", kwin.scripting, "loadScript", [.string(file), .string(token)]).first?.int,
              id >= 0 else {
            throw RPCError(code: RPCErrorCode.failed, message: "KWin didn't load the harness's script.")
        }
        defer { Task { _ = try? await connection.call(kwin.name, "/Scripting", kwin.scripting, "unloadScript", [.string(token)]) } }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, any Error>) in
            waiting.byToken.withLock { $0[token] = continuation }
            let waiting = waiting
            Task {
                do {
                    _ = try await connection.call(kwin.name, "/Scripting/Script\(id)", "org.kde.kwin.Script", "run")
                } catch {
                    do {
                        _ = try await connection.call(kwin.name, "/Scripting", kwin.scripting, "start")
                    } catch {
                        waiting.take(token)?.resume(throwing: error)
                        return
                    }
                }
                try? await Task.sleep(for: Self.patience)
                if waiting.isWaiting(for: token) { _ = try? await connection.call(kwin.name, "/Scripting", kwin.scripting, "start") }
                try? await Task.sleep(for: timeout - Self.patience)
                waiting.take(token)?.resume(throwing: RPCError(code: RPCErrorCode.failed, message: Self.silent))
            }
        }
    }
}
