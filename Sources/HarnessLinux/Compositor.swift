#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Synchronization
import HarnessCore
import HarnessImaging
import HarnessProtocol
import HarnessWayland

/// A window as the compositor places it, in layout points.
struct CompositorWindow: Sendable, Equatable {
    /// The compositor's own ID for the window.
    var id: Int = 0
    var pid: Int32?
    var title: String
    var appID: String?
    var frame: CGRect
    var focused: Bool
    var visible: Bool
    var output: String?
    /// The compositor's own name for the window, when it isn't a number (KWin's UUIDs).
    var key: String?
    /// The window with the title bar and borders the compositor draws round it, when it draws
    /// them; markers go round this.
    var outer: CGRect?
    /// All the app draws of the window, with the shadow and the invisible border it may have round
    /// `frame`, when the compositor says.
    var surface: CGRect?
    var minimized = false
    var floating = false
    /// Whether it's full screen, when the compositor says.
    var fullscreen: Bool?
    /// Where the window is among those above and below it, higher nearer the top; nil when the
    /// compositor doesn't say.
    var stack: Int?
    /// Whether it's on a desktop that isn't showing, where the compositor lists those as visible.
    var isElsewhere = false

    /// Whether the window is on the screen, if perhaps behind others.
    var isShown: Bool { visible && !minimized && !isElsewhere }

    /// The rectangle a compositor wrote as `[x, y, width, height]`; nil for anything else.
    static func rect(_ value: Any?) -> CGRect? {
        guard let values = value as? [NSNumber], values.count == 4 else { return nil }
        return CGRect(x: values[0].doubleValue, y: values[1].doubleValue, width: values[2].doubleValue, height: values[3].doubleValue)
    }
}

/// A change to a window that only the compositor can make.
enum WindowChange: Equatable {
    /// Puts the window's top-left corner (the frame the harness reports) at a point.
    case move(CGPoint)
    /// Gives the window's frame a size.
    case resize(CGSize)
    case minimize, restore
    case fullscreen(Bool)
    /// Asks the window to close, as its close button does; it may ask to save first.
    case close
}

/// The windows of the desktop and the screens they are on, in layout points.
struct Scene: Sendable, Equatable {
    var windows: [CompositorWindow]
    var screens: [CGRect]

    /// Where the pointer ends up when it's sent to `point`: there, or at the nearest edge when that
    /// is on no screen.
    func landing(of point: CGPoint) -> CGPoint {
        let edges = screens.map { screen in
            CGPoint(x: min(max(point.x, screen.minX), screen.maxX - 1), y: min(max(point.y, screen.minY), screen.maxY - 1))
        }
        let distance = { (edge: CGPoint) in hypot(edge.x - point.x, edge.y - point.y) }
        let isOnScreen = screens.contains { $0.contains(point) }
        return isOnScreen ? point : edges.min { distance($0) < distance($1) } ?? point
    }
}

