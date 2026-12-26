import ApplicationServices
import Foundation
import HarnessCore
import HarnessProtocol

/// What a browser's window says of the page in the tab showing.
struct PageState {
    /// The page's element, another one for every page that is loaded; nil while there is none.
    var page: ElementKey?
    /// The page's address; empty when it isn't given.
    var url: String
    var title: String
    /// Whether the page is loading, as far as the browser says; nil when it says nothing.
    var isLoading: Bool?
    /// What stands in a Chromium browser's address bar, which is the address asked for until the page
    /// is there; nil in Safari, whose bar may show the site alone.
    var bar: String?
    /// What the button that loads the page again says of itself, which is something else while it
    /// would stop the page.
    var reload: Data?
    /// How many tabs the window has; nil when they aren't given.
    var tabs: Int?
    /// Whether there is neither a page nor an address in the bar, as in a new tab of Safari's that
    /// nothing is on its way to.
    var isBlank = false

    init(
        page: ElementKey?, url: String, title: String = "", isLoading: Bool? = false, bar: String? = nil, reload: Data? = nil, tabs: Int? = nil
    ) {
        (self.page, self.url, self.title, self.isLoading) = (page, url, title, isLoading)
        (self.bar, self.reload, self.tabs) = (bar, reload, tabs)
    }

    init(of window: AXUIElement, controls: BrowserControls, kind: BrowserKind) {
        let parts = BrowserWindow(window)
        bar = kind == .chromium ? AX.value(controls.bar) : nil
        reload = Self.saying(controls.reload)
        tabs = Self.tabs(beside: parts.showing)
        let view = kind == .safari ? Self.view(in: window) : nil
        isBlank = parts.page == nil && AX.value(controls.bar) == ""
        guard let page = parts.page else {
            (self.page, title, isLoading) = (nil, "", view)
            url = AX.string(window, "AXDocument") ?? ""
            return
        }
        self.page = ElementKey(page)
        url = AXReader.urlText(AX.attribute(page, "AXURL") as AnyObject?) ?? ""
        title = AX.string(page, "AXTitle") ?? AX.string(page, "AXDescription") ?? ""
        let progress = (AX.attribute(page, "AXLoadingProgress") as? Double) ?? 1
        isLoading = (AX.attribute(page, "AXLoaded") as? Bool) == false || progress < 1 || view == true
    }

    /// Whether the bar shows the address of the page, as it does when nobody has typed in it and
    /// nothing is on its way.
    var isAtRest: Bool { isLoading == false && bar.map { WebAddress.isShown($0, for: url) } == true }

    /// What a button says of itself.
    static func saying(_ button: AXUIElement?) -> Data? {
        guard let button else { return nil }
        if let content = AX.attribute(button, "AXCustomContent") as? Data { return content }
        return AX.string(button, "AXDescription").map { Data($0.utf8) }
    }

    /// How many tabs there are beside the tab `showing`, itself included.
    static func tabs(beside showing: AXUIElement?) -> Int? {
        guard let showing, let strip = AX.element(showing, "AXParent") else { return nil }
        let role = AX.role(showing)
        let count = AX.children(strip).count { AX.role($0) == role }
        return count > 0 ? count : nil
    }

    /// Whether the view Safari shows a page in is loading; nil without one. A page on its way has a
    /// view of its own, before the one it replaces.
    private static func view(in window: AXUIElement) -> Bool? {
        var queue = AX.children(window)
        var next = 0
        while next < min(queue.count, 60) {
            let element = queue[next]
            next += 1
            if let name = AX.string(element, "AXIdentifier"), name.hasPrefix("BrowserView?") { return name.contains("IsPageLoaded=false") }
            if AX.role(element) != "AXToolbar" { queue += AX.children(element) }
        }
        return nil
    }
}

/// Tells what became of an address that a browser was sent, from what its window says.
enum PageVerdict {
    /// How long a tab that shows no sign of the address is given to show one.
    static let startPatience: Duration = .milliseconds(400)
    /// How long it is given when it isn't known what the browser's reload button says at rest, or
    /// when a new page is at the address of the old one.
    static let unsurePatience: Duration = .milliseconds(1400)

    /// Whether a tab that held `before` has loaded what it was sent, `elapsed` after that, stayed
    /// where it was, or closed again when it was opened for it; nil while that isn't known. `idle` is
    /// what the reload button says when nothing loads, if that is known.
    static func of(_ state: PageState, before: PageState, asked: WebAddress, isNewTab: Bool, idle: Data?, elapsed: Duration) -> LoadedPage.State? {
        guard state.isLoading != true, !isOnItsWay(asked, in: state) else { return nil }
        let isAsked = asked.isSame(as: state.url)
        if state.page != nil, state.page != before.page, !state.url.isEmpty {
            let isKnown = isAsked || state.url != before.url || state.bar != nil
            return isKnown || elapsed >= unsurePatience ? .loaded : nil
        }
        if state.page != nil, state.url != before.url, isAsked { return .loaded }
        guard elapsed >= startPatience, isIdle(state, before: before, idle: idle, elapsed: elapsed) else { return nil }
        if state.page == nil, !state.url.isEmpty, isAsked || state.url != before.url { return .loaded }
        guard state.page == before.page, state.url == before.url, !isAsked else { return nil }
        if isNewTab, let now = state.tabs, let then = before.tabs, now <= then { return .closed }
        return .stayed
    }

