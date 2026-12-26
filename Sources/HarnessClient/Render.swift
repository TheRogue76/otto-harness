import Foundation
import HarnessProtocol

/// Text views of helper results, and the words and quotes a listing uses.
public enum Render {
    /// A window as an indented tree, as the file a failed flow leaves has it.
    public static func snapshot(_ result: SnapshotMethod.Result) -> String {
        var lines = [windowHeader(result.window) + " · \(result.shownCount) shown of \(result.readCount) read in \(result.milliseconds) ms"]
        lines += result.notices.map(notice)
        lines.append(coordinatesNote(result.window))
        tree(result.root, depth: 0, into: &lines)
        return lines.joined(separator: "\n")
    }

    /// What a list of windows says about `window` after its place: `focused`, `minimized`, `sheet
    /// open` and the like.
    static func states(of window: WindowInfo) -> [String] {
        var states: [String] = []
        if window.focused { states.append("focused") }
        if window.main { states.append("main") }
        if window.minimized { states.append("minimized") }
        if window.otherSpace == true {
            states.append("on another Space")
        } else if !window.onScreen && !window.minimized {
            states.append("off screen")
        }
        if window.hasSheet { states.append("sheet open") }
        if let subrole = window.subrole, subrole != "AXStandardWindow" { states.append(shortRole(subrole)) }
        if let holder = window.claimedBy { states.append("in use by \(holder)") }
        return states
    }

    /// How to read the coordinates in a tree.
    static func coordinatesNote(_ window: WindowInfo) -> String {
        if window.android != nil {
            return "Coordinates are the screen's pixels (\(Int(bounded: window.frame.width))x\(Int(bounded: window.frame.height)), top-left 0,0); @x,y is where to tap."
        }
        guard window.simulator != nil else { return "Coordinates are window-relative points; @x,y is where to click." }
        let size = simulatorScreen(window)
        return "Coordinates are the simulator's points (\(Int(bounded: size.width))x\(Int(bounded: size.height)), top-left 0,0); @x,y is where to tap."
    }

    /// The simulator's screen in points, as it's turned now.
    static func simulatorScreen(_ window: WindowInfo) -> Size {
        let portrait = window.simulator?.screen ?? Size(width: window.frame.width, height: window.frame.height)
        let landscape = window.frame.width > window.frame.height
        let long = max(portrait.width, portrait.height)
        let short = min(portrait.width, portrait.height)
        return landscape ? Size(width: long, height: short) : Size(width: short, height: long)
    }

    static func windowHeader(_ window: WindowInfo) -> String {
        if let android = window.android {
            let version = android.androidVersion.map { "Android \($0)" } ?? "Android"
            return "\(android.name) (\(version), \(android.kind)) \(android.serial) · screen \(Int(bounded: window.frame.width))x\(Int(bounded: window.frame.height)) px"
        }
        if let simulator = window.simulator {
            let size = simulatorScreen(window)
            let type = simulator.deviceType.map { "\($0), " } ?? ""
            return "\(simulator.name) (\(type)\(simulator.runtime)) simulator \(simulator.udid) · screen \(Int(bounded: size.width))x\(Int(bounded: size.height)) points"
        }
        var states: [String] = []
        if window.focused { states.append("focused") }
        if window.minimized { states.append("minimized") }
        let state = states.isEmpty ? "" : " · " + states.joined(separator: ", ")
        return "\(window.app.name) (pid \(window.app.pid)) window \(window.id) \"\(window.title)\" \(Int(bounded: window.frame.width))x\(Int(bounded: window.frame.height))\(state)"
    }

    static func notice(_ notice: Notice) -> String {
        "! \(notice.message)"
    }

    static func tree(_ item: UINode, depth: Int, into lines: inout [String]) {
        lines.append(String(repeating: "  ", count: depth) + node(item))
        for child in item.children {
            tree(child, depth: depth + 1, into: &lines)
        }
    }

    /// `e12 button "Save" id=OKButton disabled @412,120`
    public static func node(_ node: UINode) -> String {
        self.node(node, lean: false)
    }

