import Foundation
@testable import HarnessClient
@testable import HarnessCore
import HarnessProtocol
import Synchronization
import Testing

/// The requests the stand-in helper took, by method name, with their params.
final class Requests: Sendable {
    private let taken = Mutex<[(String, JSONValue)]>([])

    func record<P: Encodable>(_ method: String, _ params: P) {
        guard let value = try? JSONValue(encoding: params) else { return }
        taken.withLock { $0.append((method, value)) }
    }

    var methods: [String] { taken.withLock { $0.map(\.0) } }

    func params<M: RPCMethod>(_ method: M.Type) -> [M.Params] {
        taken.withLock { $0 }.filter { $0.0 == M.name }.compactMap { try? $0.1.decode(as: M.Params.self) }
    }
}

private struct OpenGate: PairingGate {
    func isPaired(_ caller: CallerIdentity) async -> Bool { true }
    func requestApproval(for caller: CallerIdentity) async -> Bool { true }
}

/// A gate that pairs no one.
struct ClosedGate: PairingGate {
    func isPaired(_ caller: CallerIdentity) async -> Bool { false }
    func requestApproval(for caller: CallerIdentity) async -> Bool { false }
}

private let app = AppRef(name: "Fixture", bundleIdentifier: nil, pid: 1)
private let window = WindowInfo(
    id: 7, app: app, title: "Fixture", frame: Rect(x: 0, y: 0, width: 400, height: 300), onScreen: true, minimized: false,
    focused: true, main: true, subrole: nil, hasSheet: false
)

private func result(effect: String? = "confirmed", changes: [UIChange] = []) -> ActionResult {
    ActionResult(app: app, window: nil, element: nil, performed: "acted", via: "test", changes: changes, effect: effect)
}

private func change(_ label: String) -> UIChange {
    UIChange(kind: "changed", node: UINode(ref: "k1", role: "AXStaticText", label: label), before: UINode(ref: "k1", role: "AXStaticText", label: "0"))
}

private let editorFocus = FocusMove(element: UINode(ref: "e122", role: "AXTextField", value: "notes.txt"), selectedText: "notes")

/// What an action does, by the ref it names: `e1` replies early with a change, sends another and
/// ends; `s1` replies early, sends `late` after 300 ms (or `cut` when cut), then watches for 20 s
/// unless hurried; `w1` does the same but watches for only 500 ms, sending `watched` (or `hurried`)
/// after; `h1` replies early and waits 20 s unless cut; `n1` replies early and ends with
/// no change seen; `m1` replies early with the focus in an editor; `m2` replies early, sends only
/// the focus and ends with no change seen; `x1` fails; `x2` matches nothing; `q1714` is from before
/// the helper restarted; `z1` takes 3 s to answer; `u1` replies early and sends its change only
/// when hurried or cut; anything else answers once.
private func act(_ ref: String?, reply: EarlyReply?) async throws -> ActionResult {
    switch ref {
    case "e1":
        reply?.reply(result(changes: [change("1")]))
        try await Task.sleep(for: .milliseconds(50))
        reply?.send([change("2")])
        try await Task.sleep(for: .milliseconds(50))
    case "s1":
        reply?.reply(result())
        await reply?.wait.sleep(for: .milliseconds(300))
        reply?.send([change(reply?.wait.isCut == true ? "cut" : "late")])
        await reply?.wait.sleep(for: .seconds(20), wakingWhenHurried: true)
    case "w1":
        reply?.reply(result())
        await reply?.wait.sleep(for: .milliseconds(300))
        reply?.send([change(reply?.wait.isCut == true ? "cut" : "late")])
        await reply?.wait.sleep(for: .milliseconds(500), wakingWhenHurried: true)
        reply?.send([change(reply?.wait.isHurried == true ? "hurried" : "watched")])
    case "h1":
        reply?.reply(result())
        await reply?.wait.sleep(for: .seconds(20))
        reply?.send([change(reply?.wait.isCut == true ? "cut" : "slept")])
    case "n1":
        reply?.reply(result())
        return result(effect: "noChange")
    case "m1":
        var moved = result()
        moved.focus = editorFocus
        reply?.reply(moved)
    case "m2":
        reply?.reply(result())
        try await Task.sleep(for: .milliseconds(50))
        reply?.send([], focus: editorFocus)
        try await Task.sleep(for: .milliseconds(50))
        return result(effect: "noChange")
    case "x1":
        throw RPCError(code: RPCErrorCode.notFound, message: "No element x1.\nTake a new listing.")
    case "x2":
        throw RPCError(code: RPCErrorCode.notFound, message: "Nothing matches “x2”. \(SelectorAdvice.nothingMatches)")
    case "q1714":
        throw RPCError(code: RPCErrorCode.notFound, message: RefAdvice.stale("q1714", of: "Fixture"))
    case "u1":
        reply?.reply(result())
        await reply?.wait.sleep(for: .seconds(20), wakingWhenHurried: true)
        if reply?.wait.isHurried == true || reply?.wait.isCut == true { reply?.send([change("hurried")]) }
    case "z1":
        try await Task.sleep(for: .seconds(3))
    default:
        break
    }
    return result()
}

/// A 1 by 1 PNG, as base64.
let tinyPNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="

/// The picture the stand-in helper gives: of `e9`, at half a pixel per point from the window's
/// point 10,20 with a note that it was scaled; of `x9`, a failure; of anything else, at one pixel
/// per point.
private func screenshot(_ element: String?) throws -> ScreenshotMethod.Result {
    if element == "x9" { throw RPCError(code: RPCErrorCode.failed, message: "x9 isn't visible in the window, so there's nothing to crop to.") }
    guard element == "e9" else {
        return ScreenshotMethod.Result(window: window, pngBase64: tinyPNG, width: 400, height: 300, scale: 1, crop: nil, labeledRefs: [], notices: [])
    }
    let scaled = Notice(kind: "scaled", message: "The window is larger than max_size.")
    return ScreenshotMethod.Result(
        window: window, pngBase64: tinyPNG, width: 50, height: 40, scale: 0.5, crop: Rect(x: 10, y: 20, width: 100, height: 80),
        labeledRefs: [], notices: [scaled]
    )
}