/// What a Wayland compositor tells the harness that apps can't: where windows are, and their
/// pixels. One implementation per compositor family.
protocol Compositor: Sendable {
    var name: String { get }
    func windows() async throws -> [CompositorWindow]
    /// The windows with the screens they are on.
    func scene() async throws -> Scene
    /// The window's pixels.
    func capture(_ window: CompositorWindow) async throws -> WindowPicture
    /// Brings the window to the front and gives it focus, which it has once the call returns.
    func activate(_ window: CompositorWindow) async throws
    /// Asks for the window to come to the front with the focus, without waiting until it has.
    func raise(_ window: CompositorWindow) async throws
    /// Moves, resizes, minimizes, restores, full-screens or closes a window.
    func arrange(_ window: CompositorWindow, _ change: WindowChange) async throws
    /// Real input devices, until they're closed; an agent's steps use them through `input`.
    func devices() async throws -> any RealInput
    /// Whether the user holds a modifier that would get into what those devices send, as far as can be told.
    func holdsModifiers() async -> Bool
    /// Puts one of the harness's own windows just below (or above) a point, such as where its
    /// tray icon was clicked, inside the work area; a point at the origin means the top right.
    func place(_ window: CompositorWindow, near point: CGPoint) async throws
    /// Whether the compositor draws window markers itself (`outline`); elsewhere the harness's
    /// marker app draws them in a window of its own, which `cover` puts in place.
    var drawsMarkers: Bool { get }
    /// Outlines a window an agent worked in for a moment, with a caption.
    func outline(_ window: CompositorWindow, caption: String) async throws
    /// Shows a ripple where an agent clicked or pressed in a window, just above that window.
    func ripple(_ window: CompositorWindow, at point: CGPoint) async throws
    /// Readies the compositor for the marker app's window, before it first shows.
    func prepareMarker(appID: String) async throws
    /// Puts the marker app's window round `target`, directly above it, without taking focus
    /// from `focused`.
    func cover(_ target: CompositorWindow, with marker: CompositorWindow, frame: CGRect, focused: CompositorWindow?) async throws
    /// Other apps' windows in front of `window` that a capture of it shows, where the compositor
    /// can't capture a window alone.
    func covering(_ window: CompositorWindow) async -> [CompositorWindow]
    /// Puts one of the harness's own windows (the driving panel) in the bottom right corner of
    /// the work area, above other windows where the compositor allows, giving focus back to
    /// `focused` if it took it.
    func placeInCorner(_ window: CompositorWindow, focused: CompositorWindow?) async throws
    /// Readies the compositor for the talk bar's window, before it first shows.
    func prepareBar(appID: String) async throws
    /// Puts the talk bar at the top of the screen `front` is on, in the middle of the work area, above
    /// other windows, and gives it the focus.
    func placeBar(_ window: CompositorWindow, over front: CompositorWindow?) async throws
    /// Puts the talk bar where `placeBar` does, and leaves the focus with `front`, or gives it back.
    func placeBarAside(_ window: CompositorWindow, over front: CompositorWindow?) async throws
    /// Has Escape, pressed without other keys, tell Otto and nobody else until it is let go of; nil where the
    /// compositor can't.
    func catchEscape(_ pressed: @escaping @Sendable () -> Void) async throws -> (any EscapeHold)?
    /// Puts the card with a question at the top of the screen `front` is on, clear of `bar`, above other
    /// windows and without the focus, unless it is there already. The card has `space` above it in its
    /// window; returns the room it is to have.
    func placeCard(_ window: CompositorWindow, space: Double, over front: CompositorWindow?, clearOf bar: CGRect?) async throws -> Double
    /// Whether the compositor shows no window above `window`, as some do while it is full screen.
    func hidesPointing(over window: CompositorWindow) -> Bool
    /// Whether menus and popovers of apps lie above the ring's window.
    var showsPopUpsAbovePointing: Bool { get }
    /// The part of `screen`, which `window` is on, that windows go in; `own` is the ring's window, which
    /// isn't seen yet.
    func pointingArea(on window: CompositorWindow, screen: CGRect, with own: CompositorWindow) async throws -> CGRect
    /// Puts the ring's window at `frame`, above other windows and on every workspace. `resize` gives it a
    /// size and returns it once the compositor has it so.
    func putPointing(at frame: CGRect, in area: CGRect, resize: @Sendable (CGSize) async throws -> CompositorWindow) async throws
}

extension Compositor {
    var drawsMarkers: Bool { false }
    func holdsModifiers() async -> Bool { await LinuxShortcuts.shared.isHeld() }
    func outline(_ window: CompositorWindow, caption: String) async throws {}
    func ripple(_ window: CompositorWindow, at point: CGPoint) async throws {}
    func prepareMarker(appID: String) async throws {}
    func cover(_ target: CompositorWindow, with marker: CompositorWindow, frame: CGRect, focused: CompositorWindow?) async throws {}
    func placeInCorner(_ window: CompositorWindow, focused: CompositorWindow?) async throws {}
    func covering(_ window: CompositorWindow) async -> [CompositorWindow] { [] }
    func prepareBar(appID: String) async throws {}
    func catchEscape(_ pressed: @escaping @Sendable () -> Void) async throws -> (any EscapeHold)? { nil }
    func placeBarAside(_ window: CompositorWindow, over front: CompositorWindow?) async throws { try await refocus(front, from: window) }
    func placeCard(_ window: CompositorWindow, space: Double, over front: CompositorWindow?, clearOf bar: CGRect?) async throws -> Double { 0 }

    /// Gives focus back to `focused` when the harness's `window` took it on appearing, unless
    /// `focused` was closed or minimized since, which focusing it would undo.
    func refocus(_ focused: CompositorWindow?, from window: CompositorWindow) async throws {
        guard let focused else { return }
        let listed = try await windows()
        guard listed.contains(where: { $0.id == window.id && $0.focused }),
              listed.contains(where: { $0.id == focused.id && $0.key == focused.key && !$0.minimized }) else { return }
        try await activate(focused)
    }
}

/// The compositor windows behind the windows agents work in, so their markers can be drawn
/// when the activity they're for is recorded.
public enum WindowMarks {
    private static let windows = Mutex<[UInt32: CompositorWindow]>([:])

    static func remember(_ id: UInt32, as window: CompositorWindow) {
        windows.withLock { known in
            if known.count > 200 { known.removeAll() }
            known[id] = window
        }
    }

    /// The harness's marker app, which draws markers where the compositor can't: its app ID,
    /// and how to hand it a marker.
    public struct Overlay: Sendable {
        public let appID: String
        public let send: @Sendable (TowerMarkMethod.Mark) async -> Void
        public let drive: @Sendable (TowerMarkMethod.Driving) async -> Void

        public init(
            appID: String, send: @escaping @Sendable (TowerMarkMethod.Mark) async -> Void,
            drive: @escaping @Sendable (TowerMarkMethod.Driving) async -> Void
        ) {
            self.appID = appID
            self.send = send
            self.drive = drive
        }
    }

