import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import HarnessProtocol
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers
import HarnessCore

/// Diagnostic experiments that run inside the helper with its permissions and report plain text.
public enum Spikes {
    static let catalog = """
        permissions                 S1: the helper's own grants and who macOS holds responsible for each process
        windows <app>               S2: windows ScreenCaptureKit reports for an app
        capture <app>               S2: capture every window of an app to PNG, check for blank images
        picture-timing <app> [runs] the parts of picturing an app's window and reading its text, each timed, with and without reuse
        axstats <app>               S3: size, depth, speed and labeling of an app's AX tree
        axtree <app> [lines]        S7: an app's raw AX tree of windows (of its other elements when it has none), one element per line
        axperform <app> <id> <act>  S7: perform an AX action on the first element with an identifier, description or title
        simfocus <app>              S7: what has keyboard focus in Device Hub, then focus the simulator's screen
        axattrs <app> <role>        S7: every attribute and value of the elements with a role
        axtable <app> [row…]        the tables and outlines in an app's windows: rows, visible rows, columns, headers, and how long each takes; the text of the rows asked for
        sharedread <app> [times] [title=<part>] [pause=<ms>]  each of an app's windows read as an action's "before" capture reads it, as its search reads it, and as a capture again; the search's read cut down to a capture's, compared with those reads (the same, frames only, or more), and how long each took
        appattrs <app>              the app element's attributes, and the children of its menu bars
        corners <app>               the measured corner radius of each of an app's windows on screen
        screen <x> <y> <w> <h> [n] [app…]  capture part of the screen to PNG, showing only the helper's windows and the named apps' windows
        hidkey <combo>              press a key combination as live input, for system shortcuts (Mission Control), leaving the front app alone
        extraclick <app> <extra>    click a menu bar extra with the real mouse and report the windows it opens and how accessibility reaches them
        movespace <window> <space>  S10: move another app's window to a Space through SkyLight, and say where it ended up
        offspace <app> [press=…] [field=…] [tries=n] [all]  S10: reach an app's windows on Spaces that aren't showing: AXWindows, a remote token, the tree, AXPress, a capture, background clicks and keys
        bgclick <app> <x> <y> [count] [left|right] [screen|window] [nofocus] [window=<id>] [scroll=<pixels>] [post=skylight|public|both]  S9: click or scroll a window point through SkyLight without raising the window
        """

