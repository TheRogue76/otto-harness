#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessProtocol
import HarnessWayland

/// The window that shows the user where something is, with a ring round it and a note beside it. The marker
/// app draws it; one shows at a time, and it goes as soon as what it is round has moved or can't be seen.
public actor PointingWindow {
    public static let shared = PointingWindow()

    /// The marker app: its app ID, and how to hand it a step.
    public struct Overlay: Sendable {
        public let appID: String
        public let send: @Sendable (TowerMarkMethod.Pointing) async -> Void

        public init(appID: String, send: @escaping @Sendable (TowerMarkMethod.Pointing) async -> Void) {
            (self.appID, self.send) = (appID, send)
        }
    }

    /// What the ring goes round.
    struct Target: Sendable {
        var window: CompositorWindow
        /// Its visible part, in the window.
        var part: CGRect
        /// The element as messages name it.
        var name: String
        /// Whether it is still where it was in the window.
        var isStill: @Sendable () async -> Bool
        /// Whether whoever pointed at it has been stopped.
        var isStopped: @Sendable () async -> Bool

        /// The visible part on the screen, with the window where `window` is.
        func frame(in window: CompositorWindow) -> CGRect { part.offsetBy(dx: window.frame.minX, dy: window.frame.minY) }
    }

    private struct Shown {
        var step: TowerMarkMethod.Pointing
        var frame: CGRect
    }

    private let current: @Sendable () async -> (any Compositor)?
    private let own: OwnUI.Build
    private var overlay: @Sendable () async -> Overlay? = { nil }
    private var last = 0
    private var answers: [TowerMarkMethod.Pointing.Stage: TowerPointedMethod.Params] = [:]
    private var shown: Shown?
    private var placing: Int?

    init(own: OwnUI.Build = OwnUI.current, compositor: @escaping @Sendable () async -> (any Compositor)? = { await Compositors.current() }) {
        (self.own, current) = (own, compositor)
    }

    /// Sets where the marker app is reached; `overlay` gives none when it isn't installed.
    public func connect(_ overlay: @escaping @Sendable () async -> Overlay?) { self.overlay = overlay }

    /// Takes what the marker app says it has done.
    public func took(_ answer: TowerPointedMethod.Params) {
        guard answer.id == last else { return }
        if answer.stage == .end {
            shown = nil
            return
        }
        answers[answer.stage] = answer
    }

    /// The compositor and the marker app, or why nothing can be pointed at on this desktop.
    @discardableResult
    func ready() async throws -> (compositor: any Compositor, overlay: Overlay) {
        let words = "Tell the user in words where it is."
        guard let compositor = await current() else {
            let why = LinuxPermissions.Desktop.current() == .gnome
                ? "Pointing something out needs the \(HarnessProduct.displayName) extension for GNOME, which isn't running."
                : "This desktop doesn't tell \(HarnessProduct.displayName) where windows are, so nothing can be pointed out on it; GNOME, KDE Plasma and Sway do."
            throw RPCError(code: RPCErrorCode.failed, message: "\(why) \(words)")
        }
        guard let overlay = await overlay() else {
            throw RPCError(code: RPCErrorCode.failed, message: "The part of \(HarnessProduct.displayName) that shows windows isn't installed, so nothing can be pointed out. \(words)")
        }
        return (compositor, overlay)
    }

    /// Throws when the user can't see `spot` of a window, given in it, or no ring over it.
    func check(_ spot: CGPoint, of window: CompositorWindow, name: String, in scene: Scene, on compositor: any Compositor) throws -> CompositorWindow {
        guard let now = WindowStanding(of: window, in: scene.windows).window else { throw PointingObstacle.gone.refusal(of: name) }
        let place = CGPoint(x: now.frame.minX + spot.x, y: now.frame.minY + spot.y)
        if let obstacle = PointingObstacle.at(place, of: now, in: scene, own: own) { throw obstacle.refusal(of: name, own: own) }
        if compositor.hidesPointing(over: now) {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(name)'s window is full screen, and \(compositor.name) shows nothing above one. Take it out of full screen first (window exit-fullscreen), or tell the user in words where it is."
            )
        }
        return now
    }

    /// Rings `target` with `note` beside it and returns once that is on the screen; throws when the user
    /// couldn't see it there.
    func show(_ target: Target, note: String) async throws {
        let (compositor, overlay) = try await ready()
        last += 1
        let id = last
        (answers, shown, placing) = ([:], nil, id)
        defer { if placing == id { placing = nil } }
        do {
            try await bringUp(target, note: note, id: id, on: compositor, overlay: overlay)
        } catch {
            if id == last { await overlay.send(.init(id: id, stage: .end)) }
            throw error
        }
    }

    private func bringUp(_ target: Target, note: String, id: Int, on compositor: any Compositor, overlay: Overlay) async throws {
        await CardWindow.prepare(compositor, for: overlay.appID)
        let before = try await compositor.scene()
        let window = try check(CGPoint(x: target.part.midX, y: target.part.midY), of: target.window, name: target.name, in: before, on: compositor)
        let front = before.windows.first { $0.focused && $0.appID != overlay.appID }
        await overlay.send(.init(id: id, stage: .lay, note: note))
        let laid = try await answer(.lay, to: id, within: .seconds(6))
        let own = try await listed(overlay.appID, on: compositor, id: id) { $0.frame.width > 0 }
        let around = target.frame(in: window), middle = CGPoint(x: around.midX, y: around.midY)
        let screen = before.screens.first { $0.contains(middle) } ?? around
        let place = try await put(id: id, on: compositor, overlay: overlay) {
            let area = try await compositor.pointingArea(on: window, screen: screen, with: own)
            return (PointingPlace(around: around, note: laid.note.map { CGSize(width: $0.width, height: $0.height) }, in: area, of: screen), area)
        }
        let step = TowerMarkMethod.Pointing(
            id: id, stage: .show, note: note, ring: Self.rect(place.ring), label: place.note.map(Self.rect), seconds: PointingPlace.seconds(for: note)
        )
        let scene = try await compositor.scene()
        let now = try check(CGPoint(x: target.part.midX, y: target.part.midY), of: target.window, name: target.name, in: scene, on: compositor)
        guard now.frame == window.frame, await target.isStill() else {
            throw RPCError(code: RPCErrorCode.failed, message: "\(target.name) moved while it was being pointed at. Try again once its window holds still.")
        }
        guard await !target.isStopped() else { throw Self.replaced }
        await overlay.send(step)
        _ = try await answer(.show, to: id, within: .seconds(2))
        shown = Shown(step: step, frame: place.window)
        if let own = scene.windows.first(where: { Self.isPointing($0, overlay.appID) }) {
            try? await compositor.refocus(OwnUI.keeper(of: front, in: scene.windows), from: own)
        }
        Task { await watch(target, at: now.frame, id: id, on: compositor, overlay: overlay) }
    }

    /// Gives the clear window the size and the place that `measured` works out, with the work area, and looks
    /// whether it has them. A compositor may move a new window itself just after it shows, so each try
    /// measures again.
    private func put(
        id: Int, on compositor: any Compositor, overlay: Overlay, _ measured: @Sendable () async throws -> (PointingPlace, CGRect)
    ) async throws -> PointingPlace {
        let resize: @Sendable (CGSize) async throws -> CompositorWindow = { size in
            await overlay.send(.init(id: id, stage: .size, window: Size(width: size.width, height: size.height)))
            return try await self.listed(overlay.appID, on: compositor, id: id) { Self.isSame($0.frame.size, size) }
        }
        for attempt in 0..<5 {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(80)) }
            let (place, area) = try await measured(), frame = place.window
            try await compositor.putPointing(at: frame, in: area, resize: resize)
            var isThere = true
            for _ in 0..<2 where isThere {
                try await Task.sleep(for: .milliseconds(30))
                let now = try await listed(overlay.appID, on: compositor, id: id) { _ in true }.frame
                isThere = Self.isSame(now.size, frame.size) && abs(now.minX - frame.minX) <= 1 && abs(now.minY - frame.minY) <= 1
            }
            if isThere { return place }
        }
        throw Self.notUp
    }

    private static func isSame(_ one: CGSize, _ other: CGSize) -> Bool {
        abs(one.width - other.width) <= 1 && abs(one.height - other.height) <= 1
    }

    private static func isPointing(_ window: CompositorWindow, _ appID: String) -> Bool {
        window.appID == appID && window.title == TowerMarkMethod.pointingTitle
    }

    private static func rect(_ frame: CGRect) -> Rect { Rect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height) }

    /// The ring's window once the compositor lists it as `isRight` wants it.
    private func listed(_ appID: String, on compositor: any Compositor, id: Int, _ isRight: @Sendable (CompositorWindow) -> Bool) async throws -> CompositorWindow {
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline {
            guard id == last else { throw Self.replaced }
            if let found = try? await compositor.windows().first(where: { Self.isPointing($0, appID) }), isRight(found) { return found }
            try await Task.sleep(for: .milliseconds(15))
        }
        throw Self.notUp
    }

    /// What the marker app says once it has done a step.
    private func answer(_ stage: TowerMarkMethod.Pointing.Stage, to id: Int, within timeout: Duration) async throws -> TowerPointedMethod.Params {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            guard id == last else { throw Self.replaced }
            if let answer = answers.removeValue(forKey: stage) { return answer }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw Self.notUp
    }

    private static let notUp = RPCError(code: RPCErrorCode.failed, message: "The ring didn't come up, so the user was shown nothing. Tell them in words where it is.")
    private static let replaced = RPCError(code: RPCErrorCode.failed, message: "The ring was taken away before it came up, so the user was shown nothing.")

    /// Takes the ring away as soon as what it is round moves, goes or is covered, or whoever showed it is
    /// stopped. The marker app itself does so once its time is up.
    private func watch(_ target: Target, at frame: CGRect, id: Int, on compositor: any Compositor, overlay: Overlay) async {
        guard let seconds = shown?.step.seconds else { return }
        let deadline = ContinuousClock.now + .seconds(seconds)
        let spot = CGPoint(x: target.part.midX + frame.minX, y: target.part.midY + frame.minY)
        var misses = 0
        while id == last, shown != nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(150))
            guard let scene = try? await compositor.scene() else { continue }
            let obstacle = PointingObstacle.at(spot, of: target.window, in: scene, own: own)
            misses = obstacle == .gone ? misses + 1 : 0
            if obstacle == .gone, misses < 2 { continue }
            let hasMoved = WindowStanding(of: target.window, in: scene.windows).window?.frame != frame
            if obstacle != nil || hasMoved { break }
            if await target.isStopped() { break }
            if await !target.isStill() { break }
        }
        guard id == last, shown != nil else { return }
        shown = nil
        await overlay.send(.init(id: id, stage: .end))
    }

    /// Takes away the ring that shows or is coming up.
    public func takeAway() async {
        guard shown != nil || placing != nil else { return }
        let id = last
        last += 1
        (shown, placing) = (nil, nil)
        await overlay()?.send(.init(id: id, stage: .end))
    }

    /// Waits, up to `timeout`, for a ring that is coming up to show, so that a picture which hides Otto's
    /// windows finds it.
    func settled(timeout: Duration = .milliseconds(800)) async {
        let deadline = ContinuousClock.now + timeout
        while placing != nil, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// Whether the ring or its note is in `area` of the screen.
    func isUp(in area: CGRect) -> Bool { shown?.frame.intersects(area) == true }

    /// Runs `body`, which takes a picture of the whole screen, with the ring clear for that long when it is
    /// in `area`.
    func cleared<T: Sendable>(in area: CGRect, _ body: @Sendable () async throws -> T) async throws -> T {
        await settled()
        guard isUp(in: area), let step = shown?.step, let overlay = await overlay() else { return try await body() }
        await overlay.send(.init(id: step.id, stage: .clear))
        if (try? await answer(.clear, to: step.id, within: .milliseconds(500))) != nil { try? await Task.sleep(for: .milliseconds(40)) }
        let outcome = await Result { try await body() }
        if shown?.step.id == step.id { await overlay.send(step) }
        return try outcome.get()
    }
}