    /// Shows the "is driving" panel through `overlay`, bottom right, on any compositor the
    /// harness can ask.
    public static func drive(_ driving: TowerMarkMethod.Driving, overlay: Overlay?) async {
        guard let overlay, let compositor = await Compositors.current() else { return }
        await MarkerWindow.shared.drive(driving, on: compositor, overlay: overlay)
    }

    /// Outlines the window with the harness's `id` for it when there's a caption, and shows a
    /// ripple at `ripple` (a point on screen) when there's one: drawn by the compositor where it
    /// can, by `overlay` elsewhere.
    public static func show(_ id: UInt32, caption: String?, ripple: Point?, overlay: Overlay?) async {
        guard caption != nil || ripple != nil, let window = windows.withLock({ $0[id] }),
              let compositor = await Compositors.current() else { return }
        let point = ripple.map { CGPoint(x: $0.x, y: $0.y) }
        if compositor.drawsMarkers {
            if let caption { try? await compositor.outline(window, caption: caption) }
            if let point { try? await compositor.ripple(window, at: point) }
        } else if let overlay {
            await MarkerWindow.shared.mark(window, caption: caption, ripple: point, on: compositor, overlay: overlay)
        }
    }

    /// The marker window's frame round a window's: the glow all round, and room for the tab
    /// above unless it goes inside.
    static func markerFrame(around frame: CGRect, tabInside: Bool) -> CGRect {
        let glow = TowerMarkMethod.glow, tab = tabInside ? 0 : TowerMarkMethod.tabHeight
        return CGRect(x: frame.minX - glow, y: frame.minY - glow - tab, width: frame.width + 2 * glow, height: frame.height + 2 * glow + tab)
    }

    /// Whether the tab must go inside the window, with no room above it on screen.
    static func tabInside(_ frame: CGRect, screenTop: Double = 0) -> Bool {
        frame.minY - TowerMarkMethod.glow - TowerMarkMethod.tabHeight < screenTop
    }
}

