import AppKit
import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// Reads an app's menu bar, one menu path at a time.
public enum MenuService {
    /// Why a menu item can't be chosen while it's disabled; when the app isn't frontmost, that apps
    /// often enable commands for their windows only in front, and what works instead.
    static func disabledMessage(_ path: [String], appName: String, frontmost: Bool) -> String {
        let joined = path.joined(separator: " › ")
        guard !frontmost else { return "\(joined) is disabled in \(appName) right now." }
        let reason = "\(joined) is disabled in \(appName) right now. The app isn't frontmost, and apps often enable commands for their windows only while in front: choose it with the app brought forward"
        guard let action = path.last.flatMap(windowAction(for:)) else { return reason + "." }
        return reason + ", or use window \(action), which works without bringing it forward."
    }

    /// The `window` action that does what a menu item titled `title` does, if there is one.
    static func windowAction(for title: String) -> String? {
        switch title.trimmingCharacters(in: .whitespaces).lowercased() {
        case "close window", "close": "close"
        case "minimize", "minimise": "minimize"
        case "enter full screen", "toggle full screen", "full screen": "fullscreen"
        case "exit full screen": "exit-fullscreen"
        default: nil
        }
    }

    public static func menu(_ params: MenuMethod.Params, context: ActionContext = .unattended) async throws -> MenuMethod.Result {
        let app = try await TargetResolver.app(Target(app: params.app))
        try WindowService.requireAccessibility()
        let appElement = AX.application(app.pid)
        AX.setTimeout(appElement, seconds: 1.5)
        if params.extras == true {
            guard !params.path.isEmpty else { return try await MenuExtras.menu(params, app: app, appElement: appElement, context: context) }
            if params.real == true { return try await MenuExtras.menu(params, app: app, appElement: appElement, context: context) }
            let turn = try await context.takeTurn()
            do {
                var result = try await MenuExtras.menu(params, app: app, appElement: appElement, context: context)
                if let notice = turn.notice { result.notices.insert(notice, at: 0) }
                await context.endTurn(turn.token)
                return result
            } catch {
                await context.endTurn(turn.token)
                throw error
            }
        }
        guard let menuBar = AX.element(appElement, "AXMenuBar") else {
            throw RPCError(
                code: RPCErrorCode.failed,
                message: "\(app.name) has no menu bar. If it's a menu bar app, read its menu bar extras instead (menus extras)."
            )
        }
        let menu = place(params.path, in: app)
        try await untilLookedOver(MenuAge.shared.behind(in: menu), from: AX.children(menuBar), in: app, context: context)
        let reading = MenuAge.shared.began(menu)
        let items = try items(at: params.path, from: AX.children(menuBar), in: app.name).map { item($0, depth: max(params.depth, 1)) }
        MenuAge.shared.ended(reading)
        let isInFront = await AppControl.frontmostPID() == app.pid
        return MenuMethod.Result(app: app, items: items, notices: [behindNotice(items, appName: app.name, isInFront: isInFront)].compactMap(\.self))
    }

    /// That items are listed as disabled in an app that isn't in front, which can be the only reason;
    /// nil when none is, or the app is in front.
    static func behindNotice(_ items: [MenuMethod.Item], appName: String, isInFront: Bool) -> Notice? {
        func hasDisabled(_ items: [MenuMethod.Item]) -> Bool { items.contains { (!$0.enabled && !$0.isSeparator) || hasDisabled($0.children) } }
        guard !isInFront, hasDisabled(items) else { return nil }
        return Notice(kind: "disabledBehind", message: "\(appName) isn't in front, so some may be disabled only until menu brings it there.")
    }

    /// What `MenuAge` knows the menu or the item at `path` as.
    static func place(_ path: [String], in app: AppRef) -> MenuAge.Place {
        MenuAge.Place(app: app.pid, path: path.map(normalize))
    }

    private static func state(of item: AXUIElement) -> MenuAge.ItemState {
        MenuAge.ItemState(isEnabled: (AX.attribute(item, "AXEnabled") as? Bool) ?? true, mark: AX.string(item, "AXMenuItemMarkChar"))
    }