    /// An element's line; `lean` leaves out the click point, the actions, the URL, and the
    /// identifier of an element that has a label, and writes the rest as a line names it.
    static func node(_ node: UINode, lean: Bool) -> String {
        var parts = [node.ref, shortRole(node.subrole.flatMap { subroleNames[$0] } ?? node.role)]
        let whole = node.subrole == "AXOCRText"
        if let label = node.label { parts.append(quote(label, limit: whole ? .max : 80, escaped: lean)) }
        if let value = node.value {
            if toggleRoles.contains(node.role) {
                parts.append(value == "1" ? "on" : value == "0" ? "off" : "value=\(quote(value, limit: 40, escaped: lean))")
            } else if node.label == nil {
                parts.append(quote(value, limit: whole ? .max : 120, escaped: lean))
            } else {
                parts.append("= " + quote(value, limit: whole ? .max : 80, escaped: lean))
            }
        }
        if let identifier = node.identifier, !lean || node.label == nil { parts.append(lean ? identifierWord(identifier) : "id=\(identifier)") }
        if !lean, let url = node.url { parts.append("url=" + (url.count > urlLimit ? String(url.prefix(urlLimit)) + "…" : url)) }
        if node.enabled == false { parts.append("disabled") }
        if node.focused == true { parts.append("focused") }
        if node.selected == true { parts.append("selected") }
        let actions = lean ? [] : node.actions.filter { $0 != "AXPress" }.map(shortAction)
        if !actions.isEmpty { parts.append("actions: " + actions.joined(separator: ", ")) }
        if !lean, let hit = node.hit, node.role != "AXWindow" { parts.append("@\(Int(bounded: hit.x)),\(Int(bounded: hit.y))") }
        if node.omitted > 0 { parts.append("(+\(node.omitted) more)") }
        return parts.joined(separator: " ")
    }

    /// An identifier as a line names it: `#save-button`, in quotes when it holds a space.
    static func identifierWord(_ identifier: String) -> String {
        identifier.contains(where: { $0.isWhitespace || $0 == "\"" }) ? "#" + quote(identifier, limit: .max, escaped: true) : "#" + identifier
    }

    static let toggleRoles: Set<String> = ["AXCheckBox", "AXRadioButton", "AXMenuItemCheckbox"]

    /// Longest URL a node's line shows; `read` and JSON give it whole.
    static let urlLimit = 100

    static let subroleNames: [String: String] = [
        "AXOCRText": "ocr text", "iOSContentGroup": "screen", "AndroidScreen": "screen",
        "AXSwitch": "switch", "AXSearchField": "searchfield", "AXTabButton": "tab",
        "AXSecureTextField": "securefield", "AXToggle": "toggle", "AXDocumentArticle": "article",
    ]

    static let roleNames: [String: String] = [
        "AXStaticText": "text", "AXTextField": "textfield", "AXTextArea": "textarea", "AXCheckBox": "checkbox",
        "AXRadioButton": "radio", "AXPopUpButton": "popup", "AXMenuButton": "menubutton", "AXScrollArea": "scroll",
        "AXGenericElement": "element", "AXSplitGroup": "split", "AXDisclosureTriangle": "disclosure",
        "AXRadioGroup": "radiogroup", "AXTabGroup": "tabs", "AXComboBox": "combobox", "AXValueIndicator": "indicator",
    ]

    /// The roles as a listing prints them, lowercased.
    static let printedRoles = Set((Array(roleNames.values) + Array(subroleNames.values) + [
        "application", "browser", "busyIndicator", "button", "cell", "collectionView", "colorWell", "column", "columnHeader", "dateField",
        "dateTimeArea", "dialog", "dockItem", "drawer", "grid", "group", "growArea", "handle", "heading", "helpTag", "image", "incrementor",
        "layoutArea", "layoutItem", "levelIndicator", "link", "list", "listMarker", "matte", "menu", "menuBar", "menuBarItem", "menuItem",
        "outline", "outlineRow", "page", "popover", "progressIndicator", "relevanceIndicator", "row", "ruler", "rulerMarker", "scrollBar",
        "segmentedControl", "sheet", "slider", "splitter", "stepper", "tab", "table", "timeField", "toolbar", "unknown", "webArea", "window",
    ]).map { $0.lowercased() })

