import Foundation

/// What a `live` action saw after its early reply: the params of a `changes` notification.
public struct LaterChanges: Codable, Sendable, Equatable {
    /// The notification's method.
    public static let method = "changes"

    /// The id of the request the changes belong to.
    public var request: Int
    /// The changes since the last reply or line for the request.
    public var changes: [UIChange]
    /// Changes left out of `changes` for length.
    public var moreChanges: Int
    /// Notices that weren't in the reply or an earlier line.
    public var notices: [Notice]
    /// Milliseconds since the helper took the request.
    public var milliseconds: Int
    /// True on the request's last line.
    public var done: Bool
    /// True when the next request ended the wait before the window settled.
    public var cut: Bool?
    /// On the last line, whether the action visibly did something, as in `ActionResult`.
    public var effect: String?
    /// On the last line, what to try next when the effect isn't confirmed.
    public var suggestion: String?
    /// Where the keyboard focus went since the last reply or line, when `changes` doesn't
    /// already say so, as in `ActionResult`.
    public var focus: FocusMove?

    public init(
        request: Int, changes: [UIChange] = [], moreChanges: Int = 0, notices: [Notice] = [], milliseconds: Int, done: Bool = false,
        cut: Bool? = nil, effect: String? = nil, suggestion: String? = nil, focus: FocusMove? = nil
    ) {
        self.request = request
        self.changes = changes
        self.moreChanges = moreChanges
        self.notices = notices
        self.milliseconds = milliseconds
        self.done = done
        self.cut = cut
        self.effect = effect
        self.suggestion = suggestion
        self.focus = focus
    }
}
