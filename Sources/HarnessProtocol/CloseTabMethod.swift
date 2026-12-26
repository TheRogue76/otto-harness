/// Closes a tab that shows no button for it, as Safari's don't.
public enum CloseTabMethod: RPCMethod {
    public static let name = "closeTab"
    public static let timing = RequestTiming.acts

    public struct Params: Codable, Sendable {
        public var target: Target
        /// The ref of the tab.
        public var tab: String

        public init(target: Target, tab: String) {
            self.target = target
            self.tab = tab
        }
    }

    public typealias Result = ActionResult

    /// Why a tab isn't closed that has neither a button for it nor an action, with what may.
    public static func unsupported(_ tab: String, key: String) -> RPCError {
        RPCError(code: RPCErrorCode.failed, message: "\(tab) shows no Close button; tab \(tab) and then key \(key)+w closes it")
    }
}
