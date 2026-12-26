import Foundation
import HarnessProtocol

/// What an `expect` line checks about the elements it names.
public struct Expectation: Equatable, Sendable {
    /// The whole value, or the label of an element with none and of a heading, whose value is its
    /// level.
    public var value: String?
    /// A text the label or the value holds.
    public var holds: String?
    public var enabled: Bool?
    public var focused: Bool?
    public var selected: Bool?
    public var checked: Bool?
    /// On screen and not scrolled or clipped out of view.
    public var visible: Bool?
    public var count: Int?
    public var gone: Bool

    public init(
        value: String? = nil, holds: String? = nil, enabled: Bool? = nil, focused: Bool? = nil, selected: Bool? = nil,
        checked: Bool? = nil, visible: Bool? = nil, count: Int? = nil, gone: Bool = false
    ) {
        self.value = value
        self.holds = holds
        self.enabled = enabled
        self.focused = focused
        self.selected = selected
        self.checked = checked
        self.visible = visible
        self.count = count
        self.gone = gone
    }

    /// How many elements to search for to tell whether it is met: one more than the count it asks
    /// for, and 20 at least.
    var searchLimit: Int { max(20, (count ?? 0) + 1) }

    /// Why `nodes`, the elements that were named, don't meet it; nil when they do.
    public func problem(with nodes: [UINode]) -> String? {
        if gone { return nodes.isEmpty ? nil : "still there: \(Lines.element(nodes[0]))" }
        guard !nodes.isEmpty else { return "nothing matches" }
        if let count, nodes.count != count {
            return "found \(nodes.count)\(nodes.count >= searchLimit ? " or more" : "") matching, expected \(count)"
        }
        let problems = nodes.map(problem)
        return problems.contains { $0 == nil } ? nil : problems.compactMap(\.self).first
    }

    /// Why one element doesn't meet it; nil when it does.
    private func problem(with node: UINode) -> String? {
        let shown = Self.plain((node.role == "AXHeading" ? node.label ?? node.value : node.value ?? node.label) ?? "")
        let line = Lines.element(node)
        if let value, shown != Self.plain(value) { return "found “\(shown)”, expected “\(value)” (\(line))" }
        if let holds, ![node.label, node.value].contains(where: { Self.plain($0 ?? "").localizedCaseInsensitiveContains(Self.plain(holds)) }) {
            return "found “\(shown)”, which doesn't hold “\(holds)” (\(line))"
        }
        if let enabled, (node.enabled ?? true) != enabled { return "\(line) is \(enabled ? "disabled" : "enabled")" }
        if let focused, (node.focused ?? false) != focused { return "\(line) is \(focused ? "not focused" : "focused")" }
        if let selected, (node.selected ?? false) != selected { return "\(line) is \(selected ? "not selected" : "selected")" }
        if let checked, ["1", "on", "true"].contains((node.value ?? "").lowercased()) != checked { return "\(line) is \(checked ? "off" : "on")" }
        if let visible, (node.hit != nil) != visible { return "\(line) is \(visible ? "scrolled or clipped out of view" : "visible")" }
        return nil
    }

    /// Text without invisible formatting characters, which Calculator wraps its display in, or outer
    /// spaces.
    private static func plain(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.properties.generalCategory != .format }))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// What an `expect` line checks about the items of the last list that was read.
public enum ItemsExpectation: Equatable, Sendable {
    case count(Int)
    /// A text the first item holds, or the last.
    case first(String)
    case last(String)

    /// Why `items` don't meet it; nil when they do.
    func problem(with items: [String]) -> String? {
        func holds(_ item: String?, _ text: String, _ place: String) -> String? {
            guard item?.localizedCaseInsensitiveContains(text) != true else { return nil }
            let shown = item.map { "“\($0.replacingOccurrences(of: "\n", with: " ").prefix(80))”" } ?? "nothing"
            return "the \(place) item was \(shown), which doesn't hold “\(text)”"
        }
        switch self {
        case .count(let count): return items.count == count ? nil : "the last read gave \(items.count == 1 ? "1 item" : "\(items.count) items"), not \(count)"
        case .first(let text): return holds(items.first, text, "first")
        case .last(let text): return holds(items.last, text, "last")
        }
    }
}