/// A stand-in helper on a socket of its own, recording the requests it takes in `requests`:
/// hello, apps, windows, snapshot, act, menu-select, pointer,
/// screenshot, read, wait and launch; `connected` is given each connection's descriptor. The apps
/// `Gone` and `Broken` aren't running: `Gone` starts on `launch`, `Broken` fails to; `Empty` runs
/// with no window and opens one on `launch`, `Closed` runs with none and opens none. Every app has
/// one window but `Notes`, which has two, and `Many`, which has twelve. `find` sees buttons
/// labelled "Tab" and "New Tab" in `Tabs`, "New Tab" in `Browser`, none elsewhere, and fails in
/// `Unsearchable`. `registerMore` adds the rest: what lists, tabs, menus, windows, the clipboard,
/// recording and devices answer.
func standIn(
    _ requests: Requests, gate: any PairingGate = OpenGate(), connected: @escaping @Sendable (Int32) -> Void = { _ in }
) throws -> SocketServer {
    try startServer(requests, gate: gate, connected: connected)
}

/// The stand-in's window with another id and title.
private func titled(_ id: UInt32, _ title: String) -> WindowInfo {
    var other = window
    other.id = id
    other.title = title
    return other
}

/// Throws the Linux helper's error for an app that isn't running when `app` is `Broken`, or `Gone`
/// before it was launched.
private func notRunning(_ app: String?, _ requests: Requests) throws {
    guard app == "Broken" || app?.contains("/") == true || app == "Path" || (app == "Gone" && !requests.methods.contains(LaunchMethod.name)) else { return }
    throw RPCError(code: RPCErrorCode.notFound, message: "No app matching “\(app ?? "")” has an accessibility tree. Apps that do: Fixture.")
}

/// What a read of the stand-in's lists gives: `table` a table read whole, `long` one of whose 3
/// rows two were read, `hidden` one out of view until it is scrolled to, `feed` a list that shows only part of itself, `plain` one whose items show as text;
/// `k9` a button its ref still reaches though it left the window, `k8` a text in
/// window 8, `k7` one that left, `k6` one gone from a device's screen, `locked` a list that may not be
/// scrolled; nil for anything else.
private func longList(_ params: ReadMethod.Params) throws -> ReadMethod.Result? {
    func result(_ ref: String, _ role: String, table: ReadMethod.Table? = nil, notices: [Notice] = []) -> ReadMethod.Result {
        ReadMethod.Result(app: app, window: window, element: UINode(ref: ref, role: role), text: "part", links: [], table: table, notices: notices)
    }
    if params.element?.ref == "k9" {
        return ReadMethod.Result(app: app, window: window, element: UINode(ref: "k9", role: "AXButton", label: "Closed"), text: nil, links: [], notices: [])
    }
    if params.element?.ref == "k8" || params.element?.ref == "k7" {
        var place = window
        if params.element?.ref == "k8" { place = titled(8, "Other") }
        let node = UINode(ref: params.element?.ref ?? "", role: "AXStaticText", value: "Loose text")
        return ReadMethod.Result(app: app, window: place, element: node, text: nil, links: [], notices: [])
    }
    if params.element?.ref == "k6" { throw RPCError(code: RPCErrorCode.failed, message: RefAdvice.offScreen("k6", of: "Pixel")) }
    switch params.element?.identifier {
    case "locked": return result("l3", "AXScrollArea", notices: [Notice(kind: "partialList", message: "Partial; `collect` scrolls it.")])
    case "plain": return result("l2", "AXList")
    case "hidden": return result("l5", "AXList")
    case "table": return result("t1", "AXTable", table: .init(columns: ["Key"], rows: [["a"], ["b"]], first: 0, total: 2))
    case "long": return result("t2", "AXTable", table: .init(columns: ["Key"], rows: [["a"], ["b"]], first: 0, total: 3))
    case "feed": return result("s1", "AXScrollArea", notices: [Notice(kind: "partialList", message: "Partial; `collect` scrolls it.")])
    default: return nil
    }
}

/// What the stand-in finds for the newer lines: `k8`, a text in window 8 only; the 3 rows of a
/// sidebar and the 2 articles of the page in the app `Web`; the text area `e5`; and the text `Drawn` in the pixels. Nil
/// for anything else.
private func specialMatches(_ params: FindMethod.Params) -> [FindMethod.Match]? {
    if params.text == "#general" { return [FindMethod.Match(node: UINode(ref: "c1", role: "AXLink", label: "#general"), path: [])] }
    if params.identifier == "save" { return [FindMethod.Match(node: UINode(ref: "c2", role: "AXButton", label: "Save"), path: [])] }
    if params.ocr == true {
        guard params.text == "Drawn" else { return [] }
        return [FindMethod.Match(node: UINode(ref: "o1", role: "AXStaticText", label: "Drawn", value: "Drawn here", hit: Point(x: 211, y: 101)), path: [])]
    }
    if params.text == "Loose text" {
        return params.target.window == 8 ? [FindMethod.Match(node: UINode(ref: "k8", role: "AXStaticText", value: "Loose text"), path: [])] : []
    }
    if params.role == "AXTextArea" { return [FindMethod.Match(node: UINode(ref: "e5", role: "AXTextArea"), path: [])] }
    guard params.target.app == "Web", let role = params.role else { return nil }
    let place = role == "row" ? "outline \"Sidebar\"" : "webarea \"Page\""
    return (1...(role == "row" ? 3 : 2)).map { FindMethod.Match(node: UINode(ref: "w\($0)", role: "AXGroup"), path: [place]) }
}

