#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessImaging
import HarnessProtocol
import Synchronization

/// A window's pixels as the compositor gave them.
struct WindowPicture: Sendable {
    var png: Data
    /// How many pixels make a point.
    var scale: Double
    /// Whether it shows the window alone, and not what is in front of it on the screen.
    var isAlone = false
    /// How much of the window's left and top the screen's edge cut off, in points.
    var cut = CGPoint.zero
}

/// Leaving password fields and password managers out of pictures and films on Linux.
public enum LinuxSecrets {
    private static let hides = Mutex(true)

    /// Whether they are left out, as the user's settings say.
    public static var isHiding: Bool {
        get { hides.withLock { $0 } }
        set { hides.withLock { $0 = newValue } }
    }

    /// Where a window's password fields show, by their paths; nil for one whose place can't be told.
    typealias Fields = [String: CGRect?]

    /// How much more than a field is blacked out on each side, in points.
    static let spare = 2.0

    /// What is blacked out in a picture of a window for its fields, which are where they were before it
    /// was taken, where they are after, or on their way between the two; nil when that can't be told.
    static func areas(before: Fields, after: Fields) -> [CGRect]? {
        var areas: [CGRect] = []
        for path in Set(before.keys).union(after.keys).sorted() {
            let known = [before[path], after[path]].compactMap(\.self)
            let places = known.compactMap(\.self)
            guard places.count == known.count, let first = places.first else { return nil }
            areas.append(places.dropFirst().reduce(first) { $0.union($1) }.insetBy(dx: -spare, dy: -spare))
        }
        return areas
    }

    /// Whether the app of a window, or the one with `ref`, keeps passwords.
    static func isKept(_ window: CompositorWindow?, ref: AppRef? = nil) -> Bool {
        let app = ref ?? AppRef(name: "", bundleIdentifier: window?.appID, pid: window?.pid ?? 0)
        return Secrets.isKept(by: LinuxAsking.names(of: app, windowID: window?.appID))
    }

    /// The windows a picture of the screen shows in front of `window`, or instead of it when it isn't on
    /// the screen, without Otto's own.
    static func over(_ window: CompositorWindow, in windows: [CompositorWindow]) -> [CompositorWindow] {
        let area = window.outer ?? window.frame
        let own = windows.first { $0.id == window.id && $0.key == window.key }?.stack
        return windows.filter { other in
            guard other.id != window.id || other.key != window.key, other.isShown, !OwnUI.current.owns(other) else { return false }
            guard (other.surface ?? other.outer ?? other.frame).intersects(area) else { return false }
            guard window.isShown, let own, let stack = other.stack else { return true }
            return stack > own
        }
    }

    /// The windows of apps that keep passwords where `window` is on the screen, or was when it has moved
    /// since, that aren't behind it.
    static func keepers(over window: CompositorWindow, in windows: [CompositorWindow]) -> [CompositorWindow] {
        let isThere = windows.contains { $0.id == window.id && $0.key == window.key && $0.frame == window.frame }
        return over(window, in: isThere ? windows : windows.filter { $0.id != window.id || $0.key != window.key }).filter { isKept($0) }
    }

    /// `picture` with `areas`, in the window's points, painted black, or all of it without any.
    static func blackened(_ picture: WindowPicture, _ areas: [CGRect]?) throws -> Data {
        let image = try PNG.decode(picture.png)
        let pixels = CGSize(width: image.width, height: image.height), scale = max(picture.scale, 0.01)
        let shown = CGRect(origin: picture.cut, size: CGSize(width: pixels.width / scale, height: pixels.height / scale))
        return PNG.encode(image.painted(areas.map { Secrets.areas(of: $0, in: shown, pixels: pixels) } ?? [CGRect(origin: .zero, size: pixels)], .black))
    }

    /// What is said of an app that keeps passwords.
    static func notice(kept app: String) -> Notice {
        Notice(kind: "hidden", message: "\(app) keeps passwords, so its picture is black. The user can turn that off in \(HarnessProduct.displayName)'s rules.")
    }

    /// What is said of `fields` password fields and the windows in front that are blacked out; nil for
    /// none.
    static func notice(fields: Int, covers: [String]) -> Notice? {
        let first = fields == 0 ? nil : fields == 1 ? "The password field is blacked out." : "\(fields) password fields are blacked out."
        let names = covers.map { "“\($0)”" }.joined(separator: ", ")
        let second = covers.isEmpty ? nil : "\(names) \(covers.count == 1 ? "is" : "are") in front of the window and \(covers.count == 1 ? "shows" : "show") passwords, so that part is black."
        let said = [first, second].compactMap(\.self)
        return said.isEmpty ? nil : Notice(kind: "hidden", message: said.joined(separator: " "))
    }

