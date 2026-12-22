import Foundation

/// The closing sentences of the messages for a selector that matches nothing or several
/// elements, which name the commands that help.
public enum SelectorAdvice {
    /// Ends the message for a selector that matches nothing.
    public static let nothingMatches = "Try `find` or `snapshot` to see what's there."
    /// Ends the message for a selector that matches several elements.
    public static let severalMatch = "Use one of these refs, or narrow it with --role or --id."
}