    /// Waits until the app has looked over the menu that `chosen` items are in, which shows when one
    /// is no longer as it was then, and at the latest when the app's last look is too old for it.
    private static func untilLookedOver(_ chosen: [MenuAge.Behind], from items: [AXUIElement], in app: AppRef, context: ActionContext) async throws {
        guard let first = chosen.first else { return }
        while ContinuousClock.now < first.until {
            let isAsBefore = chosen.allSatisfy { behind in
                (try? item(at: behind.item.path, from: items, in: app.name)).map(state) == behind.state
            }
            guard isAsBefore else { return MenuAge.shared.refreshed(first.item.menu) }
            try await context.throwIfStopped()
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// The menu item at the end of `path`, enabled and as it is now, not as the app last showed it to
    /// accessibility (see `MenuAge`). One that is missing or disabled is looked for again until the
    /// app has looked its menu over since: since the last action's window was still, and since the app
    /// `cameForward` when it just did.
    static func ready(
        _ path: [String], from items: [AXUIElement], in app: AppRef, cameForward: Bool, context: ActionContext
    ) async throws -> AXUIElement {
        let place = Self.place(path, in: app)
        try await untilLookedOver(MenuAge.shared.behind(in: place.menu).filter { $0.item == place }, from: items, in: app, context: context)
        var isNew = false
        var until = ContinuousClock.now
        func find() async throws -> AXUIElement {
            let reading = MenuAge.shared.began(place.menu)
            isNew = reading.isNew
            let found = Result { () throws -> (AXUIElement, MenuAge.ItemState) in
                let current = try Self.item(at: path, from: items, in: app.name)
                return (current, Self.state(of: current))
            }
            until = MenuAge.shared.ended(reading)
            let (current, itsState) = try found.get()
            MenuAge.shared.found(place, in: itsState)
            guard itsState.isEnabled else {
                let isInFront = await AppControl.frontmostPID() == app.pid
                throw RPCError(code: RPCErrorCode.disabled, message: disabledMessage(path, appName: app.name, frontmost: isInFront))
            }
            return current
        }
        var mayComeForward = cameForward
        return try await Settle.lookingAgain(in: Target(app: String(app.pid)), context: context) {
            var failure: any Error
            do { return try await find() } catch { failure = error }
            guard Settle.canStillCome(failure), !isNew || mayComeForward else { throw failure }
            mayComeForward = false
            let last = until
            repeat {
                try await context.throwIfStopped()
                try? await Task.sleep(for: .milliseconds(20))
                do { return try await find() } catch { failure = error }
            } while ContinuousClock.now < last
            throw failure
        }
    }

    /// Chooses `item`, found at `path`.
    static func choose(_ item: AXUIElement, at path: [String], in app: AppRef) -> AXError {
        let before = state(of: item)
        let error = AX.perform(item, "AXPress")
        MenuAge.shared.chose(place(path, in: app), in: before)
        return error
    }

    /// The items of the menu at `path`, descending from `items` (a menu bar's or an open menu's);
    /// `place` names where they are in errors.
    static func items(at path: [String], from items: [AXUIElement], in place: String) throws -> [AXUIElement] {
        var current = items
        for title in path {
            guard let match = current.first(where: { normalize(AX.string($0, "AXTitle")) == normalize(title) }) else {
                let available = current.compactMap { AX.string($0, "AXTitle") }.joined(separator: ", ")
                throw RPCError(code: RPCErrorCode.notFound, message: "No menu item \"\(title)\" in \(place). Available: \(available)")
            }
            guard let submenu = AX.children(match).first(where: { AX.role($0) == "AXMenu" }) else {
                throw RPCError(code: RPCErrorCode.failed, message: "\"\(title)\" isn't a menu.")
            }
            current = AX.children(submenu)
        }
        return current
    }

    /// The menu item at the end of `path`, descending through submenus from `items` (a menu bar's
    /// or an open menu's); `place` names where they are in errors.
    static func item(at path: [String], from items: [AXUIElement], in place: String) throws -> AXUIElement {
        var current = items
        for (index, title) in path.enumerated() {
            guard let match = current.first(where: { normalize(AX.string($0, "AXTitle")) == normalize(title) }) else {
                let available = current.compactMap { AX.string($0, "AXTitle") }.filter { !$0.isEmpty }.joined(separator: ", ")
                throw RPCError(code: RPCErrorCode.notFound, message: "No menu item “\(title)” in \(place). Available here: \(available)")
            }
            if index == path.count - 1 { return match }
            guard let submenu = AX.children(match).first(where: { AX.role($0) == "AXMenu" }) else {
                throw RPCError(code: RPCErrorCode.failed, message: "“\(title)” has no submenu.")
            }
            current = AX.children(submenu)
        }
        throw RPCError(code: RPCErrorCode.invalidParams, message: "Give the menu path, e.g. File \"Export as PDF…\".")
    }

    static func item(_ element: AXUIElement, depth: Int) -> MenuMethod.Item {
        let title = AX.string(element, "AXTitle") ?? ""
        let submenu = AX.children(element).first { AX.role($0) == "AXMenu" }
        let children = depth > 1 ? (submenu.map { AX.children($0).map { item($0, depth: depth - 1) } } ?? []) : []
        return MenuMethod.Item(
            title: title,
            enabled: (AX.attribute(element, "AXEnabled") as? Bool) ?? true,
            shortcut: shortcut(element),
            mark: AX.string(element, "AXMenuItemMarkChar"),
            isSeparator: title.isEmpty && submenu == nil,
            hasSubmenu: submenu != nil,
            children: children
        )
    }

    static let specialKeys: [Int: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 117: "⌦",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
    ]

    /// Symbols for the private-use and control characters AX reports for special keys.
    static let specialCharacters: [UInt32: String] = [
        0xF700: "↑", 0xF701: "↓", 0xF702: "←", 0xF703: "→", 0xF728: "⌦", 0xF729: "↖", 0xF72B: "↘",
        0xF72C: "⇞", 0xF72D: "⇟", 0x08: "⌫", 0x7F: "⌫", 0x03: "↩", 0x0D: "↩", 0x1B: "⎋", 0x09: "⇥", 0x20: "Space",
    ]

    /// The item's keyboard shortcut, like "⌃⌥⇧⌘K".
    static func shortcut(_ element: AXUIElement) -> String? {
        var key = AX.attribute(element, "AXMenuItemCmdChar").flatMap { ($0 as? String) }.flatMap { raw -> String? in
            guard let scalar = raw.unicodeScalars.first else { return nil }
            if let symbol = specialCharacters[scalar.value] { return symbol }
            if (0xF704...0xF70F).contains(scalar.value) { return "F\(scalar.value - 0xF703)" }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed.uppercased()
        }
        if key == nil, let code = AX.attribute(element, "AXMenuItemCmdVirtualKey") as? Int {
            key = specialKeys[code]
        }
        guard let key else { return nil }
        let modifiers = (AX.attribute(element, "AXMenuItemCmdModifiers") as? Int) ?? 0
        var prefix = ""
        if modifiers & 4 != 0 { prefix += "⌃" }
        if modifiers & 2 != 0 { prefix += "⌥" }
        if modifiers & 1 != 0 { prefix += "⇧" }
        if modifiers & 8 == 0 { prefix += "⌘" }
        return prefix + key
    }

    /// Typographic characters in menu titles and their plain forms, so "Wi-Fi" finds "Wi‑Fi" and
    /// "Don't Save" finds "Don’t Save".
    static let plainForms: [(String, String)] = [
        ("…", "..."), ("\u{2010}", "-"), ("\u{2011}", "-"), ("\u{2018}", "'"), ("\u{2019}", "'"), ("\u{00A0}", " "),
    ]

    static func normalize(_ text: String?) -> String {
        var plain = text ?? ""
        for (typographic, replacement) in plainForms {
            plain = plain.replacingOccurrences(of: typographic, with: replacement)
        }
        return plain.trimmingCharacters(in: .whitespaces).lowercased()
    }
}
