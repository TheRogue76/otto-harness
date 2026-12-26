import Foundation
import HarnessProtocol

/// A browser's window as it is at one moment, as far as addresses go.
struct BrowserState: Equatable {
    /// The page showing, another element for every page that is loaded; nil while there is none.
    var page: String?
    /// Every page the window holds, those of tabs that don't show too.
    var pages: Set<String> = []
    /// The page's address; empty when it gives none.
    var url = ""
    var title = ""
    /// Whether the page says that it is still loading.
    var isBusy = false
    /// Whether the browser says that the tab is loading; nil when it doesn't tell.
    var isLoading: Bool?
    /// What stands in the address bar; nil when it can't be read.
    var bar: String?
    /// The tab showing.
    var tab: String?
    var tabs = 0
    /// The dialogs that keep the window from being used.
    var dialogs: [String] = []

    /// Whether it is a window of Firefox that isn't on the screen, which says once a second only how
    /// it is, and may say how it was till then.
    var isHidden = false

    /// Whether nothing is on its way to the tab: its page has loaded, and the bar shows its address or
    /// is empty, as on the page of a new tab.
    var isAtRest: Bool {
        guard page != nil, !isBusy, !url.isEmpty, let bar else { return false }
        return bar.isEmpty || WebAddress.isShown(bar, for: url)
    }
}

/// Tells what became of an address that a browser was sent.
struct TabVerdict {
    /// How long a tab that shows no sign of the address is given to show one.
    static let startPatience: Duration = .milliseconds(400)
    /// How long it is given when the browser doesn't say whether it loads, or when it stays at the
    /// address that was asked for.
    static let unsurePatience: Duration = .milliseconds(1400)

    /// How long it is given in a window that isn't on the screen.
    static let hiddenPatience: Duration = .milliseconds(2500)

    var asked: WebAddress
    /// Whether a tab was opened for it.
    var isNewTab: Bool
    /// The window before it was sent.
    var before: BrowserState

    /// What the tab in `state` has come to, `elapsed` after the address was sent; nil while that
    /// isn't known.
    func of(_ state: BrowserState, elapsed: Duration) -> LoadedPage.State? {
        guard !state.isBusy else { return nil }
        let isAnother = isAnother(state)
        if asked.text == Self.blank, isAnother, state.url.isEmpty, state.isLoading != true, elapsed >= Self.startPatience { return .loaded }
        let isBlank = state.url.isEmpty || isNewTab && !isAnother
        let isOnItsWay = !isBlank && !ErrorPage.isAddress(state.url) && isShown(state.bar) && !isShown(state.bar, for: state.url)
        let isSure = !state.isHidden || asked.isSame(as: state.url) || elapsed >= Self.hiddenPatience
        if isAnother, !isBlank, !isOnItsWay { return isSure ? .loaded : nil }
        if !isNewTab, state.page != nil, state.url != before.url, asked.isSame(as: state.url) { return .loaded }
        if hasMoved(state), Self.place(in: before.bar) != Self.place(in: state.bar) { return .loaded }
        let mayBeComing = state.isLoading == true || state.isLoading == nil && isBlank && isShown(state.bar)
        guard !mayBeComing, elapsed >= patience(state) else { return nil }
        if isNewTab, state.tabs <= before.tabs { return .closed }
        if !isBlank, asked.isSame(as: state.url) { return elapsed >= Self.unsurePatience ? .loaded : nil }
        return .stayed
    }

    /// How long the tab in `state` is given to show a sign of the address.
    private func patience(_ state: BrowserState) -> Duration {
        if state.isHidden { return Self.hiddenPatience }
        return state.isLoading == nil ? Self.unsurePatience : Self.startPatience
    }

    /// Whether the page showing is one that wasn't there before.
    private func isAnother(_ state: BrowserState) -> Bool {
        state.page.map { !before.pages.contains($0) } ?? false
    }

    /// The address of the empty page.
    static let blank = "about:blank"

    /// Whether the page that was there shows, at the place in it that was asked for. Chromium's pages
    /// may still give the address of the place before; the address bar has the new one.
    private func hasMoved(_ state: BrowserState) -> Bool {
        guard !isNewTab, state.page != nil, state.page == before.page, asked.isSame(as: state.url), isShown(state.bar) else { return false }
        return Self.place(in: state.bar) == Self.place(in: asked.text)
    }

    /// The part of an address after its `#`, which names a place in the page.
    private static func place(in address: String?) -> String {
        String((address ?? "").trimmingCharacters(in: .whitespaces).drop { $0 != "#" })
    }

    private func isShown(_ bar: String?, for address: String? = nil) -> Bool {
        bar.map { WebAddress.isShown($0, for: address ?? asked.text) } ?? false
    }

    /// Whether the browser has taken an address sent as `text`: its bar holds something else, or
    /// there is another page.
    func isTaken(_ state: BrowserState, sent text: String) -> Bool {
        state.bar.map { $0 != text } == true || isAnother(state)
    }

