/// Loads an address in a tab of a browser's window, or in a new one.
public enum NavigateMethod: RPCMethod {
    public static let name = "navigate"
    public static let timing = RequestTiming.acts

    public struct Params: Codable, Sendable {
        public var target: Target
        /// The address, in any form `WebAddress` takes.
        public var url: String
        /// The ref of the tab to load it in; nil for the one showing.
        public var tab: String?
        /// Opens a tab for it at the end of the window's. Nil means off.
        public var newTab: Bool?

        public init(target: Target, url: String, tab: String? = nil, newTab: Bool? = nil) {
            self.target = target
            self.url = url
            self.tab = tab
            self.newTab = newTab
        }
    }

    public typealias Result = ActionResult

    /// Why an app that isn't a browser Otto can send an address to refuses one, with what works.
    public static func unsupported(_ app: String) -> RPCError {
        RPCError(
            code: RPCErrorCode.failed,
            message: "\(app) can't be sent to an address in one of its tabs: go and open work in Chrome and the browsers made from the same source, and in Safari on the Mac and Firefox on Linux. launch <url> opens an address with any app that takes one."
        )
    }
}

/// The page a browser's tab holds after it was asked to load an address.
public struct LoadedPage: Codable, Sendable, Equatable {
    public enum State: String, Codable, Sendable {
        case loaded, loading
        /// The tab kept the page it had, or stayed empty, as when the address was a file to download.
        case stayed
        /// The tab that was opened for it has closed again, as a file to download closes its own.
        case closed
    }

    public var state: State
    /// The address asked for.
    public var asked: String
    /// The address the tab gives, where a redirect ended.
    public var url: String
    /// The page's title, once it has loaded.
    public var title: String?
    /// Whether a tab was opened for it and is there.
    public var isNewTab: Bool

    public init(state: State, asked: String, url: String, title: String?, isNewTab: Bool) {
        self.state = state
        self.asked = asked
        self.url = url
        self.title = title
        self.isNewTab = isNewTab
    }
}