/// Puts the marker app's window round the windows agents act in, one marker at a time; a newer
/// marker takes over from one still being placed.
actor MarkerWindow {
    static let shared = MarkerWindow()

    private var generation = 0
    private var drivings = 0
    private var prepared: String?
    /// The marker being put in place, until it shows.
    private var placing: Int?

    /// Waits, up to `timeout`, for a marker being put in place to show, so a capture that hides
    /// the harness's windows finds it.
    func settled(timeout: Duration = .milliseconds(800)) async {
        let deadline = ContinuousClock.now + timeout
        while placing != nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    func mark(_ window: CompositorWindow, caption: String?, ripple: CGPoint?, on compositor: any Compositor, overlay: WindowMarks.Overlay) async {
        generation += 1
        let id = generation
        placing = id
        defer { if placing == id { placing = nil } }
        if prepared != overlay.appID {
            try? await compositor.prepareMarker(appID: overlay.appID)
            prepared = overlay.appID
        }
        let listed = (try? await compositor.windows()) ?? []
        guard let target = listed.first(where: { $0.id == window.id }) ?? listed.first(where: { $0.pid == window.pid && $0.title == window.title }),
              target.visible else { return }
        let focused = listed.first { $0.focused && $0.appID != overlay.appID }
        let around = target.outer ?? target.frame
        let tabInside = WindowMarks.tabInside(around)
        let frame = WindowMarks.markerFrame(around: around, tabInside: tabInside)
        let spot = ripple.map { Point(x: $0.x - frame.minX, y: $0.y - frame.minY) }
        await overlay.send(TowerMarkMethod.Mark(id: id, caption: caption, tabInside: tabInside, placed: false, ripple: spot))
        guard let marker = await shown(overlay.appID, TowerMarkMethod.markerTitle, on: compositor), id == generation else { return }
        let keeper = await Self.keeper(of: focused, on: compositor)
        guard (try? await compositor.cover(target, with: marker, frame: frame, focused: keeper)) != nil, id == generation else { return }
        await overlay.send(TowerMarkMethod.Mark(id: id, caption: caption, tabInside: tabInside, placed: true, ripple: spot))
        if placing == id { placing = nil }
        await follow(target, with: marker, from: frame, tabInside: tabInside, mark: id, on: compositor)
    }

    /// Keeps the marker round its window while it shows, as the Mac's does: every 100 ms for the
    /// 1.6 s it lasts, it reads the window again and, when it moved or changed size, puts the
    /// marker round it again; a newer marker takes over.
    private func follow(
        _ target: CompositorWindow, with marker: CompositorWindow, from frame: CGRect, tabInside: Bool, mark id: Int, on compositor: any Compositor
    ) async {
        var last = frame
        for _ in 0..<16 {
            try? await Task.sleep(for: .milliseconds(100))
            guard id == generation, let now = try? await compositor.windows().first(where: { $0.id == target.id }), now.visible else { return }
            let moved = WindowMarks.markerFrame(around: now.outer ?? now.frame, tabInside: tabInside)
            guard moved != last else { continue }
            last = moved
            try? await compositor.cover(now, with: marker, frame: moved, focused: nil)
        }
    }

    /// Lays out the driving panel, puts it in the corner once the compositor shows it, and again a
    /// moment later (compositors place a new window themselves just after it maps), then shows it.
    func drive(_ driving: TowerMarkMethod.Driving, on compositor: any Compositor, overlay: WindowMarks.Overlay) async {
        drivings += 1
        let id = drivings
        if prepared != overlay.appID {
            try? await compositor.prepareMarker(appID: overlay.appID)
            prepared = overlay.appID
        }
        let listed = (try? await compositor.windows()) ?? []
        guard await !hidesWhatIsPointedAt(among: listed, on: compositor) else { return }
        let focused = listed.first { $0.focused && $0.appID != overlay.appID }
        var step = driving
        step.id = id
        step.placed = false
        await overlay.drive(step)
        guard await shown(overlay.appID, TowerMarkMethod.drivingTitle, on: compositor) != nil, id == drivings else { return }
        try? await Task.sleep(for: .milliseconds(60))
        guard let panel = await shown(overlay.appID, TowerMarkMethod.drivingTitle, on: compositor), id == drivings else { return }
        try? await compositor.placeInCorner(panel, focused: Self.keeper(of: focused, on: compositor))
        try? await Task.sleep(for: .milliseconds(200))
        guard id == drivings else { return }
        let settled = await shown(overlay.appID, TowerMarkMethod.drivingTitle, on: compositor) ?? panel
        try? await compositor.placeInCorner(settled, focused: Self.keeper(of: focused, on: compositor))
        step.placed = true
        await overlay.drive(step)
    }

    /// Whether the driving panel, which isn't up, would come up over something the user is being shown.
    private func hidesWhatIsPointedAt(among windows: [CompositorWindow], on compositor: any Compositor) async -> Bool {
        guard !windows.contains(where: { $0.title == TowerMarkMethod.drivingTitle && OwnUI.current.owns($0) }), let scene = try? await compositor.scene() else { return false }
        for screen in scene.screens {
            let corner = CGRect(x: screen.maxX - 340, y: screen.maxY - 260, width: 340, height: 260)
            if await PointingWindow.shared.isUp(in: corner) { return true }
        }
        return false
    }

    /// The window that is to have the focus once the marker app's window is in place.
    private static func keeper(of focused: CompositorWindow?, on compositor: any Compositor) async -> CompositorWindow? {
        OwnUI.keeper(of: focused, in: (try? await compositor.windows()) ?? [])
    }

    /// The marker app's window with `title` once the compositor shows it.
    private func shown(_ appID: String, _ title: String, on compositor: any Compositor, timeout: Duration = .seconds(2)) async -> CompositorWindow? {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if let window = try? await compositor.windows().first(where: { $0.appID == appID && $0.title == title }) { return window }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return nil
    }
}

/// The real mouse and keyboard, as virtual devices the compositor treats like the user's.
/// Positions are in layout points.
///
/// What takes several events is sent in parts, each through the `send` given with it, which throws
/// instead when no more may be sent. A part leaves no key down, and says how many characters it types.
protocol RealInput: Sendable {
    typealias Send = (_ characters: Int, _ part: () async throws -> Void) async throws -> Void
    func move(to point: CGPoint) async throws
    func button(_ button: UInt32, pressed: Bool) async throws
    /// Scrolls by the units of a touchpad, which `ScrollScale` works out for each app.
    func scroll(dx: Double, dy: Double, send: Send) async throws
    /// Holds modifiers (XKB's masks) until set to 0.
    func hold(_ modifiers: UInt32) async throws
    func type(_ text: String, send: Send) async throws
    /// Taps a key by XKB keysym name, holding modifiers.
    func tap(_ key: String, modifiers: UInt32, send: Send) async throws
    /// Waits until the compositor has handled everything sent; events still in flight when the
    /// connection closes are lost.
    func flush() async throws
    /// Hands the devices back after a step. They stay a while, as a real pointer stays where it
    /// was left, so a hover holds and the next step needn't wait for new devices.
    func release() async
}

enum Compositors {
    /// The compositor this session runs, when the harness knows how to ask it.
    static func current(environment: [String: String] = ProcessInfo.processInfo.environment) async -> (any Compositor)? {
        if let socket = SwayIPC.socketPath(environment: environment), FileManager.default.fileExists(atPath: socket) {
            return SwayCompositor(socket: socket)
        }
        guard let session = try? await SessionBus.shared.connection() else { return nil }
        if await GnomeCompositor.available(on: session) { return GnomeCompositor() }
        if LinuxPermissions.Desktop.current(environment) == .kde, await KWinCompositor.available(on: session) { return KWinCompositor() }
        return nil
    }

    /// The compositor, or why the harness can't ask it for windows, pixels or input.
    static func required(for command: String) async throws -> any Compositor {
        if let compositor = await current() { return compositor }
        if LinuxPermissions.Desktop.current() == .gnome {
            throw await LinuxPermissions.missing(
                "windows",
                "`\(command)` on GNOME needs the \(HarnessProduct.displayName) extension, which isn't running. Run `\(HarnessProduct.commandName) permissions grant windows`."
            )
        }
        throw RPCError(
            code: RPCErrorCode.failed,
            message: "`\(command)` needs a compositor the harness can ask for windows, pixels and input; so far that's GNOME, KDE, Sway and other wlroots compositors."
        )
    }

    /// Whether `title`, which an app gives one of its windows, is that of `window`, also with a
    /// browser's profile, or that it is a private one, after it, which the compositor isn't told.
    static func isTitle(_ title: String, of window: CompositorWindow) -> Bool {
        title == window.title || !window.title.isEmpty && [" - ", " ("].contains { title.hasPrefix(window.title + $0) }
    }

    /// The compositor window an AT-SPI window is: the app's only window, the one with its title as
    /// `isTitle` goes, the focused one, one whose title holds the other's, or the app's only window
    /// of a usable size when the others are popups and tooltips.
    static func match(_ windows: [CompositorWindow], pid: Int32?, title: String) -> CompositorWindow? {
        let mine = windows.filter { pid != nil && $0.pid == pid }
        if mine.count == 1 { return mine[0] }
        let named = mine.filter { isTitle(title, of: $0) }.max { $0.title.count < $1.title.count }
        if let found = mine.first(where: { $0.title == title }) ?? named ?? mine.first(where: \.focused) { return found }
        if !title.isEmpty, let found = mine.first(where: { !$0.title.isEmpty && ($0.title.contains(title) || title.contains($0.title)) }) {
            return found
        }
        let sized = mine.filter { !$0.minimized && $0.frame.width >= 100 && $0.frame.height >= 60 }
        return sized.count == 1 ? sized[0] : nil
    }

    /// The compositor window an AT-SPI window is, asking up to three times 200 ms apart, since
    /// KWin's window list sometimes misses a window for a moment; nil without a compositor.
    static func placed(pid: Int32?, title: String) async -> CompositorWindow? {
        guard let compositor = await current() else { return nil }
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(200)) }
            if let found = match((try? await compositor.windows()) ?? [], pid: pid, title: title) { return found }
        }
        return nil
    }
}

