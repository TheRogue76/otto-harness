import Foundation
import HarnessProtocol

extension FlowExporter {
    /// The line for an address that was loaded, `go <url>`, `go <url> in "<tab>"` or `open <url>`,
    /// with a YAML comment where something of the address wasn't recorded.
    static func address(_ entry: JournalEntry) -> String? {
        guard let given = entry.params?["url"]?.stringValue else { return nil }
        let (address, comment) = replayed(given)
        guard entry.action != "open" else { return scalar("open \(address)") + comment }
        let title = entry.element?.label.map { " in " + Render.quote($0, limit: .max, escaped: true) } ?? ""
        return scalar("go \(address)\(title)") + comment
    }

    /// `line` as YAML takes it for one text: in single quotes when it would read it as something else.
    private static func scalar(_ line: String) -> String {
        line.contains(": ") || line.contains(" #") ? "'" + line.replacingOccurrences(of: "'", with: "''") + "'" : line
    }

    /// An address the journal recorded as a flow can load it, and the YAML comment that says what
    /// was cut from it; an empty one when nothing was.
    static func replayed(_ recorded: String) -> (address: String, comment: String) {
        for (mark, name) in [("?…", "what followed the ?"), ("#…", "what followed the #")] where recorded.hasSuffix(mark) {
            return (String(recorded.dropLast(mark.count)), "  # \(name) in the address isn't recorded; add it if the page needs it")
        }
        return (recorded, "")
    }
}