extension Compositor {
    func hidesPointing(over window: CompositorWindow) -> Bool { window.fullscreen == true }
    var showsPopUpsAbovePointing: Bool { true }
    func pointingArea(on window: CompositorWindow, screen: CGRect, with own: CompositorWindow) async throws -> CGRect { screen }
    func putPointing(at frame: CGRect, in area: CGRect, resize: @Sendable (CGSize) async throws -> CompositorWindow) async throws {}
}

extension SwayCompositor {
    func pointingArea(on window: CompositorWindow, screen: CGRect, with own: CompositorWindow) async throws -> CGRect {
        try SwayIPC.workAreas(socket: socket).map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }.first { screen.contains(CGPoint(x: $0.midX, y: $0.midY)) } ?? screen
    }

    func putPointing(at frame: CGRect, in area: CGRect, resize: @Sendable (CGSize) async throws -> CompositorWindow) async throws {
        let own = try await resize(frame.size)
        _ = try SwayIPC.request(
            SwayIPC.command,
            "[con_id=\(own.id)] floating enable, border none, sticky enable, move absolute position \(Int(bounded: frame.minX)) \(Int(bounded: frame.minY))",
            socket: socket
        )
    }
}

extension KWinCompositor {
    private static func key(_ window: CompositorWindow) -> String { (window.key ?? "").replacingOccurrences(of: "\"", with: "") }