/// Sway and other wlroots compositors that speak its IPC: windows from the IPC tree, pixels
/// through wlr-screencopy.
struct SwayCompositor: Compositor {
    let socket: String

    var name: String { "Sway" }

    func windows() async throws -> [CompositorWindow] {
        try SwayIPC.windows(socket: socket).enumerated().map { position, window in
            CompositorWindow(
                id: window.id, pid: window.pid, title: window.title, appID: window.appID,
                frame: CGRect(x: window.x, y: window.y, width: window.width, height: window.height),
                focused: window.focused, visible: window.visible, output: window.output,
                outer: window.container.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) }, minimized: window.inScratchpad,
                floating: window.floating, fullscreen: window.fullscreen, stack: position
            )
        }
    }

    func scene() async throws -> Scene {
        let screens = try SwayIPC.outputs(socket: socket).map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        return Scene(windows: try await windows(), screens: screens)
    }

    /// The window's part of its output: Sway captures whole outputs only, so the harness's own
    /// windows in front of it are made clear for the moment of the capture.
    func capture(_ window: CompositorWindow) async throws -> WindowPicture {
        await MarkerWindow.shared.settled()
        await PointingWindow.shared.settled()
        let area = window.outer ?? window.frame
        let own = ((try? await windows()) ?? []).filter {
            ($0.appID ?? "").hasPrefix(HarnessProduct.linuxAppID) && $0.visible && $0.frame.intersects(area)
        }
        for shown in own { _ = try? SwayIPC.request(SwayIPC.command, "[con_id=\(shown.id)] opacity 0", socket: socket) }
        defer { for shown in own { _ = try? SwayIPC.request(SwayIPC.command, "[con_id=\(shown.id)] opacity 1", socket: socket) } }
        if !own.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
        return try await captureOutput(window)
    }

    /// Floating windows of other apps listed after `window`, so drawn above it, that overlap it.
    func covering(_ window: CompositorWindow) async -> [CompositorWindow] {
        let listed = (try? await windows()) ?? []
        guard let index = listed.firstIndex(where: { $0.id == window.id }) else { return [] }
        let area = window.outer ?? window.frame
        return listed[(index + 1)...].filter { other in
            other.floating && other.visible && !other.minimized && other.output == window.output
                && !(other.appID ?? "").hasPrefix(HarnessProduct.linuxAppID) && (other.outer ?? other.frame).intersects(area)
        }
    }

    private func captureOutput(_ window: CompositorWindow) async throws -> WindowPicture {
        let outputs = try SwayIPC.outputs(socket: socket)
        guard let layout = outputs.first(where: { $0.name == window.output }) ?? outputs.first(where: { output in
            CGRect(x: output.x, y: output.y, width: output.width, height: output.height).contains(CGPoint(x: window.frame.midX, y: window.frame.midY))
        }) else {
            throw RPCError(code: RPCErrorCode.failed, message: "Sway shows the window on no output it lists.")
        }
        let connection = try WaylandConnection.connect()
        defer { connection.close() }
        let capture = try await WaylandCapture.make(on: connection)
        guard let output = capture.outputs.first(where: { $0.name == layout.name }) ?? capture.outputs.first else {
            throw RPCError(code: RPCErrorCode.failed, message: "The compositor offers no output to capture.")
        }
        let image = try await capture.capture(output)
        let scale = Double(image.width) / max(layout.width, 1)
        let bitmap = Bitmap(width: image.width, height: image.height, pixels: image.rgba)
        let x = Int(bounded: ((window.frame.minX - layout.x) * scale).rounded()), y = Int(bounded: ((window.frame.minY - layout.y) * scale).rounded())
        guard let cropped = bitmap.cropped(
            x: x, y: y, width: Int(bounded: (window.frame.width * scale).rounded()), height: Int(bounded: (window.frame.height * scale).rounded())
        ) else {
            throw RPCError(code: RPCErrorCode.failed, message: "The window is outside its output, so there's nothing to capture.")
        }
        return WindowPicture(png: PNG.encode(cropped), scale: scale, cut: CGPoint(x: max(0, layout.x - window.frame.minX), y: max(0, layout.y - window.frame.minY)))
    }

    func activate(_ window: CompositorWindow) async throws {
        try await raise(window)
        try await Task.sleep(for: .milliseconds(80))
    }

    func raise(_ window: CompositorWindow) async throws {
        let reply = try SwayIPC.request(SwayIPC.command, "[con_id=\(window.id)] focus", socket: socket)
        guard let results = reply as? [[String: Any]], results.allSatisfy({ $0["success"] as? Bool ?? false }) else {
            throw RPCError(code: RPCErrorCode.failed, message: "Sway didn't bring the window to the front.")
        }
    }

    func prepareBar(appID: String) async throws {
        let pattern = "^" + appID.replacingOccurrences(of: ".", with: "\\.") + "$"
        _ = try SwayIPC.request(SwayIPC.command, "no_focus [app_id=\"\(pattern)\"]", socket: socket)
        for command in ["floating enable", "border none", "sticky enable"] {
            _ = try SwayIPC.request(SwayIPC.command, "for_window [app_id=\"\(pattern)\"] \(command)", socket: socket)
        }
    }

    func placeBar(_ window: CompositorWindow, over front: CompositorWindow?) async throws {
        try putBar(window, over: front, then: ", focus")
    }

    func placeBarAside(_ window: CompositorWindow, over front: CompositorWindow?) async throws {
        try putBar(window, over: front, then: "")
        try await refocus(front, from: window)
    }

    private func putBar(_ window: CompositorWindow, over front: CompositorWindow?, then command: String) throws {
        let areas = try SwayIPC.workAreas(socket: socket)
        guard let area = areas.first(where: { $0.output == front?.output }) ?? areas.first(where: \.isFocused) ?? areas.first else { return }
        let x = area.x + (area.width - window.frame.width) / 2, y = area.y + BarWindow.gap
        _ = try SwayIPC.request(
            SwayIPC.command,
            "[con_id=\(window.id)] floating enable, border none, sticky enable, move absolute position \(Int(bounded: x.rounded())) \(Int(bounded: y.rounded()))\(command)",
            socket: socket
        )
    }

    func devices() async throws -> any RealInput {
        try await InputDevices.shared.input(socket: socket)
    }

    /// A virtual keyboard has modifiers of its own there, so the user's never get into what Otto sends.
    func holdsModifiers() async -> Bool { false }

    /// Sway has no minimizing, so a minimized window goes to the scratchpad, and comes back
    /// tiled; restoring one that isn't there gives it focus. A tiled window floats to be moved or
    /// resized.
    func arrange(_ window: CompositorWindow, _ change: WindowChange) async throws {
        let outer = window.outer ?? window.frame
        let command: String
        switch change {
        case .move(let point):
            command = "floating enable, move absolute position \(Int(bounded: (point.x - (window.frame.minX - outer.minX)).rounded())) \(Int(bounded: (point.y - (window.frame.minY - outer.minY)).rounded()))"
        case .resize(let size):
            let width = size.width + outer.width - window.frame.width, height = size.height + outer.height - window.frame.height
            command = "floating enable, resize set width \(Int(bounded: width.rounded())) px height \(Int(bounded: height.rounded())) px, move absolute position \(Int(bounded: outer.minX.rounded())) \(Int(bounded: outer.minY.rounded()))"
        case .minimize:
            command = "move scratchpad"
        case .restore:
            command = window.minimized ? "scratchpad show, floating disable" : "focus"
        case .fullscreen(let on):
            command = "fullscreen \(on ? "enable" : "disable")"
        case .close:
            command = "kill"
        }
        let reply = try SwayIPC.request(SwayIPC.command, "[con_id=\(window.id)] \(command)", socket: socket)
        guard let results = reply as? [[String: Any]], results.allSatisfy({ $0["success"] as? Bool ?? false }) else {
            let error = (reply as? [[String: Any]])?.compactMap { $0["error"] as? String }.first
            throw RPCError(code: RPCErrorCode.failed, message: "Sway didn't do that\(error.map { ": \($0)" } ?? ".")")
        }
    }

    func place(_ window: CompositorWindow, near point: CGPoint) async throws {
        let outputs = try SwayIPC.outputs(socket: socket)
        let containing = outputs.first { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height).contains(point) } ?? outputs.first
        guard let output = containing else { return }
        let anchor = point == .zero ? CGPoint(x: output.x + output.width, y: output.y) : point
        let x = min(max(anchor.x - window.frame.width / 2, output.x + 8), output.x + output.width - window.frame.width - 8)
        let below = anchor.y < output.y + output.height / 2
        let y = below ? anchor.y + 16 : anchor.y - window.frame.height - 16
        _ = try SwayIPC.request(
            SwayIPC.command, "[con_id=\(window.id)] floating enable, move absolute position \(Int(bounded: x)) \(Int(bounded: max(y, output.y)))", socket: socket
        )
    }

    func prepareMarker(appID: String) async throws {
        let pattern = "^" + appID.replacingOccurrences(of: ".", with: "\\.") + "$"
        _ = try SwayIPC.request(SwayIPC.command, "no_focus [app_id=\"\(pattern)\"]", socket: socket)
        _ = try SwayIPC.request(SwayIPC.command, "for_window [app_id=\"\(pattern)\"] floating enable", socket: socket)
    }

    func cover(_ target: CompositorWindow, with marker: CompositorWindow, frame: CGRect, focused: CompositorWindow?) async throws {
        let reply = try SwayIPC.request(
            SwayIPC.command,
            "[con_id=\(marker.id)] floating enable, border none, resize set \(Int(bounded: frame.width.rounded())) \(Int(bounded: frame.height.rounded())), move absolute position \(Int(bounded: frame.minX.rounded())) \(Int(bounded: frame.minY.rounded()))",
            socket: socket
        )
        guard let results = reply as? [[String: Any]], results.allSatisfy({ $0["success"] as? Bool ?? false }) else {
            throw RPCError(code: RPCErrorCode.failed, message: "Sway didn't put the marker in place.")
        }
        try await refocus(focused, from: marker)
    }

    func placeInCorner(_ window: CompositorWindow, focused: CompositorWindow?) async throws {
        let outputs = try SwayIPC.outputs(socket: socket)
        let center = focused.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
        guard let output = outputs.first(where: { output in
            center.map { CGRect(x: output.x, y: output.y, width: output.width, height: output.height).contains($0) } ?? false
        }) ?? outputs.first else { return }
        let x = output.x + output.width - window.frame.width - 24, y = output.y + output.height - window.frame.height - 24
        _ = try SwayIPC.request(
            SwayIPC.command, "[con_id=\(window.id)] floating enable, border none, move absolute position \(Int(bounded: x)) \(Int(bounded: y))", socket: socket
        )
        try await refocus(focused, from: window)
    }
}

