#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessProtocol

/// `window` on desktop apps: activating, moving, resizing, minimizing, restoring, full-screening
/// and closing a window, through the compositor, as the Mac does through accessibility. Bringing
/// a window forward takes a turn with the input and is refused when the user is typing elsewhere;
/// the harness's own windows are left alone.
extension LinuxDesktop {
    public static func window(_ params: WindowActionMethod.Params, context: ActionContext) async throws -> ActionResult {
        let (compositor, place) = try await placedWindow(params.target, needs: "window \(params.action.rawValue)")
        let placed = place.placed!
        try await claim(place, context: context)
        if params.action == .close || context.isDryRun {
            let what = params.action == .close ? "Close" : params.action.rawValue.capitalized
            try await context.ask(before: AskedStep(.other("\(what) the window “\(place.info.title)” of \(place.ref.name)?"), in: place))
        }
        let name = "window \(place.info.id) “\(place.info.title)”"
        var notices = place.notices
        let performed: String
        var isFrontUnknown = false
        switch params.action {
        case .activate:
            if context.backgroundOnly {
                throw PolicyEnforcer.backgroundOnly("step brings a window to the front, which takes focus from the user")
            }
            let (token, waited) = try await context.takeTurn()
            if let waited { notices.append(waited) }
            do {
                if !placed.visible { try await OwnUI.keyboard.pass { try await compositor.arrange(placed, .restore) } }
                try await bringForward(placed, of: place.ref.name, with: compositor)
                let front = await WindowStanding.watchFront(placed) { try? await compositor.windows() }
                if case .other(let window) = front, let dialog = await dialogInFront(window, of: place, with: compositor) {
                    notices.append(Notice(kind: "dialogInFront", message: "\(place.ref.name)'s \(dialog) has the focus in front of it."))
                } else if case .other(let window) = front {
                    throw RPCError(
                        code: RPCErrorCode.failed,
                        message: "\(place.ref.name) \(name) didn't come to the front; \(WindowStanding.describe(front: window, insteadOf: placed)). A dialog may be holding it back, or the app may not let it come forward."
                    )
                }
                isFrontUnknown = front == .unknown
            } catch {
                await context.endTurn(token, holdingMenuWhile: nil)
                throw error
            }
            await context.endTurn(token, holdingMenuWhile: nil)
            performed = "brought \(place.ref.name) \(name) to the front"
        case .move:
            guard let x = params.x, let y = params.y else {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "move needs an x and a y (global points, top-left).")
            }
            try await compositor.arrange(placed, .move(CGPoint(x: x, y: y)))
            performed = "moved \(name) to (\(Int(bounded: x)), \(Int(bounded: y)))"
        case .resize:
            guard let width = params.width, let height = params.height, width > 0, height > 0 else {
                throw RPCError(code: RPCErrorCode.invalidParams, message: "resize needs a width and a height (points).")
            }
            try await compositor.arrange(placed, .resize(CGSize(width: width, height: height)))
            performed = "resized \(name) to \(Int(bounded: width))x\(Int(bounded: height))"
        case .minimize:
            try await compositor.arrange(placed, .minimize)
            performed = "minimized \(name)"
        case .restore:
            try await OwnUI.keyboard.pass { try await compositor.arrange(placed, .restore) }
            performed = "restored \(name)"
        case .fullscreen, .exitFullscreen:
            let on = params.action == .fullscreen
            try await OwnUI.keyboard.pass { try await compositor.arrange(placed, .fullscreen(on)) }
            performed = on ? "made \(name) full screen" : "took \(name) out of full screen"
        case .close:
            try await compositor.arrange(placed, .close)
            performed = "closed \(name)"
        }
        if [.move, .resize].contains(params.action), compositor is SwayCompositor {
            notices.append(Notice(kind: "floated", message: "Sway only moves and resizes floating windows, so the window floats now if it was tiled."))
        }
        if params.action == .minimize, compositor is SwayCompositor {
            notices.append(Notice(kind: "scratchpad", message: "Sway has no minimizing, so the window went to its scratchpad; window restore brings it back."))
        }
        let acted = ContinuousClock.now
        context.early?.wait.begin(in: place.ref, window: params.action == .close ? nil : place.info.id)
        /// The window as it is now, and what that says of the action.
        func outcome() async -> ActionResult {
            let standing = await WindowStanding.look(for: placed) {
                try? await compositor.windows()
            } isListed: {
                await isListed(place)
            }
            let now = standing.window.map { info(place.info, placedAs: $0) }
            let isStillOpen = params.action == .close && now != nil
            let asking = Notice(kind: "stillOpen", message: "The window is still open; it may be asking to save changes. look shows it.")
            let judged = standing == .unknown || isFrontUnknown
                ? WindowStanding.unknownEffect(compositor: compositor.name)
                : ActionEffect.window(params, before: place.info, now: now, fullScreen: standing.window?.fullscreen)
            return ActionResult(
                app: place.ref, window: now ?? place.info, element: nil,
                performed: params.action == .close ? ActionEffect.closed(name, stillOpen: isStillOpen || standing == .unknown) : performed,
                via: compositor.name, notices: notices + (isStillOpen ? [asking] : []),
                effect: judged.effect, suggestion: judged.suggestion
            )
        }
        var result = await outcome()
        while result.effect != "confirmed", ContinuousClock.now - acted < .milliseconds(300) {
            try? await Task.sleep(for: .milliseconds(30))
            result = await outcome()
        }
        guard let early = context.early else { return result }
        var answer = result
        if answer.effect == "noChange" {
            (answer.effect, answer.suggestion) = (nil, nil)
            ActionEffect.judgeEarly(&answer)
        }
        early.reply(answer)
        let target = Target(app: String(place.ref.pid), window: params.action == .close ? nil : place.info.id)
        _ = await untilStill(target, limit: SettlePace.limit, wait: early.wait, aborted: context.shouldAbort)
        early.wait.markSettled()
        var settled = await outcome()
        if params.action == .close, await hasNoWindows(place), let quit = await quit(of: place.ref, wait: early.wait) { settled.notices.append(quit) }
        return settled
    }

    /// Whether the place's app shows no window any more, or can't be asked.
    private static func hasNoWindows(_ place: Place) async -> Bool {
        guard let items = try? await ATSPI.items(of: place.app.bus, on: place.connection) else { return true }
        return AppWindows(items: items, bus: place.app.bus).windows.isEmpty
    }

    /// The title of the app's own dialog that `front`, the focused window, is, read from its tree now.
    static func dialogInFront(_ front: CompositorWindow?, of place: Place, with compositor: any Compositor) async -> String? {
        guard let front, let placed = place.placed, let items = try? await ATSPI.items(of: place.app.bus, on: place.connection),
              let listed = try? await compositor.windows() else { return nil }
        return WindowStanding.dialog(front, insteadOf: placed, at: place.window.path, in: items, listed: listed)
    }

    /// Whether the place's app still lists its window as open.
    static func isListed(_ place: Place) async -> Bool {
        guard let items = try? await ATSPI.items(of: place.app.bus, on: place.connection) else { return false }
        return AppWindows(items: items, bus: place.app.bus).windows.contains { $0.id == place.info.id }
    }

    /// A window's info with where the compositor shows it now.
    static func info(_ info: WindowInfo, placedAs placed: CompositorWindow) -> WindowInfo {
        var info = info
        info.frame = Rect(x: placed.frame.minX, y: placed.frame.minY, width: placed.frame.width, height: placed.frame.height)
        info.onScreen = placed.visible
        info.minimized = placed.minimized
        info.focused = placed.focused && !placed.minimized
        info.main = info.focused
        return info
    }
}