    /// Whether the address bar shows the address asked for while the page is another's: it hasn't
    /// come yet, whatever the old page does meanwhile.
    private static func isOnItsWay(_ asked: WebAddress, in state: PageState) -> Bool {
        guard let bar = state.bar, !isErrorPage(state.url) else { return false }
        return WebAddress.isShown(bar, for: asked.text) && !WebAddress.isShown(bar, for: state.url)
    }

    /// Whether nothing loads, as far as the browser tells: Safari by the page's view, a Chromium
    /// browser by a bar that shows where the tab is and a reload button that is at rest.
    private static func isIdle(_ state: PageState, before: PageState, idle: Data?, elapsed: Duration) -> Bool {
        guard let bar = state.bar else { return state.isLoading == false || state.isBlank }
        guard state.url.isEmpty || WebAddress.isShown(bar, for: state.url) else { return false }
        if let idle { return state.reload == idle }
        return elapsed >= unsurePatience && state.reload == before.reload
    }

    /// Whether an address is that of the page a browser shows of its own when one doesn't load.
    static func isErrorPage(_ url: String) -> Bool {
        ["chrome-error:", "safari-resource:/ErrorPage"].contains { url.hasPrefix($0) }
    }

    /// The error a browser's own page names, which is the same in every language: a code such as
    /// `ERR_CONNECTION_REFUSED`, or `HTTP ERROR 500` for an answer with no page in it.
    static func errorCode(in page: RawNode) -> String? {
        for text in [page.value, page.label].compactMap(\.self) {
            if text.range(of: "^((ERR|DNS)_[A-Z0-9_]+|HTTP ERROR [0-9]{3})$", options: .regularExpression) != nil { return text }
        }
        return page.children.lazy.compactMap(errorCode).first
    }

    /// The first texts of a page, up to 160 characters, without the full stop at their end; nil when
    /// it has none.
    static func texts(in page: RawNode) -> String? {
        var found: [String] = []
        func visit(_ node: RawNode) {
            if node.role == "AXStaticText", let text = node.value, !text.trimmingCharacters(in: .whitespaces).isEmpty { found.append(text) }
            node.children.forEach(visit)
        }
        visit(page)
        let text = String(found.joined(separator: " ").prefix(160)).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text.hasSuffix(".") ? String(text.dropLast()) : text
    }
}

/// Whether a browser has taken an address that was sent from its bar.
enum AddressTaken: Equatable {
    case yes, no
    /// The browser doesn't answer, so it may have.
    case unknown

    /// What the window says of the address sent as `text`: the bar holds something else, the reload
    /// button says something else, there is another page or a tab more. A bar that can't be read says
    /// nothing.
    static func by(_ bar: String?, _ now: PageState?, before: PageState, sent text: String) -> AddressTaken {
        if let bar, bar != text { return .yes }
        if let now {
            if let reload = now.reload, let then = before.reload, reload != then { return .yes }
            if now.page != nil, before.page != nil, now.page != before.page { return .yes }
            if let tabs = now.tabs, let then = before.tabs, tabs > then { return .yes }
        }
        return bar == nil ? .unknown : .no
    }

    /// Whether to send the address once more: only when the browser is sure not to have taken it, and
    /// for a new tab only when the tabs can be counted, since a second one would stay.
    func allowsAnother(inNewTab: Bool, tabs: Int?) -> Bool {
        self == .no && (!inNewTab || tabs != nil)
    }
}

/// What a Chromium browser's reload button says when nothing loads, by process.
final class IdleReload: @unchecked Sendable {
    static let shared = IdleReload()
    private let lock = NSLock()
    private var known: [pid_t: Data] = [:]

    /// What the button of `pid` says at rest: what was learned before, or what it says in `state` when
    /// that is at rest by its page and bar.
    func content(for pid: pid_t, seen state: PageState) -> Data? {
        lock.withLock {
            if state.isAtRest, let reload = state.reload, known[pid] == nil { known[pid] = reload }
            return known[pid]
        }
    }

    /// Learns from a page that has loaded and held still.
    func learn(_ state: PageState, of pid: pid_t) {
        guard state.isAtRest, let reload = state.reload else { return }
        lock.withLock { known[pid] = reload }
    }
}
