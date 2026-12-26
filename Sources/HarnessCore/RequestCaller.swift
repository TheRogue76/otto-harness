import Foundation

/// The agent session whose request is being handled, for code that isn't given the request.
public enum RequestCaller {
    /// The session's instance key; nil outside a request.
    @TaskLocal public static var owner: String?
}