/// What is inside the stand-in's lists `s1` and `l2`, and inside its tabs `t8` and `t9`; nil for anything else.
private func insides(_ ref: String?, of app: String) -> UINode? {
    switch ref {
    case "l3":
        UINode(ref: "l3", role: "AXScrollArea", children: [UINode(ref: "l4", role: "AXList", children: [UINode(ref: "i1", role: "AXGroup")])])
    case "e5" where app == "Web":
        UINode(ref: "e5", role: "AXWebArea", children: [UINode(ref: "a1", role: "AXGroup", subrole: "AXDocumentArticle", label: "One")])
    case "l5":
        UINode(ref: "l5", role: "AXList", children: [UINode(ref: "i5", role: "AXStaticText", label: "Apple")])
    case "l2":
        UINode(ref: "l2", role: "AXList", children: ["Apple", "Pear"].map { UINode(ref: $0, role: "AXStaticText", label: $0) })
    case "s1":
        UINode(ref: "s1", role: "AXScrollArea", children: [
            UINode(ref: "l1", role: "AXList", children: ["i1", "i2"].map { UINode(ref: $0, role: "AXGroup", label: $0) }),
        ])
    case "t8":
        UINode(ref: "t8", role: "AXRadioButton", subrole: "AXTabButton", label: "Inbox", children: [UINode(ref: "b8", role: "AXButton", label: "Close")])
    case "t9":
        UINode(ref: "t9", role: "AXRadioButton", subrole: "AXTabButton", label: "Other", children: [UINode(ref: "b9", role: "AXButton", label: "Mute")])
    default:
        nil
    }
}

/// Registers the methods only the newer lines use. `collect` gives two items at a time, five in
/// all.
private func registerMore(_ router: Router, _ requests: Requests) {
    router.register(CollectMethod.self) { params, _ in
        requests.record(CollectMethod.name, params)
        if params.within == "l4" { throw RPCError(code: RPCErrorCode.blockedByPolicy, message: "Fixture is read-only.") }
        if params.within == "l5" {
            return CollectMethod.Result(
                app: app, window: window, items: [.init(ref: "r1", text: "Apple", links: [])], stopped: "end", started: "top", notices: []
            )
        }
        if params.within == "l2" {
            guard params.item.role == "AXStaticText" else { throw RPCError(code: RPCErrorCode.notFound, message: "Nothing in the list matches.") }
            return CollectMethod.Result(app: app, window: window, items: [.init(ref: "r1", text: "Apple", links: [])], stopped: "end", notices: [])
        }
        let given = (requests.params(CollectMethod.self).count - 1) * 2
        let items = (given + 1...given + 2).prefix { $0 <= 5 }.prefix(params.max).map { CollectMethod.Item(ref: "r\($0)", text: "Item \($0)", links: []) }
        return CollectMethod.Result(app: app, window: window, items: Array(items), stopped: given + 2 >= 5 ? "end" : "max", columns: nil, notices: [])
    }
    router.register(TabsMethod.self) { params, _ in
        requests.record(TabsMethod.name, params)
        let tabs = [("t8", "Inbox"), ("t9", "Other")].filter { params.target.app != "Single" || $0.0 == "t9" }.map { UINode(ref: $0.0, role: "AXRadioButton", subrole: "AXTabButton", label: $0.1, selected: $0.0 == "t9") }
        return TabsMethod.Result(window: window, tabs: tabs, url: "https://example.com")
    }
    router.register(NavigateMethod.self) { params, _ in
        requests.record(NavigateMethod.name, params)
        guard params.target.app == "Fixture" else { throw NavigateMethod.unsupported(params.target.app) }
        var result = result()
        let state: LoadedPage.State = params.url.contains("slow") ? .loading : params.url.contains("zip") ? (params.newTab == true ? .closed : .stayed) : .loaded
        let url = state == .stayed ? "https://example.com/list" : params.url.replacingOccurrences(of: "old", with: "new")
        result.page = LoadedPage(state: state, asked: params.url, url: url, title: state == .loaded ? "The “page”" : nil, isNewTab: params.newTab == true && state != .closed)
        return result
    }
    router.register(CloseTabMethod.self) { params, _ in
        requests.record(CloseTabMethod.name, params)
        var result = result()
        result.element = UINode(ref: params.tab, role: "AXRadioButton", subrole: "AXTabButton", label: "Other")
        result.notices = [Notice(kind: "tabShows", message: "“Inbox” shows now.")]
        return result
    }
    router.register(MenuMethod.self) { params, _ in
        requests.record(MenuMethod.name, params)
        let item = MenuMethod.Item(title: "New", enabled: true, shortcut: "⌘N", mark: nil, isSeparator: false, hasSubmenu: false, children: [])
        return MenuMethod.Result(app: app, items: [item])
    }
    router.register(WindowActionMethod.self) { params, _ in
        requests.record(WindowActionMethod.name, params)
        return result()
    }
    router.register(QuitMethod.self) { params, _ in
        requests.record(QuitMethod.name, params)
        return QuitMethod.Result(app: app, quit: params.force, message: params.force ? "Fixture quit." : "Fixture is still running; it may be asking to save changes. look shows what it asks; quit force kills it, and unsaved work is lost.")
    }
    router.register(ClipboardMethod.self) { params, _ in
        requests.record(ClipboardMethod.name, params)
        return ClipboardMethod.Result(types: ["public.utf8-plain-text"], text: "copied", concealed: false, items: 1)
    }
    router.register(RecordStartMethod.self) { params, _ in
        requests.record(RecordStartMethod.name, params)
        return RecordStartMethod.Result(id: "rec-1", path: params.path, app: app)
    }
    router.register(RecordStopMethod.self) { params, _ in
        requests.record(RecordStopMethod.name, params)
        return RecordStopMethod.Result(recordings: [.init(id: "rec-1", path: "/tmp/a.mov", seconds: 2, bytes: 10)])
    }
    router.register(SimulatorMethod.self) { params, _ in
        requests.record(SimulatorMethod.name, params)
        return SimulatorMethod.Result(performed: "\(params.action.rawValue) done", text: "one\ntwo")
    }
    router.register(AndroidMethod.self) { params, _ in
        requests.record(AndroidMethod.name, params)
        throw RPCError(code: RPCErrorCode.failed, message: "adb isn't installed.")
    }
}

/// What the stand-in helper answers a listing of these apps with, as when it isn't ready to work.
private let refusals = [
    "Unpermitted": RPCError(code: RPCErrorCode.permissionMissing, message: "Otto doesn't have Accessibility permission. Ask the user to run `otto doctor` and grant what it says is missing."),
    "Unshared": RPCError(code: RPCErrorCode.permissionMissing, message: "KDE didn't allow remote control. Run `otto permissions grant input` and allow it."),
    "Stopped": RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped Test Agent. Ask them to resume it before trying again."),
]