    static func shortRole(_ role: String) -> String {
        if let name = roleNames[role] { return name }
        guard role.hasPrefix("AX") else { return role }
        let bare = role.dropFirst(2)
        return bare.prefix(1).lowercased() + bare.dropFirst()
    }

    static func shortAction(_ action: String) -> String {
        guard action.hasPrefix("AX") else { return action }
        return String(action.dropFirst(2)).lowercased()
    }

    /// The lengths a listing cuts labels and values to.
    static let cuts: Set<Int> = [40, 60, 80, 120]

    /// `text` in double quotes on one line, cut to `limit` characters; `escaped` puts a backslash
    /// before the quotes and backslashes in it, as a line reads them.
    static func quote(_ text: String, limit: Int, escaped: Bool = false) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ⏎ ")
        let clipped = flat.count > limit ? String(flat.prefix(limit)) + "…" : flat
        guard escaped else { return "\"\(clipped)\"" }
        return "\"" + clipped.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

extension Render {
    /// The Android device list, or what an Android action did.
    public static func android(_ result: AndroidMethod.Result) -> String {
        if let devices = result.devices {
            guard !devices.isEmpty else { return "No Android devices or emulators; create an emulator in Android Studio, or connect a phone with USB debugging on." }
            return devices.map { device in
                let version = device.androidVersion.map { ", Android \($0)" } ?? ""
                let serial = device.serial.isEmpty ? "" : "  \(device.serial)"
                return "\(device.isRunning ? "●" : "○") \(device.name)  (\(device.kind)\(version))\(serial)  \(device.state)"
            }.joined(separator: "\n")
        }
        return ([result.performed] + result.notices.map(notice)).joined(separator: "\n")
    }

    /// The simulator list, or what a simulator action did.
    public static func simulator(_ result: SimulatorMethod.Result) -> String {
        var lines: [String] = []
        if let devices = result.devices {
            guard !devices.isEmpty else { return "No simulators are available; create one in Xcode or with `xcrun simctl create`." }
            lines += devices.map { device in
                let type = device.deviceType.map { "\($0), " } ?? ""
                return "\(device.isBooted ? "●" : "○") \(device.name)  (\(type)\(device.runtime))  \(device.udid)  \(device.state)"
            }
            return lines.joined(separator: "\n")
        }
        lines.append(result.performed + (result.pid.map { " (pid \($0))" } ?? ""))
        lines += result.notices.map(notice)
        if let text = result.text { lines.append(text) }
        return lines.joined(separator: "\n")
    }

    /// Whether a result says something happened outside its window's changes: a window of the
    /// app opened or closed, or the keyboard focus moved.
    static func showsOtherChange(_ result: ActionResult) -> Bool {
        result.focus != nil || result.notices.contains { $0.kind == "windowOpened" || $0.kind == "windowClosed" }
    }