    func pointingArea(on window: CompositorWindow, screen: CGRect, with own: CompositorWindow) async throws -> CGRect {
        let area = try await KWinScripts.shared.run("""
            const target = workspace.windowList().find(w => w.internalId.toString() === "\(Self.key(window))");
            const point = {x: \(screen.midX), y: \(screen.midY)};
            const area = target ? workspace.clientArea(KWin.MaximizeArea, workspace.screenAt(point), workspace.currentDesktop) : null;
            reply(area ? [area.x, area.y, area.width, area.height] : null);
            """)
        return CompositorWindow.rect(try? JSONSerialization.jsonObject(with: Data(area.utf8), options: .fragmentsAllowed)) ?? screen
    }

    func putPointing(at frame: CGRect, in area: CGRect, resize: @Sendable (CGSize) async throws -> CompositorWindow) async throws {
        let own = try await resize(frame.size)
        let done = try await KWinScripts.shared.run("""
            const own = workspace.windowList().find(w => w.internalId.toString() === "\(Self.key(own))");
            if (own) {
                own.skipTaskbar = true;
                own.skipSwitcher = true;
                own.skipPager = true;
                own.onAllDesktops = true;
                own.keepAbove = true;
                own.frameGeometry = {x: \(Int(bounded: frame.minX)), y: \(Int(bounded: frame.minY)), width: own.frameGeometry.width, height: own.frameGeometry.height};
            }
            reply(Boolean(own));
            """)
        guard done == "true" else { throw RPCError(code: RPCErrorCode.failed, message: "KWin didn't put the ring in place.") }
    }
}