private func startServer(
    _ requests: Requests, gate: any PairingGate = OpenGate(), connected: @escaping @Sendable (Int32) -> Void = { _ in }
) throws -> SocketServer {
    let windows = SettlingWindows()
    let router = Router(gate: gate, settling: windows)
    router.register(HelloMethod.self) { params, context in
        requests.record(HelloMethod.name, params)
        let caller = CallerInfo(
            displayName: context.caller.displayName, identityKey: context.caller.key, paired: true, chain: []
        )
        return HelloMethod.Result(helperVersion: HarnessVersion.string, protocolVersion: HarnessVersion.protocolVersion, bundleIdentifier: "test", caller: caller)
    }
    router.register(AppsMethod.self) { params, _ in
        requests.record(AppsMethod.name, params)
        return AppsMethod.Result(apps: [
            AppsMethod.App(name: "Fixture", bundleIdentifier: nil, pid: 1, active: true, hidden: false, activationPolicy: "regular", windowCount: 1),
            AppsMethod.App(name: "Idle", bundleIdentifier: nil, pid: 2, active: false, hidden: false, activationPolicy: "regular", windowCount: 0),
        ])
    }
    router.register(WindowsMethod.self) { params, _ in
        requests.record(WindowsMethod.name, params)
        try notRunning(params.app, requests)
        switch params.app {
        case "Empty", "Closed", "Windowless":
            return WindowsMethod.Result(windows: [])
        case "Moving":
            let isFirst = requests.params(WindowsMethod.self).count { $0.app == "Moving" } == 1
            return WindowsMethod.Result(windows: [titled(isFirst ? 11 : 12, "Report"), titled(isFirst ? 12 : 11, "Other")])
        case "Huge":
            return WindowsMethod.Result(windows: [titled(4_141_263_551, "Huge")])
        case "Resized":
            var resized = window
            resized.frame.width = 500
            return WindowsMethod.Result(windows: [resized])
        case nil, "Notes":
            return WindowsMethod.Result(windows: [window, titled(8, "Other")])
        case "Many":
            return WindowsMethod.Result(windows: [window] + (1...11).map { titled(UInt32(10 + $0), "Window number \($0) with a long title to cut") })
        default:
            return WindowsMethod.Result(windows: [window])
        }
    }
    router.register(LaunchMethod.self) { params, _ in
        requests.record(LaunchMethod.name, params)
        if params.app == "Sluggish" { try await Task.sleep(for: .seconds(3)) }
        if params.app == "Broken" { throw RPCError(code: RPCErrorCode.failed, message: "Couldn't start Broken.") }
        if params.app == "Closed" { return LaunchMethod.Result(app: app, windows: [], alreadyRunning: true, milliseconds: 5) }
        if params.app == "Windowless" {
            return LaunchMethod.Result(app: app, windows: params.openWindow == true ? [titled(9, "Untitled")] : [], alreadyRunning: true, milliseconds: 5)
        }
        let isRunning = params == LaunchMethod.Params(app: "Fixture", openWindow: true)
        return LaunchMethod.Result(app: app, windows: [window], alreadyRunning: isRunning, milliseconds: 5)
    }
    router.register(SnapshotMethod.self) { params, _ in
        requests.record(SnapshotMethod.name, params)
        try notRunning(params.target.app, requests)
        if let refusal = refusals[params.target.app] { throw refusal }
        let isHidden = params.root == "l5" && !requests.params(ActMethod.self).contains { $0.action == .scrollTo }
        if let inside = isHidden ? UINode(ref: "l5", role: "AXList") : insides(params.root, of: params.target.app) {
            return SnapshotMethod.Result(window: window, root: inside, notices: [], shownCount: 1, readCount: 1, milliseconds: 1)
        }
        if params.target.app == "Closed" {
            throw RPCError(code: RPCErrorCode.failed, message: "Closed has no windows. It may be closed, or a menu bar app.")
        }
        let root = UINode(ref: "e0", role: "AXWindow", label: "Fixture", children: [
            UINode(ref: "e2", role: "AXGroup", children: [UINode(ref: "e3", role: "AXButton", label: "Add", hit: Point(x: 5, y: 5))]),
        ])
        return SnapshotMethod.Result(window: window, root: root, notices: [], shownCount: 3, readCount: 3, milliseconds: 1)
    }
    router.register(ActMethod.self) { params, context in
        requests.record(ActMethod.name, params)
        return try await EarlyReply.run(context: context, in: windows) { reply in try await act(params.element?.ref, reply: reply) }
    }
    router.register(MenuSelectMethod.self) { params, context in
        requests.record(MenuSelectMethod.name, params)
        return try await EarlyReply.run(context: context, in: windows) { reply in
            reply?.reply(result())
            return result()
        }
    }
    router.register(PointerMethod.self) { params, context in
        requests.record(PointerMethod.name, params)
        return try await EarlyReply.run(context: context, in: windows) { reply in
            reply?.reply(result())
            return result()
        }
    }
    router.register(ScreenshotMethod.self) { params, _ in
        requests.record(ScreenshotMethod.name, params)
        try notRunning(params.target.app, requests)
        return try screenshot(params.element)
    }
    router.register(FindMethod.self) { params, _ in
        requests.record(FindMethod.name, params)
        if params.target.app == "Unsearchable" { throw RPCError(code: RPCErrorCode.failed, message: "The window can't be searched.") }
        if params.role == "switch" || params.identifier == "wifi" {
            let count = requests.params(FindMethod.self).count
            let node = UINode(ref: "e4", role: "AXCheckBox", subrole: "AXSwitch", label: "Wi-Fi", value: count > 1 ? "1" : "0", hit: Point(x: 1, y: 1))
            return FindMethod.Result(window: window, matches: [FindMethod.Match(node: node, path: [])], notices: [])
        }
        if let special = specialMatches(params) { return FindMethod.Result(window: window, matches: special, notices: []) }
        let labels = ["Tabs": ["Tab", "New Tab"], "Browser": ["New Tab"]][params.target.app] ?? []
        let matches = labels.filter { label in
            params.exact ? label.lowercased() == params.text?.lowercased() : label.lowercased().contains(params.text?.lowercased() ?? "")
        }
        return FindMethod.Result(
            window: window, matches: matches.prefix(params.limit).map { FindMethod.Match(node: UINode(ref: "e4", role: "AXButton", label: $0), path: []) },
            notices: []
        )
    }
    router.register(ReadMethod.self) { params, _ in
        requests.record(ReadMethod.name, params)
        if let list = try longList(params) { return list }
        switch params.element?.text {
        case "Many":
            throw RPCError(code: RPCErrorCode.ambiguous, message: "2 elements match “Many”: e3; e9. \(SelectorAdvice.severalMatch)")
        case "Nope":
            throw RPCError(code: RPCErrorCode.notFound, message: "Nothing matches “Nope”. \(SelectorAdvice.nothingMatches)")
        case "Canvas":
            return ReadMethod.Result(app: app, window: window, element: UINode(ref: "e9", role: "AXGroup", label: "Canvas"), text: nil, links: [], notices: [])
        default:
            break
        }
        return ReadMethod.Result(app: app, window: window, element: UINode(ref: "e5", role: "AXTextArea"), text: "Body\ntext", links: [], notices: [])
    }
    router.register(WaitMethod.self) { params, _ in
        requests.record(WaitMethod.name, params)
        if params.element.ocr == true {
            guard params.element.text == "Total" else {
                return WaitMethod.Result(satisfied: false, node: nil, window: window, milliseconds: 2_000, lastRead: ["Name", "Sum 42"])
            }
            let node = UINode(ref: "o1", role: "OCRText", label: "Total", value: "Total 42", hit: Point(x: 111, y: 61))
            return WaitMethod.Result(satisfied: true, node: node, window: window, milliseconds: 300)
        }
        if params.element.isEmpty {
            return WaitMethod.Result(satisfied: params.target.app != "Restless", node: nil, window: window, milliseconds: 300)
        }
        if params.element.text == "Slow" {
            try await Task.sleep(for: .seconds(3))
            return WaitMethod.Result(satisfied: true, node: UINode(ref: "e8", role: "AXStaticText", label: "Slow"), window: nil, milliseconds: 3_000)
        }
        guard params.element.text == "Saved" else { return WaitMethod.Result(satisfied: false, node: nil, window: nil, milliseconds: 10_000) }
        return WaitMethod.Result(satisfied: true, node: UINode(ref: "e8", role: "AXStaticText", label: "Saved"), window: nil, milliseconds: 40)
    }
    registerMore(router, requests)
    let server = SocketServer(path: "/tmp/mh-ls-\(UUID().uuidString.prefix(8)).sock", router: router) { descriptor in
        connected(descriptor)
        return CallerIdentity(displayName: "Test Agent", key: "test|unsigned|test", chain: [])
    }
    try server.start()
    return server
}