    /// `~ k6 text "79" → "797"`, `+ k45 sheet "save"`, `- k12 button "OK"`; `escaped` as `quote` takes it.
    public static func change(_ change: UIChange, escaped: Bool = false) -> String {
        switch change.kind {
        case "added": return "+ " + node(change.node)
        case "removed": return "- " + node(change.node)
        default:
            guard let before = change.before else { return "~ " + node(change.node) }
            var parts: [String] = []
            if before.label != change.node.label {
                parts.append("\(quote(before.label ?? "", limit: 40, escaped: escaped)) → \(quote(change.node.label ?? "", limit: 40, escaped: escaped))")
            }
            if before.value != change.node.value {
                if toggleRoles.contains(change.node.role) {
                    func state(_ value: String?) -> String { value == "1" ? "on" : value == "0" ? "off" : quote(value ?? "", limit: 20, escaped: escaped) }
                    parts.append("\(state(before.value)) → \(state(change.node.value))")
                } else {
                    parts.append("\(quote(before.value ?? "", limit: 60, escaped: escaped)) → \(quote(change.node.value ?? "", limit: 60, escaped: escaped))")
                }
            }
            if before.enabled != change.node.enabled {
                parts.append(change.node.enabled == false ? "now disabled" : "now enabled")
            }
            if before.focused != change.node.focused {
                parts.append(change.node.focused == true ? "now focused" : "lost focus")
            }
            if before.selected != change.node.selected {
                parts.append(change.node.selected == true ? "now selected" : "deselected")
            }
            let role = shortRole(change.node.subrole.flatMap { subroleNames[$0] } ?? change.node.role)
            let name = (change.node.label ?? before.label).map { " \(quote($0, limit: 40, escaped: escaped))" } ?? ""
            let what = parts.contains { $0.contains("→") } ? "" : name
            return "~ \(change.node.ref) \(role)\(what) " + parts.joined(separator: ", ")
        }
    }

    public static func launch(_ result: LaunchMethod.Result) -> String {
        let head = result.alreadyRunning
            ? "\(result.app.name) (pid \(result.app.pid)) was already running"
            : "Launched \(result.app.name) (pid \(result.app.pid)) in \(result.milliseconds) ms"
        let notes = (result.notices ?? []).map(notice)
        if result.windows.isEmpty {
            return ([head + "; no window yet (it may still be starting, or show none until asked)."] + notes).joined(separator: "\n")
        }
        return ([head + "; windows: " + Lines.windows(result.windows)] + notes).joined(separator: "\n")
    }

    /// A Mac build's run: the older copies it quit, then the launch.
    public static func macRun(_ run: AppBuilder.MacRun) -> String {
        let quit = run.replaced.map { "Quit the running copy of \($0.name) (pid \($0.pid))." }
        return (quit + [launch(run.launch)]).joined(separator: "\n")
    }

}

extension Render {
    public static func isHealthy(_ report: DoctorMethod.Result) -> Bool {
        report.helperVersion == HarnessVersion.string
            && report.protocolVersion == HarnessVersion.protocolVersion
            && (report.linux.map { linux in !(linux.permissions ?? []).contains { $0.state == .missing } }
                ?? (report.permissions.accessibility && report.permissions.screenRecording))
            && report.policy?.error == nil
    }

    /// `✓ Policy: 1 blocked, 2 read-only (~/.config/otto/policy.yaml)`, or why it's unusable.
    public static func policy(_ status: DoctorMethod.PolicyStatus) -> String {
        let path = status.path.replacingOccurrences(of: HarnessPaths.homeDirectory, with: "~")
        if let error = status.error {
            return "✗ Policy file can't be read, so agents are refused everything: \(error) (\(path))"
        }
        let background = status.backgroundOnly == true ? "; agents work in the background only (no real mouse or keyboard, no bringing apps forward)" : ""
        guard status.exists else { return "✓ Policy: none, agents may use any app\(background) (\(path))" }
        return "✓ Policy: \(status.blocked.count) blocked, \(status.readOnly.count) read-only\(background) (\(path))"
    }

    /// `20261006-211502-claude-code  Claude Code  14 requests  21:15–21:18  Calculator, TextEdit`
    public static func journalSessions(_ sessions: [JournalSession]) -> String {
        guard !sessions.isEmpty else { return "No journal sessions yet." }
        return sessions.map { session in
            let failures = session.failures > 0 ? ", \(session.failures) failed" : ""
            let apps = session.apps.isEmpty ? "" : "  \(session.apps.joined(separator: ", "))"
            let sameDay = Calendar.current.isDate(session.started, inSameDayAs: session.ended)
            let span = "\(time(session.started))–\(sameDay ? clock(session.ended) : time(session.ended))"
            return "\(session.id)  \(session.agent)  \(session.entries) request\(session.entries == 1 ? "" : "s")\(failures)  \(span)\(apps)"
        }.joined(separator: "\n")
    }