    public static func run(_ name: String, arguments: [String], caller: CallerIdentity) async throws -> String {
        func argument(_ index: Int, _ usage: String) throws -> String {
            guard index < arguments.count else {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "usage: \(usage)")
            }
            return arguments[index]
        }
        switch name {
        case "list": return catalog
        case "permissions": return permissions(caller: caller)
        case "windows": return try await windows(try argument(0, "windows <app>"))
        case "capture": return try await capture(try argument(0, "capture <app>"))
        case "picture-timing":
            return try await pictureTiming(try argument(0, "picture-timing <app> [runs]"), runs: max(1, Int(arguments.dropFirst().first ?? "") ?? 10))
        case "axstats": return try await axStats(try argument(0, "axstats <app>"))
        case "axtree": return try await axTree(try argument(0, "axtree <app> [lines]"), maxLines: Int(arguments.dropFirst().first ?? "") ?? 800)
        case "axperform":
            return try await axPerform(
                try argument(0, "axperform <app> <id> <action>"), identifier: try argument(1, "axperform <app> <id> <action>"),
                action: try argument(2, "axperform <app> <id> <action>"))
        case "simfocus": return try await simFocus(try argument(0, "simfocus <app>"))
        case "axtable": return try await axTable(try argument(0, "axtable <app> [row…]"), rows: arguments.dropFirst().compactMap { Int($0) })
        case "appattrs": return try await appAttributes(try argument(0, "appattrs <app>"))
        case "axattrs": return try await axAttributes(try argument(0, "axattrs <app> <role>"), role: try argument(1, "axattrs <app> <role>"))
        case "idle-counters": return await idleCounters()
        case "corners": return try await corners(try argument(0, "corners <app>"))
        case "bgclick": return try await backgroundClick(arguments)
        case "sharedread": return try await sharedRead(arguments)
        case "hidkey": return try hidKey(try argument(0, "hidkey <combo>"))
        case "offspace": return try await offSpace(arguments)
        case "movespace": return try moveToSpace(arguments)
        case "extraclick": return try await extraClick(arguments)
        case "screen":
            let usage = "screen <x> <y> <w> <h> [name] [app…]"
            let numbers = try (0..<4).map { index -> CGFloat in
                guard let value = Double(try argument(index, usage)) else {
                    throw RPCError(code: RPCErrorCode.invalidParams, message: "usage: \(usage)")
                }
                return CGFloat(value)
            }
            return try await screen(
                CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]),
                name: arguments.count > 4 ? arguments[4] : "screen", apps: Array(arguments.dropFirst(5))
            )
        default:
            throw RPCError(code: RPCErrorCode.invalidParams, message: "unknown spike \(name); try `list`")
        }
    }

    /// Reports whether synthetic events reset the "seconds since last user input" counters.
    static func idleCounters() async -> String {
        func read() -> String {
            let kinds: [(String, CGEventType)] = [("mouseMoved", .mouseMoved), ("keyDown", .keyDown), ("leftMouseDown", .leftMouseDown)]
            return kinds.map { name, type in
                String(format: "%@ hid=%.2f combined=%.2f", name,
                       CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: type),
                       CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type))
            }.joined(separator: "; ")
        }
        var lines = ["before: " + read()]
        let location = CGEvent(source: nil)?.location ?? .zero
        for state in [CGEventSourceStateID.privateState, .hidSystemState] {
            let source = CGEventSource(stateID: state)
            CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: location, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(200))
            lines.append("after synthetic move (source \(state == .privateState ? "private" : "hid")): " + read())
        }
        return lines.joined(separator: "\n")
    }

    static func permissions(caller: CallerIdentity) -> String {
        var lines = [
            "helper pid \(getpid()), parent pid \(getppid())",
            "AXIsProcessTrusted: \(AXIsProcessTrusted())",
            "CGPreflightScreenCaptureAccess: \(CGPreflightScreenCaptureAccess())",
            "CGPreflightPostEventAccess: \(CGPreflightPostEventAccess())",
            "CGPreflightListenEventAccess: \(CGPreflightListenEventAccess())",
            "responsible for helper: \(ProcessInspector.responsiblePID(of: getpid()).map(String.init) ?? "unknown")",
            "caller chain (pid name → responsible pid):",
        ]
        for process in caller.chain {
            let responsible = ProcessInspector.responsiblePID(of: process.pid).map(String.init) ?? "?"
            lines.append("  \(process.pid) \(process.name) → \(responsible)")
        }
        return lines.joined(separator: "\n")
    }

    static func app(_ query: String) async throws -> (pid: pid_t, name: String) {
        guard let app = await RunningApps.find(query) else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(query) isn't running")
        }
        return app
    }

    static func shareableWindows(of pid: pid_t) async throws -> [SCWindow] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        return content.windows.filter {
            $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width > 50 && $0.frame.height > 50
        }
    }

    static func windows(_ query: String) async throws -> String {
        let target = try await app(query)
        let windows = try await shareableWindows(of: target.pid)
        var lines = ["\(target.name): \(windows.count) normal windows"]
        for window in windows {
            lines.append(
                "  id \(window.windowID) \"\(window.title ?? "")\" onScreen=\(window.isOnScreen) "
                    + "active=\(window.isActive) frame=\(describe(window.frame))"
            )
        }
        return lines.joined(separator: "\n")
    }

    static func capture(_ query: String) async throws -> String {
        let target = try await app(query)
        let windows = try await shareableWindows(of: target.pid)
        let directory = URL(fileURLWithPath: HarnessPaths.homeDirectory)
            .appendingPathComponent("Library/Application Support/\(HarnessProduct.folderName)/spikes", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var lines = ["\(target.name): capturing \(windows.count) windows"]
        for window in windows.prefix(6) {
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let configuration = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            configuration.width = Int(filter.contentRect.width * scale)
            configuration.height = Int(filter.contentRect.height * scale)
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            let started = Date()
            do {
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                let milliseconds = Int(Date().timeIntervalSince(started) * 1000)
                let url = directory.appendingPathComponent("\(target.name)-\(window.windowID).png")
                try writePNG(image, to: url)
                lines.append("  contentRect=\(describe(filter.contentRect)) scale=\(filter.pointPixelScale) windowFrame=\(describe(window.frame))")
                lines.append(
                    "  id \(window.windowID) \"\(window.title ?? "")\" onScreen=\(window.isOnScreen) "
                        + "→ \(image.width)x\(image.height) in \(milliseconds) ms, "
                        + "\(distinctColors(image)) distinct colors (≤2 means blank) → \(url.path)"
                )
            } catch {
                lines.append("  id \(window.windowID) \"\(window.title ?? "")\" failed: \(error)")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Times the parts of picturing the app's window and reading its text, `runs` times each
    /// (text recognition at most 5), with and without reusing the window's lookup and the reading.
    static func pictureTiming(_ query: String, runs: Int) async throws -> String {
        let (app, window) = try await TargetResolver.resolve(Target(app: query))
        let id = window.info.id
        var lines = [
            "\(app.name) window \(id) frame=\(describe(window.info.frame.cgRect)) onScreen=\(window.info.onScreen) minimized=\(window.info.minimized)",
            "milliseconds, median (min–max) of \(runs) runs:",
        ]
        func add(_ name: String, _ times: [Double]) {
            let sorted = times.sorted()
            guard let low = sorted.first, let high = sorted.last else { return }
            func format(_ value: Double) -> String { String(format: "%.1f", value) }
            lines.append("  \(name): \(format(sorted[sorted.count / 2])) (\(format(low))–\(format(high)))")
        }
        add("list the system's windows (SCShareableContent)", try await timings(runs) {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        })
        add("drawn frame (CGWindowListCopyWindowInfo)", await timings(runs) { _ = WindowService.drawnFrame(of: id) })
        let lookup = try await ScreenshotService.lookUp(window, app: app)
        add("content filter and its scale", await timings(runs) {
            let frame = window.info.frame.cgRect
            let filter = if window.info.onScreen, !window.info.minimized, let display = lookup.displays.first(where: { $0.frame.contains(frame) }) {
                SCContentFilter(display: display, including: [lookup.window])
            } else {
                SCContentFilter(desktopIndependentWindow: lookup.window)
            }
            _ = filter.pointPixelScale
        })
        add("capture at 480 px from a lookup", try await timings(runs) {
            _ = try await ScreenshotService.image(of: window, lookup: lookup, maxSize: 480)
        })
        add("look, listing the windows each time", try await timings(runs) {
            _ = try await ScreenshotService.image(of: window, app: app, maxSize: 480)
        })
        ScreenshotService.lookups.forget(id)
        _ = try await ScreenshotService.image(of: window, app: app, maxSize: 480, reuse: true)
        add("look, reusing the lookup", try await timings(runs) {
            _ = try await ScreenshotService.image(of: window, app: app, maxSize: 480, reuse: true)
        })
        var full: CGImage?
        add("capture at full size from a lookup", try await timings(runs) {
            full = try await ScreenshotService.image(of: window, lookup: lookup, maxSize: 0)
        })
        guard let full else { return lines.joined(separator: "\n") }
        lines.append("  (full size is \(full.width)x\(full.height) px)")
        add("picture key (copy the bytes, SHA-256)", await timings(runs) { _ = OCRService.pictureKey(of: full) })
        add("text recognition (accurate, full size)", try await timings(min(runs, 5)) { _ = try OCRService.recognizeNow(full) })
        _ = try OCRService.recognize(full)
        add("text recognition, reused", try await timings(runs) { _ = try OCRService.recognize(full) })
        add("one wait --ocr pass, both reused", try await timings(runs) {
            _ = try await OCRService.read("Never shown", exact: false, in: window, app: app)
        })
        return lines.joined(separator: "\n")
    }

    /// How long each of `runs` runs of `work` took, in milliseconds.
    static func timings(_ runs: Int, _ work: () async throws -> Void) async rethrows -> [Double] {
        var times: [Double] = []
        for _ in 0..<runs {
            let started = Date()
            try await work()
            times.append(Date().timeIntervalSince(started) * 1000)
        }
        return times
    }

    static func corners(_ query: String) async throws -> String {
        let target = try await app(query)
        let windows = try await shareableWindows(of: target.pid).filter(\.isOnScreen)
        var lines = ["\(target.name): \(windows.count) windows on screen"]
        for window in windows {
            let radius = await WindowCorners.measure(windowID: window.windowID)
            lines.append("  id \(window.windowID) \"\(window.title ?? "")\" \(describe(window.frame)) radius \(radius.map { String(format: "%.1f", $0) } ?? "unknown")")
        }
        return lines.joined(separator: "\n")
    }

    /// Captures part of the screen with only the helper's own windows and the named apps' windows
    /// in it, so nothing else the user has open ends up in the picture.
    static func screen(_ rect: CGRect, name: String, apps: [String]) async throws -> String {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.max(by: { $0.frame.intersection(rect).area < $1.frame.intersection(rect).area }),
              display.frame.intersects(rect) else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(describe(rect)) isn't on a display")
        }
        var pids: Set<pid_t> = [getpid()]
        for query in apps {
            pids.insert(try await app(query).pid)
        }
        let windows = content.windows.filter { $0.owningApplication.map { pids.contains($0.processID) } ?? false }
        guard windows.contains(where: { $0.frame.intersects(rect) }) else {
            throw RPCError(code: RPCErrorCode.failed, message: "No window of the helper\(apps.isEmpty ? "" : " or of \(apps.joined(separator: ", "))") is on screen in \(describe(rect)).")
        }
        let filter = SCContentFilter(display: display, including: windows)
        let scale = CGFloat(filter.pointPixelScale)
        let visible = rect.intersection(display.frame)
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = visible.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        configuration.width = Int(visible.width * scale)
        configuration.height = Int(visible.height * scale)
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        let directory = URL(fileURLWithPath: HarnessPaths.homeDirectory)
            .appendingPathComponent("Library/Application Support/\(HarnessProduct.folderName)/spikes", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(name).png")
        try writePNG(image, to: url)
        return "captured \(windows.count) windows in \(describe(visible)) at \(scale)x → \(url.path)"
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw RPCError(code: RPCErrorCode.failed, message: "can't write \(url.path)")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw RPCError(code: RPCErrorCode.failed, message: "can't write \(url.path)")
        }
    }

    /// The number of distinct colors in a 16×16 downsample of the image.
    static func distinctColors(_ image: CGImage) -> Int {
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
        return drawn ? Set(pixels).count : 0
    }

    struct TreeStats {
        var nodes = 0
        var maxDepth = 0
        var withIdentifier = 0
        var interactive = 0
        var unlabeledInteractive: [String] = []
        var roles: [String: Int] = [:]
    }

    static func walk(
        _ element: AXUIElement, depth: Int, maxDepth: Int, stats: inout TreeStats,
        lines: inout [String], maxLines: Int
    ) {
        stats.nodes += 1
        stats.maxDepth = max(stats.maxDepth, depth)
        let role = AX.role(element)
        stats.roles[role, default: 0] += 1
        let identifier = AX.string(element, "AXIdentifier")
        let label = AX.label(element)
        if identifier != nil { stats.withIdentifier += 1 }
        if TreeShaper.interactiveRoles.contains(role) {
            stats.interactive += 1
            if label == nil && identifier == nil && stats.unlabeledInteractive.count < 10 {
                stats.unlabeledInteractive.append("\(role) at \(AX.frame(element).map(describe) ?? "?")")
            }
        }
        if lines.count < maxLines {
            var line = String(repeating: "  ", count: depth) + role
            if let subrole = AX.string(element, "AXSubrole") { line += "/\(subrole)" }
            if let label { line += " \"\(label.prefix(60))\"" }
            if let value = AX.value(element) { line += " value=\"\(value.prefix(40))\"" }
            if let identifier { line += " id=\(identifier)" }
            if let frame = AX.frame(element) { line += " \(describe(frame))" }
            let actions = AX.actions(element).filter { $0 != "AXShowMenu" && $0 != "AXScrollToVisible" }
            if !actions.isEmpty { line += " [\(actions.joined(separator: ","))]" }
            lines.append(line)
        }
        guard depth < maxDepth else { return }
        for child in AX.children(element) {
            walk(child, depth: depth + 1, maxDepth: maxDepth, stats: &stats, lines: &lines, maxLines: maxLines)
        }
    }

    static func axStats(_ query: String) async throws -> String {
        let target = try await app(query)
        try requireAccessibility()
        let root = AX.application(target.pid)
        AX.setTimeout(root, seconds: 2)

        var report = ["\(target.name) (pid \(target.pid))"]
        for (label, roots) in [("windows", AX.elements(root, "AXWindows")), ("menu bar", AX.element(root, "AXMenuBar").map { [$0] } ?? [])] {
            var stats = TreeStats()
            var lines: [String] = []
            let started = Date()
            for element in roots {
                walk(element, depth: 0, maxDepth: 60, stats: &stats, lines: &lines, maxLines: 0)
            }
            let milliseconds = Int(Date().timeIntervalSince(started) * 1000)
            let topRoles = stats.roles.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key)×\($0.value)" }
            report.append(
                "  \(label): \(roots.count) roots, \(stats.nodes) nodes, depth \(stats.maxDepth), \(milliseconds) ms, "
                    + "\(stats.interactive) interactive (\(stats.unlabeledInteractive.count) unlabeled), "
                    + "\(stats.withIdentifier) with identifiers"
            )
            report.append("    roles: \(topRoles.joined(separator: ", "))")
            if !stats.unlabeledInteractive.isEmpty {
                report.append("    unlabeled: \(stats.unlabeledInteractive.joined(separator: "; "))")
            }
        }
        return report.joined(separator: "\n")
    }

    static func axTree(_ query: String, maxLines: Int) async throws -> String {
        let target = try await app(query)
        try requireAccessibility()
        let root = AX.application(target.pid)
        AX.setTimeout(root, seconds: 2)
        var stats = TreeStats()
        var lines = ["\(target.name) (pid \(target.pid))"]
        let windows = AX.elements(root, "AXWindows")
        for window in windows.isEmpty ? AX.children(root) : windows {
            walk(window, depth: 0, maxDepth: 60, stats: &stats, lines: &lines, maxLines: maxLines)
        }
        return lines.joined(separator: "\n")
    }

    /// Posts a key combination as live keyboard input, for system shortcuts such as Mission Control.
    static func hidKey(_ text: String) throws -> String {
        try requireAccessibility()
        let combo = try KeyCombo.parse(text)
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: down)
            event?.flags = combo.flags
            event?.post(tap: .cghidEventTap)
            usleep(20_000)
        }
        return "pressed \(text)"
    }

    static func axPerform(_ query: String, identifier: String, action: String) async throws -> String {
        let target = try await app(query)
        try requireAccessibility()
        func first(_ element: AXUIElement) -> AXUIElement? {
            if [AX.string(element, "AXIdentifier"), AX.string(element, "AXDescription"), AX.string(element, "AXTitle")].contains(identifier) {
                return element
            }
            for child in AX.children(element) {
                if let found = first(child) { return found }
            }
            return nil
        }
        let root = AX.application(target.pid)
        let windows = AX.elements(root, "AXWindows")
        guard let element = (windows.isEmpty ? AX.children(root) : windows).lazy.compactMap(first).first else {
            return "no element with id \(identifier)"
        }
        let started = Date()
        let result = AX.perform(element, action)
        return "\(action) on \(identifier): AXError \(result.rawValue) in \(Int(Date().timeIntervalSince(started) * 1000)) ms"
    }

    static func simFocus(_ query: String) async throws -> String {
        let target = try await app(query)
        try requireAccessibility()
        let root = AX.application(target.pid)
        func describeFocus() -> String {
            guard let focused = AX.element(root, "AXFocusedUIElement") else { return "nothing" }
            var chain: [String] = []
            var current: AXUIElement? = focused
            while let node = current, chain.count < 8 {
                chain.append("\(AX.role(node))\(AX.string(node, "AXSubrole").map { "/\($0)" } ?? "")")
                current = AX.element(node, "AXParent")
            }
            return chain.joined(separator: " < ")
        }
        var lines = ["before: \(describeFocus())"]
        for window in AX.elements(root, "AXWindows") {
            guard let group = SimulatorScreens.screenGroup(in: window) else { continue }
            var settable = DarwinBoolean(false)
            AXUIElementIsAttributeSettable(group, "AXFocused" as CFString, &settable)
            lines.append("window \(AX.string(window, "AXTitle") ?? "?"): group focus settable=\(settable.boolValue)")
            if let parent = AX.element(group, "AXParent") {
                var parentSettable = DarwinBoolean(false)
                AXUIElementIsAttributeSettable(parent, "AXFocused" as CFString, &parentSettable)
                lines.append("  parent \(AX.role(parent)) focus settable=\(parentSettable.boolValue)")
            }
            let result = AX.set(group, "AXFocused", kCFBooleanTrue)
            lines.append("  set group focused: \(result.rawValue)")
        }
        try await Task.sleep(for: .milliseconds(300))
        lines.append("after: \(describeFocus())")
        return lines.joined(separator: "\n")
    }

    static func axAttributes(_ query: String, role: String) async throws -> String {
        let target = try await app(query)
        try requireAccessibility()
        var lines: [String] = []
        func visit(_ element: AXUIElement, _ depth: Int) {
            if AX.role(element) == role, lines.count < 200 {
                var names: CFArray?
                AXUIElementCopyAttributeNames(element, &names)
                for name in (names as? [String]) ?? [] {
                    var settable = DarwinBoolean(false)
                    AXUIElementIsAttributeSettable(element, name as CFString, &settable)
                    let value = AX.attribute(element, name).map { String(describing: $0).prefix(80) } ?? "-"
                    lines.append("\(name)\(settable.boolValue ? " (settable)" : "") = \(value)")
                }
                lines.append("---")
            }
            guard depth < 30 else { return }
            AX.children(element).forEach { visit($0, depth + 1) }
        }
        AX.elements(AX.application(target.pid), "AXWindows").forEach { visit($0, 0) }
        return lines.joined(separator: "\n")
    }

    /// Reads each of an app's windows (those whose title holds `title=`, if given) `times` over,
    /// pausing `pause=` milliseconds (1000) between rounds: as an action's "before" capture reads
    /// it, twice in a row, then as its selector search reads it, then as a capture again. Says how
    /// the search's read, cut down to a capture's, compares with the capture reads before and after
    /// it, and how those compare with each other: the same, frames only, or more; and how long
    /// each read took. Text shows only as digests.
    static func sharedRead(_ arguments: [String]) async throws -> String {
        guard let query = arguments.first else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "usage: sharedread <app> [times] [title=<part>] [pause=<ms>]")
        }
        let options = Array(arguments.dropFirst())
        let times = max(1, options.compactMap { Int($0) }.first ?? 5)
        let title = options.first { $0.hasPrefix("title=") }.map { String($0.dropFirst(6)).lowercased() }
        let pause = options.first { $0.hasPrefix("pause=") }.flatMap { Int($0.dropFirst(6)) } ?? 1000
        let target = try await app(query)
        try requireAccessibility()
        let root = AX.application(target.pid)
        AX.setTimeout(root, seconds: 2)
        func milliseconds(since start: Date) -> Double { Date().timeIntervalSince(start) * 1000 }
        func summary(_ values: [Double]) -> String {
            let sorted = values.sorted()
            return String(format: "median %.1f (%.1f–%.1f)", sorted[sorted.count / 2], sorted.first ?? 0, sorted.last ?? 0)
        }
        var report = ["\(target.name) (pid \(target.pid))"]
        for (index, window) in AX.elements(root, "AXWindows").enumerated() {
            let name = AX.string(window, "AXTitle") ?? ""
            if let title, !name.lowercased().contains(title) { continue }
            func capture() -> RawNode { AXReader(Settle.Capture.limits, rowsOutOfView: .skip).read(window) }
            var captures: [Double] = [], searches: [Double] = [], cuttings: [Double] = []
            var comparisons = [
                ReadComparison(name: "two capture reads in a row"),
                ReadComparison(name: "cut against the capture read just before the search"),
                ReadComparison(name: "cut against the capture read just after the search"),
                ReadComparison(name: "capture read before the search against the one after"),
            ]
            var sizes = ""
            for round in 0..<times {
                if round > 0 { try? await Task.sleep(for: .milliseconds(pause)) }
                let first = capture()
                var started = Date()
                let before = capture()
                captures.append(milliseconds(since: started))
                started = Date()
                let wide = AXReader(ElementResolver.searchLimits).read(window)
                searches.append(milliseconds(since: started))
                let after = capture()
                started = Date()
                let cut = wide.narrowed(to: Settle.Capture.limits)
                cuttings.append(milliseconds(since: started))
                comparisons[0].add(first, before)
                comparisons[1].add(cut, before)
                comparisons[2].add(cut, after)
                comparisons[3].add(before, after)
                let complete = Settle.contents(of: before) == nil ? " (cut short)" : ""
                sizes = "capture read \(before.count) elements\(complete), search read \(wide.count), cut \(cut.count)"
            }
            report.append("  window \(index + 1)\(title == nil ? "" : " “\(name)”"): \(sizes)")
            report.append(
                "    capture read \(summary(captures)) ms, search read \(summary(searches)) ms, cutting \(summary(cuttings)) ms"
            )
            report += comparisons.flatMap(\.lines)
        }
        return report.joined(separator: "\n")
    }

    /// How two reads of a window compared, round by round.
    struct ReadComparison {
        var name: String
        var rounds = ""
        var first: String?

        /// Compares `one` with `other`, element for element: the same, frames only, or more.
        mutating func add(_ one: RawNode, _ other: RawNode) {
            let left = Spikes.outline(one, frames: true)
            let right = Spikes.outline(other, frames: true)
            guard left != right else {
                rounds += "="
                return
            }
            let framesOnly = Spikes.outline(one, frames: false) == Spikes.outline(other, frames: false)
            rounds += framesOnly ? "f" : "x"
            guard first == nil else { return }
            let shorter = min(left.count, right.count)
            let differing = (0..<shorter).filter { left[$0] != right[$0] }.count + abs(left.count - right.count)
            let at = (0..<shorter).first { left[$0] != right[$0] } ?? shorter
            let leftLine = at < left.count ? left[at] : "nothing"
            let rightLine = at < right.count ? right[at] : "nothing"
            first = "round \(rounds.count): \(differing) elements differ; the first, element \(at + 1): \(leftLine); against \(rightLine)"
        }

        /// The tally and the first difference, for the report.
        var lines: [String] {
            ["    \(name): \(rounds) (= the same, f frames only, x more)"] + (first.map { ["      \($0)"] } ?? [])
        }
    }

    /// One line per element in reading order: depth, role, a digest of its text, its state, its
    /// frame when asked, how many children were read and whether any went unread.
    static func outline(_ raw: RawNode, frames: Bool) -> [String] {
        var lines: [String] = []
        func visit(_ node: RawNode, depth: Int) {
            let text = [node.title, node.details, node.placeholder, node.value, node.identifier, node.url].map { $0 ?? "" }
            let frame = frames ? (node.frame.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? "-") : ""
            lines.append(
                "depth \(depth) \(node.role)\(node.subrole.map { "/\($0)" } ?? "") text #\(String(text.joined(separator: "\u{1F}").hashValue, radix: 36)) "
                    + "\(node.enabled ?? true) \(node.focused ?? false) \(node.selected ?? false) \(frame) "
                    + "\(node.children.count) children\(node.unread > 0 ? " and more unread" : "")"
            )
            node.children.forEach { visit($0, depth: depth + 1) }
        }
        visit(raw, depth: 0)
        return lines
    }

    static func axTable(_ query: String, rows wanted: [Int]) async throws -> String {
        let target = try await app(query)
        try requireAccessibility()
        var lines: [String] = []
        func timed<T>(_ label: String, _ work: () -> T) -> T {
            let start = Date()
            let result = work()
            lines.append("  \(label): \(Int(Date().timeIntervalSince(start) * 1000)) ms")
            return result
        }
        func text(_ element: AXUIElement) -> String {
            let node = AXReader(maxNodes: 200, maxDepth: 8, timeBudget: 2).read(element)
            return ReadText.text(of: node).replacingOccurrences(of: "\n", with: " | ")
        }
        func visit(_ element: AXUIElement, _ depth: Int) {
            let role = AX.role(element)
            if role == "AXTable" || role == "AXOutline" {
                lines.append("\(role) id=\(AX.string(element, "AXIdentifier") ?? "-")")
                let rows = timed("AXRows") { AX.elements(element, "AXRows") }
                let visible = timed("AXVisibleRows") { AX.elements(element, "AXVisibleRows") }
                let children = timed("AXChildren") { AX.children(element) }
                let indexes = visible.compactMap { AX.attribute($0, "AXIndex") as? Int }
                lines.append("  rows \(rows.count), visible \(visible.count) (indexes \(indexes.first ?? -1)…\(indexes.last ?? -1)), children \(children.count)")
                let columns = AX.elements(element, "AXColumns")
                lines.append("  columns: " + columns.map { column in
                    let header = AX.attribute(column, "AXHeader").map { $0 as! AXUIElement }
                    return "title=\(AX.string(column, "AXTitle") ?? "-") desc=\(AX.string(column, "AXDescription") ?? "-") header=\(header.map { "\(AX.role($0)) \(AX.string($0, "AXTitle") ?? AX.string($0, "AXDescription") ?? AX.value($0) ?? "-")" } ?? "-")"
                }.joined(separator: "; "))
                if let header = AX.attribute(element, "AXHeader").map({ $0 as! AXUIElement }) {
                    lines.append("  header: \(AX.role(header)) children: " + AX.children(header).map { "\(AX.role($0)) \(AX.string($0, "AXTitle") ?? AX.string($0, "AXDescription") ?? AX.value($0) ?? "-")" }.joined(separator: ", "))
                }
                if let first = visible.first { lines.append("  first visible: \(timed("read first visible") { text(first) })") }
                for index in wanted where rows.indices.contains(index) {
                    let row = rows[index]
                    lines.append("  row \(index) (AXIndex \(AX.attribute(row, "AXIndex") as? Int ?? -1), frame \(AX.frame(row).map { "\(Int($0.minY))" } ?? "-")): \(timed("read row \(index)") { text(row) })")
                }
                return
            }
            guard depth < 30 else { return }
            AX.children(element).forEach { visit($0, depth + 1) }
        }
        AX.elements(AX.application(target.pid), "AXWindows").forEach { visit($0, 0) }
        return lines.joined(separator: "\n")
    }

    static func appAttributes(_ query: String) async throws -> String {
        let target = try await app(query)
        try requireAccessibility()
        let root = AX.application(target.pid)
        var names: CFArray?
        AXUIElementCopyAttributeNames(root, &names)
        var lines = ["\(target.name) (pid \(target.pid)): \(((names as? [String]) ?? []).joined(separator: ", "))"]
        for bar in ["AXMenuBar", "AXExtrasMenuBar"] {
            guard let element = AX.element(root, bar) else {
                lines.append("\(bar): none")
                continue
            }
            func describe(_ child: AXUIElement, _ depth: Int) {
                let actions = AX.actions(child).filter { !$0.contains("Name:") }.joined(separator: ",")
                lines.append("\(bar): \(String(repeating: "  ", count: depth))\(AX.role(child))/\(AX.string(child, "AXSubrole") ?? "-") title=\(AX.string(child, "AXTitle") ?? "-") desc=\(AX.string(child, "AXDescription") ?? "-") id=\(AX.string(child, "AXIdentifier") ?? "-") [\(actions)]")
                guard depth < 3 else { return }
                AX.children(child).prefix(10).forEach { describe($0, depth + 1) }
            }
            AX.children(element).prefix(30).forEach { describe($0, 0) }
        }
        return lines.joined(separator: "\n")
    }

    static func normalize(_ text: String?) -> String {
        (text ?? "").replacingOccurrences(of: "…", with: "...").trimmingCharacters(in: .whitespaces).lowercased()
    }

    static func requireAccessibility() throws {
        guard AXIsProcessTrusted() else {
            throw RPCError(code: RPCErrorCode.permissionMissing, message: "the helper doesn't have Accessibility permission")
        }
    }

    static func describe(_ rect: CGRect) -> String {
        "(\(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height)))"
    }

    static func describe(_ point: CGPoint) -> String {
        "(\(Int(point.x)),\(Int(point.y)))"
    }
}