/// What a session wrote, whether the last call's lines succeeded, how many pictures it gave, and
/// how many seconds it took.
private struct Run {
    var lines: [String] = []
    var succeeded = true
    var pictures = 0
    var seconds = 0.0
}

/// Runs `calls`, each a list of lines given together, through one session on a stand-in helper,
/// then waits for the last action's last line.
private func session(calls: [[String]], _ requests: Requests = Requests(), patience: TimeInterval? = nil) async throws -> Run {
    let server = try startServer(requests)
    defer { server.stop() }
    let path = server.path
    return try await withCheckedThrowingContinuation { continuation in
        Thread {
            continuation.resume(with: Result {
                let connection = try HarnessConnection.connect(socketPath: path)
                connection.patience = patience
                var run = Run()
                let started = Date()
                let session = LineSession(connection: connection, target: Target(app: "Fixture")) { piece in
                    run.pictures += piece.picture == nil ? 0 : 1
                    run.lines.append(piece.text)
                }
                for lines in calls { run.succeeded = !session.perform(lines).failed }
                session.finish()
                run.seconds = Date().timeIntervalSince(started)
                return run
            })
        }.start()
    }
}

/// Runs a session given `lines` together.
private func session(_ lines: [String], _ requests: Requests = Requests(), patience: TimeInterval? = nil) async throws -> Run {
    try await session(calls: [lines], requests, patience: patience)
}

/// Runs a session given each of `lines` only once the line before it has had its reply.
private func sessionOneAtATime(_ lines: [String], _ requests: Requests = Requests()) async throws -> Run {
    try await session(calls: lines.map { [$0] }, requests)
}

private let noElement = "! No element x1. Take a new listing."

private func failedTimes(_ count: Int) -> String {
    noElement + " This line has failed \(count) times; look, then try another way."
}

@Suite struct LineSessionTests {
    @Test func aListing() async throws {
        let requests = Requests()
        let run = try await session(["look", "look e2"], requests)
        #expect(run.lines == [#"= e0 window "Fixture" | e3 button "Add""#, #"= e0 window "Fixture" | e3 button "Add""#])
        #expect(requests.params(SnapshotMethod.self).map(\.root) == [nil, "e2"])
        #expect(requests.params(SnapshotMethod.self).allSatisfy { $0.maxNodes == 250 && $0.maxDepth == 40 && $0.target.app == "Fixture" })
        #expect(run.succeeded)
    }

    @Test func aPressReplyIsFollowedByALaterLine() async throws {
        let requests = Requests()
        let run = try await session(["press e1"], requests)
        #expect(run.lines == [#"= k1 text "0" → "1""#, #"~ k1 text "0" → "2""#])
        #expect(run.succeeded)
        #expect(run.seconds < 10)
    }

    @Test func aLookAfterAnActionWaitsForItsReads() async throws {
        let run = try await session(["press s1", "look"])
        #expect(run.lines == ["= ok", #"~ k1 text "0" → "late""#, #"= e0 window "Fixture" | e3 button "Add""#])
        #expect(run.seconds < 10)
    }

    @Test func anActionAfterAnActionCutsIt() async throws {
        let run = try await session(["press h1", "press e1"])
        #expect(run.lines == ["= ok", #"~ k1 text "0" → "cut""#, #"= k1 text "0" → "1""#, #"~ k1 text "0" → "2""#])
        #expect(run.seconds < 10)
    }