/// The virtual devices kept between steps, closed after a while unused.
actor InputDevices {
    static let shared = InputDevices()
    static let idle = Duration.seconds(30)

    private var current: WlrootsInput?
    private var generation = 0

    func input(socket: String) async throws -> WlrootsInput {
        generation += 1
        let mine = generation
        defer { scheduleClose(after: mine) }
        if let current, !current.connection.isClosed { return current }
        let connection = try WaylandConnection.connect()
        do {
            let devices = try await WaylandInput.make(on: connection)
            let input = WlrootsInput(connection: connection, devices: devices, outputs: try SwayIPC.outputs(socket: socket))
            try input.prepare()
            try await connection.roundtrip()
            try await Task.sleep(for: .milliseconds(150))
            current = input
            return input
        } catch {
            connection.close()
            if case WaylandError.missingGlobal(let name) = error {
                throw RPCError(code: RPCErrorCode.failed, message: "The compositor doesn't offer \(name), which real input needs on wlroots.")
            }
            throw error
        }
    }

    private func scheduleClose(after use: Int) {
        Task {
            try? await Task.sleep(for: Self.idle)
            closeIfUnused(since: use)
        }
    }

    private func closeIfUnused(since use: Int) {
        guard use == generation, let current else { return }
        current.close()
        self.current = nil
    }
}