    /// The page as a reply gives it, once `verdict` is known or while it is loading.
    func page(_ state: BrowserState, _ verdict: LoadedPage.State?) -> LoadedPage {
        let isLoaded = verdict == .loaded
        let isEmpty = isNewTab && !isAnother(state)
        let url = isLoaded && state.url.isEmpty && asked.text == Self.blank || isLoaded && hasMoved(state) ? asked.text : state.url
        return LoadedPage(
            state: verdict ?? .loading, asked: asked.text, url: isEmpty ? "" : url,
            title: isLoaded && !state.title.isEmpty ? state.title : nil, isNewTab: isNewTab && verdict != .closed
        )
    }
}

/// A row of the list below Firefox's address bar.
struct AddressRow: Equatable {
    var path: String
    /// The address it shows beside a page's title; empty in one that has none.
    var url = ""
    /// What it starts with: the page's title, the address to load, or what would be searched for.
    var title = ""
    /// The address of its icon.
    var icon = ""
    /// Whether a press shows a tab that is open instead.
    var showsTab = false

    /// The most characters of an address that Firefox shows in a row.
    static let longest = 255

    /// Whether a press loads just `address`, and neither searches for it nor completes it.
    func loads(_ address: WebAddress) -> Bool {
        guard !showsTab else { return false }
        if !url.isEmpty { return Self.holds(url, address) }
        return Self.isPageIcon(icon) && Self.holds(title, address)
    }

    /// Whether an icon is a page's, or the one of a page that has none; that of a row that searches is
    /// the engine's, or a magnifying glass.
    static func isPageIcon(_ icon: String) -> Bool {
        icon.hasPrefix("page-icon:") || icon == "chrome://global/skin/icons/defaultFavicon.svg"
    }

    /// Whether what a row shows, which leaves out `https://`, is `address`.
    private static func holds(_ shown: String, _ address: WebAddress) -> Bool {
        let shown = shown.trimmingCharacters(in: .whitespaces)
        let whole = shown.contains("://") || shown.hasPrefix("about:") ? shown : "https://" + shown
        if shown.count >= longest { return plain(address.text).hasPrefix(plain(whole)) }
        return address.isSame(as: whole) && fragment(of: whole) == fragment(of: address.text)
    }

    private static func fragment(of address: String) -> String {
        plain(String(address.drop { $0 != "#" }))
    }

    private static func plain(_ text: String) -> String {
        text.removingPercentEncoding ?? text
    }
}

/// The page a browser shows of its own when an address doesn't load.
enum ErrorPage {
    /// Whether `address` is that of Chromium's; Firefox gives its own the address that was asked for.
    static func isAddress(_ address: String) -> Bool { address.hasPrefix("chrome-error:") }

    /// Whether a page whose first elements have the attributes `parts` may be Firefox's own; a website
    /// can have elements like them.
    static func maybeFirefoxs(_ parts: [[String: String]]) -> Bool {
        parts.contains { $0["tag"] == card || $0["id"] == texts }
    }

    /// Whether a page at `address` is Firefox's own: its first elements, `parts`, and those `inside` its
    /// card are the ones that page has, and `shield`, the class of the toolbar's button about the site,
    /// which no website can set, says that the page is an error or its certificate is bad; nil when
    /// there is no such button.
    static func isFirefoxs(_ parts: [[String: String]], inside: [[String: String]], at address: String, shield: String?) -> Bool {
        let isCard = parts.first?["tag"] == card && inside.contains { has($0, "felt-privacy-container") }
        let isPlain = parts.contains { $0["id"] == texts } && parts.contains { has($0, "advanced-panel-container") }
        guard isCard || isPlain else { return false }
        guard let shield else { return true }
        let said = shield.split(separator: " ")
        return said.contains("warning") || said.contains("insecure") && address.hasPrefix("https:")
    }

    /// The element Firefox's page is drawn with.
    static let card = "net-error-card"
    /// The identifier of the first element of its older pages.
    private static let texts = "text-container"

    private static func has(_ attributes: [String: String], _ name: String) -> Bool {
        (attributes["class"] ?? "").split(separator: " ").contains { $0 == name }
    }

    /// The error that `text`, the page's, names by a code, which is the same in every language.
    static func code(in text: String) -> String? {
        let codes = #"\b((ERR|DNS|PR|SSL|SEC|NS|MOZILLA_PKIX)_[A-Z0-9_]*[A-Z0-9]|HTTP ERROR [0-9]{3})\b"#
        return text.range(of: codes, options: .regularExpression).map { String(text[$0]) }
    }

    /// What the page says of the error: its code, or else its first lines, without the full stop at
    /// their end; nil when it says nothing.
    static func words(of text: String) -> String? {
        if let code = code(in: text) { return code }
        let lines = text.split(separator: "\n").prefix(2).map { $0.trimmingCharacters(in: .whitespaces) }
        let said = lines.map { $0.last.map { ".!?:".contains($0) } == true ? $0 : $0 + "." }.joined(separator: " ").prefix(200)
        return said.isEmpty ? nil : said.hasSuffix(".") ? String(said.dropLast()) : String(said)
    }
}