extension GnomeCompositor {
    var showsPopUpsAbovePointing: Bool { false }

    /// The extension doesn't tell the work area, so it is worked out from where the extension puts `own`,
    /// which is still clear, at both ends of it.
    func pointingArea(on window: CompositorWindow, screen: CGRect, with own: CompositorWindow) async throws -> CGRect {
        let first = try await end(own, at: CGPoint(x: screen.minX + 1, y: screen.minY + 1))
        return PointingPlace.area(from: first, to: try await end(own, at: CGPoint(x: screen.maxX - 1, y: screen.maxY - 1)))
    }

    /// The extension only puts a window at an edge of the work area, so the window is first as large as it
    /// takes for its corner to end up in the right place, and then gets its size.
    func putPointing(at frame: CGRect, in area: CGRect, resize: @Sendable (CGSize) async throws -> CompositorWindow) async throws {
        let own = try await resize(PointingPlace.size(reaching: frame.origin, in: area))
        _ = try await end(own, at: CGPoint(x: area.maxX - 1, y: area.maxY - 1))
        _ = try await call("KeepAbove", [.uint64(UInt64(clamping: own.id))])
        _ = try await resize(frame.size)
    }

    /// Where the window is once the extension has put it near `point`.
    private func end(_ window: CompositorWindow, at point: CGPoint) async throws -> CGRect {
        _ = try await call("PlaceNear", [.uint64(UInt64(clamping: window.id)), .int32(Int32(bounded: point.x)), .int32(Int32(bounded: point.y))])
        return try await windows().first { $0.id == window.id }?.frame ?? window.frame
    }
}