    @Test func aFailedLineStopsTheLinesBehindIt() async throws {
        let requests = Requests()
        let run = try await session(["press x1", "press e1", "", "look"], requests)
        #expect(run.lines == ["! No element x1. Take a new listing.", "! not run: the line before it failed", "! not run: the line before it failed"])
        #expect(requests.methods == [ActMethod.name])
        #expect(!run.succeeded)
    }

    @Test func anAddressIsLoadedInATabOrANewOne() async throws {
        let requests = Requests()
        let run = try await session(
            ["go example.com", "go https://example.com/old in \"inb\"", "open https://example.com/slow", "go https://example.com/a.zip in t9", "open https://example.com/a.zip"], requests
        )
        #expect(run.lines == [
            "= loaded \"The “page”\" at https://example.com", "= loaded \"The “page”\" at https://example.com/new, where https://example.com/old led",
            "= opened a tab; loading https://example.com/slow; it hasn't finished, and a line that reads waits for it",
            "= sent https://example.com/a.zip, but the tab is still at https://example.com/list: the address may be a file that was downloaded, or one another app opens",
            "= sent https://example.com/a.zip, and the tab opened for it closed again: the address may be a file that was downloaded, or one another app opens",
        ])
        let sent = requests.params(NavigateMethod.self)
        #expect(sent.map(\.tab) == [nil, "t8", nil, "t9", nil])
        #expect(sent.map(\.newTab) == [nil, nil, true, nil, true])
        #expect(sent.first?.url == "https://example.com")
    }

    @Test func aTabThatIsNotThereAndABadAddressSendNothing() async throws {
        let requests = Requests()
        #expect(try await session(["go example.com in \"Archive\""], requests).lines.first?.hasPrefix("! no tab matches") == true)
        #expect(try await session(["go javascript:alert(1)"], requests).succeeded == false)
        #expect(requests.params(NavigateMethod.self).isEmpty)
    }

    @Test func anUnknownWordIsAFailedLine() async throws {
        let requests = Requests()
        let run = try await session(["dance e3", "look"], requests)
        #expect(run.lines.count == 2)
        #expect(run.lines.first?.hasPrefix(#"! "dance" isn't a command; the commands are look"#) == true)
        #expect(run.lines.last == "! not run: the line before it failed")
        #expect(requests.methods.isEmpty)
        #expect(!run.succeeded)
    }

    @Test func labelsAndRefsReachTheHelper() async throws {
        let requests = Requests()
        let run = try await session([#"select "Row 1""#, "select r2", #"set f1 "a\nb \"q\"""#, "type hi", "key return"], requests)
        #expect(run.lines == ["= ok", "= ok", "= ok", "= ok", "= ok"])
        let acts = requests.params(ActMethod.self)
        #expect(acts.map(\.action) == [.select, .select, .setValue, .type, .key])
        #expect(acts[0].element == ElementSelector(text: "Row 1"))
        #expect(acts[1].element == ElementSelector(ref: "r2"))
        #expect(acts[2].element == ElementSelector(ref: "f1") && acts[2].value == "a\nb \"q\"")
        #expect(acts[3].element == nil && acts[3].value == "hi")
        #expect(acts[4].element == nil && acts[4].value == "return")
        #expect(acts.allSatisfy { $0.target == Target(app: "Fixture") })
    }

    @Test func aMenuPathReachesTheHelperSplit() async throws {
        let requests = Requests()
        let run = try await session(["menu File > Save As…"], requests)
        #expect(run.lines == ["= ok"])
        let menu = try #require(requests.params(MenuSelectMethod.self).first)
        #expect(menu.path == ["File", "Save As…"])
        #expect(menu.app == "Fixture")
    }

    @Test func pointerLinesReachTheHelper() async throws {
        let requests = Requests()
        let run = try await session(["see", "click e5", #"click right "Menu""#, "click real 10,20", "click twice e6", "scroll e7 down", "scroll e8 left 100", "drag e1 to 30,40"], requests)
        #expect(run.lines.dropFirst() == ArraySlice(repeating: "= ok", count: 7))
        #expect(requests.methods.filter { $0 == PointerMethod.name }.count == 7)
        let pointer = requests.params(PointerMethod.self)
        #expect(pointer.map(\.action) == [.click, .rightClick, .click, .doubleClick, .scroll, .scroll, .drag])
        #expect(pointer[0].element == ElementSelector(ref: "e5") && pointer[0].point == nil && pointer[0].real == nil)
        #expect(pointer[1].element == ElementSelector(text: "Menu"))
        #expect(pointer[2].element == nil && pointer[2].point == Point(x: 10.5, y: 20.5) && pointer[2].real == true)
        #expect(pointer[3].element == ElementSelector(ref: "e6"))
        #expect(pointer[4].element == ElementSelector(ref: "e7") && pointer[4].dx == 0 && pointer[4].dy == -300)
        #expect(pointer[5].dx == 100 && pointer[5].dy == 0)
        #expect(pointer[6].element == ElementSelector(ref: "e1") && pointer[6].to == nil && pointer[6].toPoint == Point(x: 30.5, y: 40.5))
        #expect(pointer.allSatisfy { $0.toTarget == nil && $0.modifiers.isEmpty })
        #expect(pointer.map(\.target.window) == [nil, nil, 7, nil, nil, nil, 7])
    }

    @Test func aDragToALabelSendsItAsTheDestination() async throws {
        let requests = Requests()
        let run = try await session(["see", #"drag 5,6 to "Trash""#], requests)
        #expect(run.lines.last == "= ok")
        let drag = try #require(requests.params(PointerMethod.self).first)
        #expect(drag.point == Point(x: 5.5, y: 6.5) && drag.element == nil)
        #expect(drag.to == ElementSelector(text: "Trash") && drag.toPoint == nil)
    }

    @Test func aPointerLineCutsTheActionBeforeIt() async throws {
        let run = try await session(["press h1", "click e5"])
        #expect(run.lines == ["= ok", #"~ k1 text "0" → "cut""#, "= ok"])
        #expect(run.seconds < 10)
    }

    @Test func readAndWaitForText() async throws {
        let requests = Requests()
        let run = try await session([#"read "Notes""#, "wait Saved", "wait Nope", "look"], requests)
        #expect(run.lines == [#"= Body\ntext"#, #"= e8 text "Saved""#, #"! "Nope" didn't show in 10 s"#, "! not run: the line before it failed"])
        #expect(requests.params(ReadMethod.self).first?.element == ElementSelector(text: "Notes"))
        #expect(requests.params(WaitMethod.self).map(\.element.text) == ["Saved", "Nope"])
        #expect(requests.params(WaitMethod.self).allSatisfy { $0.timeout == 10 })
        #expect(!run.succeeded)
    }

    @Test func aBareWaitWaitsForTheRunningAction() async throws {
        let requests = Requests()
        let run = try await session(["wait", "press e1", "wait", "look"], requests)
        #expect(run.lines == ["= settled", #"= k1 text "0" → "1""#, #"~ k1 text "0" → "2""#, "= settled", #"= e0 window "Fixture" | e3 button "Add""#])
        #expect(requests.methods == [WaitMethod.name, ActMethod.name, WaitMethod.name, SnapshotMethod.name])
        #expect(run.seconds < 10)
    }

    @Test func aBareWaitHasTheHelperWatchTheWindow() async throws {
        let requests = Requests()
        let run = try await session(["window move 5,6", "wait"], requests)
        #expect(run.lines == ["= ok", "= settled"])
        #expect(requests.methods == [WindowActionMethod.name, WaitMethod.name])
        let asked = try #require(requests.params(WaitMethod.self).first)
        #expect(asked.element.isEmpty && !asked.gone && asked.timeout == 1)
    }

    @Test func aWaitForSecondsTakesThatLong() async throws {
        let run = try await session(["press e1", "wait 0.6"])
        #expect(run.lines == [#"= k1 text "0" → "1""#, #"~ k1 text "0" → "2""#, "= waited 0.6 s"])
        #expect(run.seconds >= 0.6 && run.seconds < 5)
    }

    @Test func aRequestTheHelperDoesntAnswerIsGivenUpOn() async throws {
        let run = try await session(["press z1"], patience: 0.3)
        #expect(run.lines == ["! The helper didn't answer in time, and may still be busy with it. The line may or may not have run; look before writing it again."])
        #expect(run.seconds < 2.5 && !run.succeeded)
    }

    @Test func theVerdictComesWhenNothingWasReported() async throws {
        let run = try await session(["press n1"])
        #expect(run.lines.count == 2)
        #expect(run.lines.first == "= ok")
        #expect(run.lines.last == "~ no change seen in the window")
    }

    @Test func aBlankLineGetsNoReplyAndIsntAFailure() async throws {
        let run = try await session(["look", "", "   ", "look"])
        #expect(run.lines == [#"= e0 window "Fixture" | e3 button "Add""#, #"= e0 window "Fixture" | e3 button "Add""#])
        #expect(run.succeeded)
        let last = try await session(["look", ""])
        #expect(last.lines.count == 1)
        #expect(last.succeeded)
    }

    @Test func aCallSaysWhetherALineOfItFailed() async throws {
        #expect(try await session(["look", "press x1"]).succeeded == false)
        #expect(try await session(["press x1", "look"]).succeeded == false)
        #expect(try await session(["look"]).succeeded)
        #expect(try await session([]).succeeded)
        let run = try await sessionOneAtATime(["press x1", "look"])
        #expect(run.lines == ["! No element x1. Take a new listing.", #"= e0 window "Fixture" | e3 button "Add""#])
        #expect(run.succeeded)
    }
}

@Suite struct LineSessionHonestyTests {
    @Test func aReplyWithAFocusSaysWhereItWent() async throws {
        let run = try await session(["press m1"])
        #expect(run.lines == [#"= focus is now in e122 textfield "notes.txt", with "notes" selected"#])
        #expect(run.seconds < 10)
    }

    @Test func aLaterFocusIsALineAndNoVerdictFollows() async throws {
        let run = try await session(["press m2"])
        #expect(run.lines == ["= ok", #"~ focus is now in e122 textfield "notes.txt", with "notes" selected"#])
        #expect(run.seconds < 10)
    }

    @Test func aLineThatKeepsFailingSaysSo() async throws {
        let run = try await sessionOneAtATime(["press x1", " press x1", "press x1", "press x1 "])
        #expect(run.lines == [noElement, noElement, failedTimes(3), failedTimes(4)])
    }

    @Test func anotherLineOrASuccessStartsTheCountAgain() async throws {
        let other = try await sessionOneAtATime(["press x1", "press x1", "dance e3", "press x1", "press x1"])
        #expect(other.lines.count == 5)
        #expect(other.lines.allSatisfy { !$0.contains("This line has failed") })
        let success = try await sessionOneAtATime(["press x1", "press x1", "look", "press x1", "press x1"])
        #expect(success.lines == [noElement, noElement, #"= e0 window "Fixture" | e3 button "Add""#, noElement, noElement])
        let problems = try await sessionOneAtATime(["dance e3", "dance e3", "dance e3"])
        #expect(problems.lines.last?.hasSuffix("This line has failed 3 times; look, then try another way.") == true)
    }
}

@Suite struct SelectorAdviceTests {
    @Test func theHelpersMessagesStayAsTheyWere() {
        let selector = ElementSelector(text: "Save")
        #expect(throws: RPCError(code: RPCErrorCode.notFound, message: "Nothing matches “Save”. look lists what is there.")) {
            try ElementSearch.single([], selector: selector) { _ in "" }
        }
        let hit = ElementSearch.Hit(raw: RawNode(role: "AXButton", title: "Save", actions: ["AXPress"]), path: [], visible: nil)
        #expect(
            throws: RPCError(code: RPCErrorCode.ambiguous, message: "2 elements match “Save”: e3; e9. Use one of these refs.")
        ) {
            var refs = ["e3", "e9"].makeIterator()
            return try ElementSearch.single([hit, hit], selector: selector) { _ in refs.next() ?? "" }
        }
    }

    @Test func aRefWithAnotherLetterIsSaidToBeNoRefHere() async throws {
        let run = try await session(["press q1714"])
        #expect(run.lines == ["! q1714 is from before the helper restarted: look again."])
        let after = try await session(["look", "press q1714"])
        #expect(after.lines == [#"= e0 window "Fixture" | e3 button "Add""#, "! q1714 isn't a ref here: refs start with e now. look lists them."])
        let acted = try await session(["press e1", "press q1714"])
        #expect(acted.lines.last == "! q1714 isn't a ref here: refs start with k now. look lists them.")
    }

    @Test func aColonBeforeACommandIsForgiven() async throws {
        let run = try await session([": look", "  :press e5"])
        #expect(run.lines == [#"= e0 window "Fixture" | e3 button "Add""#, "= ok"])
    }

    @Test func aMissNamesTheLineThatLists() async throws {
        let run = try await session(["press x2"])
        #expect(run.lines == ["! Nothing matches “x2”. look lists what is there."])
    }
}

@Suite struct LineSessionPictureTests {
    @Test func seeGivesThePictureWithItsReplyLine() async throws {
        let requests = Requests()
        let run = try await session(["see"], requests)
        #expect(run.lines == ["= picture 400x300"])
        #expect(run.pictures == 1 && run.succeeded)
        let params = try #require(requests.params(ScreenshotMethod.self).first)
        #expect(params.target == Target(app: "Fixture") && params.element == nil)
        #expect(params.maxSize == 768 && params.points == true && params.labels == false && params.grid == nil)
    }

    @Test func seeARefCropsToIt() async throws {
        let requests = Requests()
        let run = try await session(["see e7", "see <e9>"], requests)
        #expect(run.lines == ["= picture 400x300", "= picture 50x40"])
        #expect(requests.params(ScreenshotMethod.self).map(\.element) == ["e7", "e9"])
    }

    @Test func aPointBeforeAnyPictureIsRefused() async throws {
        let requests = Requests()
        let run = try await session(["click 100,50"], requests)
        #expect(run.lines == ["! 100,50 is a pixel of a picture, and none of this window has been taken: take one with see, then give the point as it is in the picture"])
        #expect(requests.methods.isEmpty)
    }

    @Test func aPointAfterAPictureIsTurnedIntoTheWindowsPoint() async throws {
        let requests = Requests()
        let lines = ["see", "click 100,50", "see e9", "click 100,50", "drag 0,0 to 100,50", "scroll 20,40 down", "click e5", "drag e1 to 4,6", "see", "click 100,50"]
        let run = try await session(lines, requests)
        #expect(run.lines.count == lines.count)
        #expect(run.succeeded)
        let pointer = requests.params(PointerMethod.self)
        #expect(pointer.count == 7)
        #expect(pointer[0].point == Point(x: 100.5, y: 50.5))
        #expect(pointer[1].point == Point(x: 211, y: 121))
        #expect(pointer[2].point == Point(x: 11, y: 21) && pointer[2].toPoint == Point(x: 211, y: 121))
        #expect(pointer[3].point == Point(x: 51, y: 101) && pointer[3].element == nil)
        #expect(pointer[4].element == ElementSelector(ref: "e5") && pointer[4].point == nil)
        #expect(pointer[5].element == ElementSelector(ref: "e1") && pointer[5].point == nil && pointer[5].toPoint == Point(x: 19, y: 33))
        #expect(pointer[6].point == Point(x: 100.5, y: 50.5))
    }

    @Test func aFailedPictureKeepsTheLastOne() async throws {
        let requests = Requests()
        let run = try await sessionOneAtATime(["see e9", "see x9", "click 100,50"], requests)
        #expect(run.lines == ["= picture 50x40", "! x9 isn't visible in the window, so there's nothing to crop to.", "= ok"])
        #expect(requests.params(PointerMethod.self).first?.point == Point(x: 211, y: 121))
    }

    @Test func aPictureAfterAnActionWaitsForAllOfItsWait() async throws {
        let run = try await session(["press w1", "see"])
        #expect(run.lines == ["= ok", #"~ k1 text "0" → "late""#, #"~ k1 text "0" → "watched""#, "= picture 400x300"])
        #expect(run.seconds >= 0.8)
        #expect(run.seconds < 10)
        let look = try await session(["press w1", "look"])
        #expect(look.lines == ["= ok", #"~ k1 text "0" → "late""#, #"~ k1 text "0" → "hurried""#, #"= e0 window "Fixture" | e3 button "Add""#])
    }

    @Test func aLabelIsReadForItsRefAndThePictureTakenOfIt() async throws {
        let requests = Requests()
        let run = try await sessionOneAtATime([#"see "Canvas""#, "click 100,50"], requests)
        #expect(run.lines == ["= picture 50x40", "= ok"])
        #expect(requests.methods == [ReadMethod.name, ScreenshotMethod.name, WindowsMethod.name, PointerMethod.name])
        #expect(requests.params(ReadMethod.self).first?.element == ElementSelector(text: "Canvas"))
        #expect(requests.params(ScreenshotMethod.self).first?.element == "e9")
        #expect(requests.params(PointerMethod.self).first?.point == Point(x: 211, y: 121))
    }

    @Test func anAmbiguousOrMissingLabelIsRefusedWithNoPicture() async throws {
        let requests = Requests()
        let run = try await sessionOneAtATime(["see e9", #"see "Many""#, #"see "Nope""#, "click 100,50"], requests)
        #expect(run.lines == [
            "= picture 50x40", "! 2 elements match “Many”: e3; e9. Use one of these refs.", "! Nothing matches “Nope”. look lists what is there.", "= ok",
        ])
        #expect(requests.params(ScreenshotMethod.self).map(\.element) == ["e9"])
        #expect(requests.params(PointerMethod.self).first?.point == Point(x: 211, y: 121))
    }

    @Test func aLabelIsReadOnlyOnceTheActionsWaitHasEnded() async throws {
        let run = try await session(["press w1", #"see "Canvas""#])
        #expect(run.lines == ["= ok", #"~ k1 text "0" → "late""#, #"~ k1 text "0" → "watched""#, "= picture 50x40"])
        #expect(run.seconds < 10)
    }
}