    /// `21:15:02  act press button “7” (k10) in Calculator · AX · 3 changes · 120 ms`
    public static func journalEntry(_ entry: JournalEntry) -> String {
        var what = entry.method
        if let action = entry.action { what += " \(action)" }
        if let afterwards = entry.afterwards {
            let came = [afterwards] + (entry.notices ?? [])
            return "\(time(entry.time, seconds: true))    after it answered, \(what): \(came.joined(separator: ", "))"
        }
        if let element = entry.element {
            what += " \(element.role.dropFirst(2).lowercased())\(element.label.map { " “\($0)”" } ?? "") (\(element.ref))"
        } else if let selector = entry.selector, let described = describe(selector) {
            what += " \(described)"
        }
        if let value = entry.value { what += " “\(value)”" }
        if let length = entry.redactedLength { what += " [\(length) characters, not recorded]" }
        if let app = entry.app { what += " in \(app)" }
        var details: [String] = []
        if let via = entry.via { details.append(via) }
        if let changes = entry.changes { details.append("\(changes) change\(changes == 1 ? "" : "s")") }
        details.append("\(entry.milliseconds) ms" + (entry.waited.map { ", \($0) of them waiting for the window" } ?? ""))
        let line = "\(time(entry.time, seconds: true))  \(what) · \(details.joined(separator: " · "))"
        return entry.error.map { "\(line)\n          ✗ \($0.message)" } ?? line
    }

