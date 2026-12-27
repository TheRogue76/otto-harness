#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessProtocol
import HarnessWayland
import Synchronization

/// Where the card with a question goes: at the top of the screen, clear of the talk bar.
enum CardPlace {
    /// How far below the top of the work area it is, and how far from the talk bar.
    static let top = 70.0, gap = 12.0

    /// The top-left corner of a card of `size` in `area`, the part of the screen windows go in: below
    /// `bar` when that is in its way, or beside it when there is no room below.
    static func origin(of size: CGSize, in area: CGRect, clearOf bar: CGRect?) -> CGPoint {
        let left = area.minX + ((area.width - size.width) / 2).rounded()
        let usual = CGPoint(x: left, y: min(area.minY + top, max(area.minY, area.maxY - size.height)))
        guard let bar, bar.insetBy(dx: -gap, dy: -gap).intersects(CGRect(origin: usual, size: size)) else { return usual }
        if bar.maxY + gap + size.height <= area.maxY { return CGPoint(x: left, y: bar.maxY + gap) }
        if bar.maxX + gap + size.width <= area.maxX { return CGPoint(x: bar.maxX + gap, y: usual.y) }
        if bar.minX - gap - size.width >= area.minX { return CGPoint(x: bar.minX - gap - size.width, y: usual.y) }
        return CGPoint(x: left, y: max(area.minY, area.maxY - size.height))
    }
}