    static func untold(_ app: String) -> Notice {
        Notice(
            kind: "hidden",
            message: "Whether the picture of \(app) shows passwords, and where, couldn't be told, so it is black. The user can turn that off in \(HarnessProduct.displayName)'s rules."
        )
    }

    /// The refusal to film an app that keeps passwords, or what is behind its window.
    static func notFilmed(_ app: String, covers: Bool = false) -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: covers
                ? "“\(app)” is in front of the window and keeps passwords, so it isn't filmed. The user can turn that off in \(HarnessProduct.displayName)'s rules."
                : "\(app) keeps passwords, so it isn't filmed. The user can turn that off in \(HarnessProduct.displayName)'s rules."
        )
    }
}

extension LinuxDesktop {
    /// A picture of the window without the passwords in it, and what is said of those.
    static func picture(of place: Place, _ placed: CompositorWindow, by compositor: any Compositor) async throws -> (png: Data, notice: Notice?) {
        guard LinuxSecrets.isHiding else { return (try await compositor.capture(placed).png, nil) }
        if LinuxSecrets.isKept(placed, ref: place.ref) {
            return (try LinuxSecrets.blackened(try await compositor.capture(placed), nil), LinuxSecrets.notice(kept: place.ref.name))
        }
        let before = await secretFields(in: place)
        let picture = try await compositor.capture(placed)
        guard let windows = try? await compositor.windows() else { return (try LinuxSecrets.blackened(picture, nil), LinuxSecrets.untold(place.ref.name)) }
        let now = windows.first { $0.id == placed.id && $0.key == placed.key }
        var fresh = place
        guard let items = try? await ATSPI.items(of: place.app.bus, on: place.connection) else {
            return (try LinuxSecrets.blackened(picture, nil), LinuxSecrets.untold(place.ref.name))
        }
        fresh.items = items
        let after = await secretFields(in: fresh)
        guard let own = LinuxSecrets.areas(before: before, after: after), own.isEmpty || now.map({ $0.frame.size == placed.frame.size }) != false else {
            return (try LinuxSecrets.blackened(picture, nil), LinuxSecrets.untold(place.ref.name))
        }
        var covers: [CompositorWindow] = []
        for window in picture.isAlone ? [] : LinuxSecrets.over(placed, in: windows) where await showsPasswords(window) { covers.append(window) }
        let theirs = covers.map { ($0.surface ?? $0.outer ?? $0.frame).offsetBy(dx: -placed.frame.minX, dy: -placed.frame.minY) }
        guard !own.isEmpty || !theirs.isEmpty else { return (picture.png, nil) }
        return (try LinuxSecrets.blackened(picture, own + theirs), LinuxSecrets.notice(fields: own.count, covers: covers.map(\.title)))
    }

    /// Where the password fields in the window show, without what is scrolled out of view.
    static func secretFields(in place: Place) async -> LinuxSecrets.Fields {
        let shown = place.items.filter { $0.role == ATSPIRoles.password && $0.states.contains(.showing) }
        guard !shown.isEmpty else { return [:] }
        let byPath = Dictionary(place.items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var fields: LinuxSecrets.Fields = [:]
        for field in shown where AppWindows.window(of: field, byPath: byPath).map({ $0.path == place.window.path }) != false {
            guard let frame = await extents(of: field.path, in: place), !LinuxLists.isUntold(frame) else {
                fields[field.path] = .some(nil)
                continue
            }
            let area = frame.intersection(await visibleArea(around: field.path, in: place))
            if !area.isNull, !area.isEmpty { fields[field.path] = area }
        }
        return fields
    }

    /// Whether another app's window is one of an app that keeps passwords, or of one that shows a
    /// password field.
    private static func showsPasswords(_ window: CompositorWindow) async -> Bool {
        if LinuxSecrets.isKept(window) { return true }
        guard let pid = window.pid, let connection = try? await ATSPIBus.shared.connection(),
              let app = try? await ATSPI.apps(on: connection).first(where: { $0.pid == pid }),
              let items = try? await ATSPI.items(of: app.bus, on: connection) else { return false }
        return items.contains { $0.role == ATSPIRoles.password && $0.states.contains(.showing) }
    }
}