    static func describe(_ selector: ElementSelector) -> String? {
        if let ref = selector.ref { return ref }
        let parts = [selector.role, selector.text.map { "“\($0)”" }, selector.identifier.map { "id=\($0)" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func time(_ date: Date, seconds: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = seconds ? "HH:mm:ss" : "MMM d HH:mm"
        return formatter.string(from: date)
    }

    static func clipboardLine(_ access: String) -> String {
        switch access {
        case "allow": "✓ Clipboard: \(HarnessProduct.displayName) may read it (for clipboard and paste)"
        case "deny": "! Clipboard: macOS doesn't let \(HarnessProduct.displayName) read it, so clipboard and paste fail; allow it in System Settings › Privacy & Security › Paste from Other Apps"
        default: "- Clipboard: macOS asks you the first time \(HarnessProduct.displayName) reads it (clipboard, paste)"
        }
    }

    /// The user's menu bar settings, with a line of its own when clicks and scrolls always use
    /// the real mouse.
    static func settings(_ settings: DoctorMethod.Settings) -> String {
        func onOff(_ on: Bool) -> String { on ? "on" : "off" }
        let outline = settings.windowOutline ? (settings.outlineReads ? "on (reads too)" : "on (actions only)") : "off"
        let line = "  settings: background clicks \(onOff(settings.backgroundRoute)), window outline \(outline), driving panel \(onOff(settings.drivingPanel))"
        guard !settings.backgroundRoute else { return line }
        return "- Background clicks off: clicks and scrolls always use the real mouse (the user's choice in the menu bar panel's Settings)\n" + line
    }

    /// The Linux part of `doctor`: the session, how pairing asks, the caller, policy and journal.
    static func linuxLines(_ report: DoctorMethod.Result, _ linux: DoctorMethod.LinuxStatus) -> [String] {
        var lines: [String] = []
        let session = [linux.desktop, linux.session].compactMap { $0 }.joined(separator: " on ")
        lines.append("  session: \(session.isEmpty ? "unknown" : session)")
        if let prompt = linux.pairingPrompt {
            lines.append("✓ Pairing asks through \(prompt)")
        } else {
            lines.append("✗ Pairing can't ask: no notification server, so unpaired agents are refused")
        }
        if report.caller.paired {
            lines.append("✓ Caller: \(report.caller.label) (paired)")
        } else {
            lines.append("- Caller: \(report.caller.label) (not paired yet; you'll be asked on first use)")
        }
        lines.append("  chain: \(report.caller.chain.map(\.name).joined(separator: " ← "))")
        if let status = report.policy { lines.append(policy(status)) }
        if let directory = report.journalDirectory { lines.append("  journal: \(directory)") }
        lines += (linux.permissions ?? []).map(permission)
        if report.screenLocked == true {
            lines.append("! The screen is locked: apps take no input until it's unlocked")
        }
        if linux.permissions?.contains(where: { $0.state == .missing }) == true {
            lines.append("  Run `\(cliName) permissions grant` to set up what's missing.")
        }
        if report.caller.stopped {
            lines.append("! The user stopped this agent; it can't act until they resume it.")
        }
        return lines
    }

    /// `✓ Screenshots: GNOME lets the harness take screenshots.`, one line per permission.
    public static func permission(_ item: PermissionsMethod.Item) -> String {
        let mark = switch item.state {
        case .granted, .notNeeded: "✓"
        case .missing: "✗"
        case .unsupported: "-"
        }
        return "\(mark) \(item.name): \(item.detail)"
    }

    /// The CLI's name as the user ran it.
    static var cliName: String { (CommandLine.arguments.first.map { ($0 as NSString).lastPathComponent }) ?? HarnessProduct.commandName }

    public static func doctor(_ report: DoctorMethod.Result, socketPath: String) -> String {
        func line(_ ok: Bool, _ text: String) -> String { "\(ok ? "✓" : "✗") \(text)" }
        let appName = (report.bundlePath as NSString).lastPathComponent
        let versionsMatch = report.helperVersion == HarnessVersion.string
            && report.protocolVersion == HarnessVersion.protocolVersion
        let menuHint = "click the \(HarnessProduct.displayName) icon in the menu bar"
        var lines: [String] = []
        if let linux = report.linux {
            lines.append("\(appName) (pid \(report.helperPID)) on \(linux.distribution ?? "Linux")")
        } else {
            lines.append("\(appName) (pid \(report.helperPID)) on macOS \(report.macOSVersion)")
        }
        lines.append("  socket: \(socketPath)")
        let versions: String = versionsMatch
            ? "Helper and CLI versions match (\(report.helperVersion))"
            : "Helper is \(report.helperVersion), CLI is \(HarnessVersion.string): restart the helper"
        lines.append(line(versionsMatch, versions))
        if let linux = report.linux {
            return (lines + linuxLines(report, linux)).joined(separator: "\n")
        }
        let accessibility: String = report.permissions.accessibility
            ? "Accessibility granted"
            : "Accessibility missing: \(menuHint) > Grant Accessibility…"
        lines.append(line(report.permissions.accessibility, accessibility))
        let screenRecording: String = report.permissions.screenRecording
            ? "Screen Recording granted"
            : "Screen Recording missing: \(menuHint) > Grant Screen Recording…, then Restart Helper"
        lines.append(line(report.permissions.screenRecording, screenRecording))
        if report.screenLocked == true {
            lines.append("! The screen is locked: apps show no windows and take no input until it's unlocked")
        } else if report.secureInputEnabled {
            lines.append("! Secure Input is on (a password field has focus); typing will be blocked until it's off")
        } else {
            lines.append("✓ Secure Input off")
        }
        if report.caller.paired {
            lines.append("✓ Caller: \(report.caller.label) (paired)")
        } else {
            lines.append("- Caller: \(report.caller.label) (not paired yet; you'll be asked on first use)")
        }
        lines.append("  chain: \(report.caller.chain.map(\.name).joined(separator: " ← "))")
        if let status = report.policy { lines.append(policy(status)) }
        if let directory = report.journalDirectory { lines.append("  journal: \(directory)") }
        if let access = report.clipboardAccess { lines.append(clipboardLine(access)) }
        if let current = report.settings { lines.append(settings(current)) }
        if let deviceHub = report.deviceHub {
            lines.append("✓ iOS Simulators: Device Hub \(deviceHub)")
        } else {
            lines.append("- iOS Simulators: Device Hub not found; sim: targets need Xcode 27 or later")
        }
        if report.caller.stopped {
            lines.append("! The user stopped this agent; it can't act until they resume it from the menu bar panel.")
        }
        return lines.joined(separator: "\n")
    }
}