/// Real input through wlroots' virtual pointer and virtual keyboard, with a pointer per
/// output so positions map onto the output under them.
final class WlrootsInput: RealInput, @unchecked Sendable {
    let connection: WaylandConnection
    let devices: WaylandInput
    let outputs: [SwayOutput]
    private var pointers: [String: WaylandPointer] = [:]
    private var current: WaylandPointer?
    private var modifierKeyboard: WaylandKeyboard?
    /// The modifiers the step holds itself.
    private var held: UInt32 = 0

    init(connection: WaylandConnection, devices: WaylandInput, outputs: [SwayOutput]) {
        self.connection = connection
        self.devices = devices
        self.outputs = outputs
    }

    /// Makes a pointer on every output, so the compositor has them before the first move; on a
    /// seat with no other pointer, apps bind theirs only after it appears.
    func prepare() throws {
        for output in outputs { pointers[output.name] = try devices.pointer(on: output.name) }
    }

    func flush() async throws {
        try await connection.roundtrip()
    }

    func move(to point: CGPoint) async throws {
        guard let output = outputs.first(where: { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height).contains(point) }) ?? outputs.first else {
            throw RPCError(code: RPCErrorCode.failed, message: "The compositor lists no outputs to move the pointer on.")
        }
        let pointer = try pointers[output.name] ?? devices.pointer(on: output.name)
        pointers[output.name] = pointer
        current = pointer
        try pointer.move(x: point.x - output.x, y: point.y - output.y, width: output.width, height: output.height)
    }

    func button(_ button: UInt32, pressed: Bool) async throws {
        guard let current else { throw RPCError(code: RPCErrorCode.failed, message: "The pointer hasn't moved anywhere yet.") }
        if pressed { try liftModifiers() }
        try current.button(button, pressed: pressed)
    }

    func scroll(dx: Double, dy: Double, send: Send) async throws {
        guard let current else { throw RPCError(code: RPCErrorCode.failed, message: "The pointer hasn't moved anywhere yet.") }
        let parts = ScrollScale.parts(dx: dx, dy: dy)
        var hasBegun = false
        try liftModifiers()
        let outcome = await Result {
            for _ in 0..<parts.count {
                try await send(0) { try current.scroll(dx: parts.dx, dy: parts.dy) }
                hasBegun = true
                try await Task.sleep(for: .milliseconds(8))
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        if hasBegun { try current.endScroll(dx: parts.dx, dy: parts.dy) }
        return try outcome.get()
    }

    func hold(_ modifiers: UInt32) async throws {
        try setModifiers(modifiers)
        held = modifiers
    }

    private func setModifiers(_ modifiers: UInt32) throws {
        let keyboard = try modifierKeyboard ?? devices.keyboard(keys: [])
        modifierKeyboard = keyboard
        try keyboard.setModifiers(modifiers)
    }

    /// A modifier that no key gives and no app looks at.
    private static let unusedModifier: UInt32 = 1 << 5

    /// Has apps see none of the modifiers the user holds, until the next key they press or let go of: apps are told of
    /// those of the keyboard that changed last, and this one's change is one that means nothing.
    private func liftModifiers() throws {
        guard held == 0 else { return }
        try setModifiers(Self.unusedModifier)
        try setModifiers(0)
    }

    /// How many characters are typed before the compositor is waited for and the next ones may be
    /// held back.
    static let burst = 32

    func type(_ text: String, send: Send) async throws {
        for piece in XKBKeymap.pieces(of: text) {
            try await withKeyboard(keys: piece.map(XKBKeymap.keysym(for:))) { keyboard in
                var rest = piece[...]
                while !rest.isEmpty {
                    let burst = rest.prefix(Self.burst)
                    rest = rest.dropFirst(Self.burst)
                    try await send(burst.count) {
                        try keyboard.type(String(burst))
                        try await connection.roundtrip()
                    }
                }
            }
        }
    }

    func tap(_ key: String, modifiers: UInt32, send: Send) async throws {
        try await withKeyboard(keys: [key]) { keyboard in
            try await send(0) {
                try keyboard.tap(key, modifiers: modifiers)
                try await connection.roundtrip()
            }
        }
    }

    /// A keyboard with its own keymap for one burst of keys. Apps notice a new keyboard only
    /// once the compositor has told them about it, which on a seat with no other keyboard (a
    /// headless session) means binding one and getting focus, so the keys wait a moment for
    /// that, and the keyboard stays a moment after for the last ones to be handled, also when the
    /// burst is cut short.
    private func withKeyboard(keys: [String], _ body: (WaylandKeyboard) async throws -> Void) async throws {
        let keyboard = try devices.keyboard(keys: keys)
        defer { keyboard.close() }
        try await connection.roundtrip()
        try await Task.sleep(for: .milliseconds(150))
        let outcome = await Result { try await body(keyboard) }
        try await Task.sleep(for: .milliseconds(100))
        try outcome.get()
    }

    func release() async {
        try? modifierKeyboard?.setModifiers(0)
    }

    func close() {
        try? modifierKeyboard?.setModifiers(0)
        modifierKeyboard?.close()
        for pointer in pointers.values { pointer.close() }
        connection.close()
    }
}