/// The window with a question for the user, as the compositor has it, and the window they were in before
/// it came up, which keeps the focus.
public actor CardWindow {
    /// The marker app the compositor was made ready for.
    private static let prepared = Mutex<String?>(nil)

    private let compositor: any Compositor
    private let appID: String
    /// The window the user is in.
    private var front: CompositorWindow?
    /// The window taken out of full screen so that the card can be seen.
    private var lowered: CompositorWindow?
    /// The room the card has above it in its window.
    public private(set) var space = 0.0

    /// Nil when nothing can be told of this session's windows. `appID` is the marker app's.
    public init?(appID: String) async {
        guard let compositor = await Compositors.current() else { return nil }
        self.init(appID: appID, compositor: compositor)
    }

    init(appID: String, compositor: any Compositor) {
        (self.appID, self.compositor) = (appID, compositor)
    }

    /// Why this desktop can't show a question; nil when it can.
    public static func problem() async -> String? { await BarWindow.problem() }

    /// Readies the compositor for the card, and notes the window the user is in.
    public func prepare() async {
        await Self.prepare(compositor, for: appID)
        front = (try? await compositor.windows())?.first { $0.focused && $0.appID != appID }
    }

    /// Readies the compositor for the windows of the marker app that show for more than a moment.
    static func prepare(_ compositor: any Compositor, for appID: String) async {
        guard prepared.withLock({ $0 }) != appID, (try? await compositor.prepareMarker(appID: appID)) != nil else { return }
        prepared.withLock { $0 = appID }
    }

    private func window(in windows: [CompositorWindow]) -> CompositorWindow? {
        windows.first { $0.appID == appID && $0.title == TowerAnswerMethod.title }
    }

    /// Waits until the compositor has the card's window.
    public func comesUp(within timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if let listed = try? await compositor.windows(), let card = window(in: listed), card.frame.width > 0 { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// Puts the card in its place, unless it is there, and gives the focus back to the user's window when
    /// the card has it. False when the card's window is gone or can't be moved.
    public func settle() async -> Bool {
        guard let scene = try? await compositor.scene(), let card = window(in: scene.windows) else { return false }
        if let focused = scene.windows.first(where: \.focused), focused.appID != appID { front = focused }
        if let now = front.flatMap({ front in scene.windows.first { $0.id == front.id && $0.key == front.key } }), now.fullscreen == true, lowered == nil {
            lowered = now
            try? await compositor.arrange(now, .fullscreen(false))
        }
        let bar = scene.windows.first { $0.appID == OwnUI.barAppID && $0.isShown }
        guard let left = try? await compositor.placeCard(card, space: space, over: front, clearOf: bar?.frame) else { return false }
        space = left
        if card.focused { try? await compositor.refocus(OwnUI.keeper(of: front, in: scene.windows), from: card) }
        return true
    }

    /// Gives the focus back when the card has it, and full screen to the window that it was taken from.
    public func finish() async {
        guard let windows = try? await compositor.windows() else { return }
        if let card = window(in: windows), card.focused { try? await compositor.refocus(OwnUI.keeper(of: front, in: windows), from: card) }
        guard let lowered else { return }
        self.lowered = nil
        if let now = windows.first(where: { $0.id == lowered.id && $0.key == lowered.key }), now.fullscreen == false {
            try? await compositor.arrange(now, .fullscreen(true))
        }
    }
}

extension SwayCompositor {
    func placeCard(_ window: CompositorWindow, space: Double, over front: CompositorWindow?, clearOf bar: CGRect?) async throws -> Double {
        let areas = try SwayIPC.workAreas(socket: socket)
        guard let area = areas.first(where: { $0.output == front?.output }) ?? areas.first(where: \.isFocused) ?? areas.first else { return 0 }
        let place = CardPlace.origin(of: window.frame.size, in: CGRect(x: area.x, y: area.y, width: area.width, height: area.height), clearOf: bar)
        guard window.frame.origin != place else { return 0 }
        _ = try SwayIPC.request(
            SwayIPC.command,
            "[con_id=\(window.id)] floating enable, border none, sticky enable, move absolute position \(Int(bounded: place.x.rounded())) \(Int(bounded: place.y.rounded()))",
            socket: socket
        )
        return 0
    }
}

extension KWinCompositor {
    func placeCard(_ window: CompositorWindow, space: Double, over front: CompositorWindow?, clearOf bar: CGRect?) async throws -> Double {
        func key(_ window: CompositorWindow?) -> String { (window?.key ?? "").replacingOccurrences(of: "\"", with: "") }
        let area = try await KWinScripts.shared.run("""
            const find = key => workspace.windowList().find(w => w.internalId.toString() === key);
            const card = find("\(key(window))");
            const area = card ? workspace.clientArea(KWin.PlacementArea, find("\(key(front))") || card) : null;
            reply(area ? [area.x, area.y, area.width, area.height] : null);
            """)
        guard let area = CompositorWindow.rect(try JSONSerialization.jsonObject(with: Data(area.utf8), options: .fragmentsAllowed)) else {
            throw RPCError(code: RPCErrorCode.failed, message: "KWin didn't say where the question goes.")
        }
        let place = CardPlace.origin(of: window.frame.size, in: area, clearOf: bar)
        guard window.frame.origin != place else { return 0 }
        let done = try await KWinScripts.shared.run("""
            const card = workspace.windowList().find(w => w.internalId.toString() === "\(key(window))");
            if (card) {
                card.skipTaskbar = true;
                card.skipSwitcher = true;
                card.skipPager = true;
                card.onAllDesktops = true;
                card.keepAbove = true;
                const frame = card.frameGeometry;
                card.frameGeometry = {x: \(Int(bounded: place.x)), y: \(Int(bounded: place.y)), width: frame.width, height: frame.height};
            }
            reply(Boolean(card));
            """)
        guard done == "true" else { throw RPCError(code: RPCErrorCode.failed, message: "KWin didn't put the question in place.") }
        return 0
    }
}

extension GnomeCompositor {
    /// The extension only puts a window at the top or the bottom of the screen, so the room above the
    /// card is part of its window.
    func placeCard(_ window: CompositorWindow, space: Double, over front: CompositorWindow?, clearOf bar: CGRect?) async throws -> Double {
        let layout = try await json("Layout") as? [String: Any] ?? [:]
        let top = Self.topCentre(ofMonitor: (front ?? window).output, in: layout)
        let screen = Self.screens(from: layout).first { $0.contains(top) } ?? .zero
        let size = CGSize(width: window.frame.width, height: max(window.frame.height - space, 1))
        let area = CGRect(x: screen.minX, y: max(window.frame.minY - Self.edge, screen.minY), width: screen.width, height: screen.maxY - max(window.frame.minY - Self.edge, screen.minY))
        let place = CardPlace.origin(of: size, in: area, clearOf: bar)
        if window.frame.midX.rounded() != (place.x + size.width / 2).rounded() || window.frame.minY > screen.midY || space == 0 {
            _ = try await call("PlaceNear", [.uint64(UInt64(clamping: window.id)), .int32(Int32(bounded: place.x + size.width / 2)), .int32(Int32(bounded: top.y))])
            _ = try await call("KeepAbove", [.uint64(UInt64(clamping: window.id))])
        }
        let now = try await windows().first { $0.id == window.id } ?? window
        return max(CardPlace.origin(of: size, in: CGRect(x: screen.minX, y: now.frame.minY - Self.edge, width: screen.width, height: screen.maxY - now.frame.minY + Self.edge), clearOf: bar).y - now.frame.minY, 1)
    }

    /// How far from the edge of the work area the extension puts a window.
    private static let edge = 6.0
}
