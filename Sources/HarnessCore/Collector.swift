#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessProtocol

/// The loop behind `collect`: read the list, take the items not seen before, scroll on from the
/// last one, until a limit, the end of the list or the time runs out.
package struct Collector {
    /// Why collecting stopped.
    package enum Stop: String {
        case max, until, end, time, stuck
    }

    /// One item taken from the list.
    package struct Found {
        package var raw: RawNode
        package var text: String
        package var links: [(node: RawNode, label: String?, url: String)]
    }

    package var selector: ElementSelector
    package var key: String?
    package var max: Int
    package var until: String?
    package var deadline: Date
    /// The items taken so far, earlier calls' included when continuing.
    package var seen: ItemTracker
    /// Whether an item keeps its element from read to read, so that the element tells it from
    /// another with the same text; false where refs name places on the screen.
    package var keepsElements = true
    /// Whether a row's position is its place in the whole table, as in a table of the Mac's own,
    /// and not among the rows a page happens to have made.
    package var countsRows = true
    /// Scrolls in a row that bring nothing new before the list counts as ended.
    package var idleLimit = 3
    /// How long the first read keeps trying when it finds no items, for a list still settling
    /// after a scroll (an Android dump taken mid-scroll can leave the list out).
    package var patience: TimeInterval = 2

    /// The items inside `root` in reading order, without looking inside an item for more.
    package static func items(in root: RawNode, matching selector: ElementSelector) -> [RawNode] {
        places(in: root, matching: selector).map(\.item)
    }

    /// The items inside `root` as `items` gives them, each with how many tables start before it,
    /// which tells the rows of one table from another's.
    private static func places(in root: RawNode, matching selector: ElementSelector) -> [(item: RawNode, table: Int)] {
        var found: [(RawNode, Int)] = []
        var tables = 0
        func visit(_ node: RawNode) {
            if ElementSearch.matches(node, selector) {
                found.append((node, tables))
                return
            }
            if TableText.tableRoles.contains(node.role) { tables += 1 }
            node.children.forEach(visit)
        }
        visit(root)
        return found
    }

    /// An item's text and links; a link item's own target comes first, and a table row's text is
    /// its cells on one line.
    package static func describe(_ raw: RawNode) -> Found {
        var links = ReadText.links(in: raw)
        if raw.role == "AXLink", let url = raw.url {
            let text = ReadText.text(of: raw)
            links.insert((raw, raw.label ?? (text.isEmpty ? nil : text), url), at: 0)
        }
        let text = TableText.isRow(raw) ? TableText.text(of: raw) : ReadText.text(of: raw)
        return Found(raw: raw, text: text, links: links)
    }

    /// What tells an item apart: the URL of its first link containing `key`, else a table row's
    /// position in its table, the `table`th of those read, else its text and its element.
    package func identity(of found: Found, table: Int = 0) -> ItemTracker.Identity {
        if let key, let link = found.links.first(where: { $0.url.contains(key) }) { return .unique("url " + link.url) }
        if countsRows, let index = found.raw.index, found.raw.role == "AXRow" { return .unique("row \(table) \(index)") }
        return .text(found.text, keepsElements ? found.raw.key.map(ItemTracker.Key.init) : nil)
    }

    /// The items in a read that have a text or a link, each with what tells it apart.
    private func entries(in root: RawNode) -> [(found: Found, identity: ItemTracker.Identity)] {
        Self.places(in: root, matching: selector).compactMap { item, table in
            let found = Self.describe(item)
            guard !found.text.isEmpty || !found.links.isEmpty else { return nil }
            return (found, identity(of: found, table: table))
        }
    }

    /// What asking a list to scroll up did.
    package enum Up: Sendable {
        /// It was asked to; the next read shows whether it moved.
        case asked
        /// It is known to be at its top.
        case atTop
        /// Nothing here can scroll it.
        case cannot
    }

    /// Scrolls the list up until it shows the same items after a scroll as before it, or `up`,
    /// which is given its first item, knows it is at its top. False when it can't be scrolled up
    /// or half of the time runs out first.
    package func goToTop(
        read: () async throws -> RawNode, up: (RawNode) async throws -> Up, aborted: () async -> Bool = { false }, now: () -> Date = Date.init
    ) async throws -> Bool {
        let started = now()
        let limit = started.addingTimeInterval(Swift.max(0, deadline.timeIntervalSince(started)) / 2)
        var shown = entries(in: try await read())
        while let first = shown.first {
            if await aborted() { throw Self.stopped }
            switch try await up(first.found.raw) {
            case .atTop: return true
            case .cannot: return false
            case .asked: break
            }
            let after = entries(in: try await read())
            if after.map(\.identity) == shown.map(\.identity) { return true }
            guard now() < limit else { return false }
            shown = after
        }
        return true
    }

    private static var stopped: RPCError {
        RPCError(code: RPCErrorCode.stoppedByUser, message: "The user stopped this agent partway through collecting.")
    }

    /// Reads, takes the new items and scrolls until a stop. `pause` waits after a scroll that
    /// brought nothing new, for lists that load more over the network, and before trying a
    /// failed scroll once more, for a window that was briefly out of reach.
    package mutating func run(
        read: () async throws -> RawNode,
        scroll: (RawNode) async throws -> Bool,
        aborted: () async -> Bool = { false },
        pause: (Int) async -> Void = { idle in try? await Task.sleep(for: .milliseconds(400 * idle)) },
        now: () -> Date = Date.init
    ) async throws -> (items: [Found], stop: Stop) {
        var taken: [Found] = []
        var idle = 0
        var first = true
        while true {
            if await aborted() { throw Self.stopped }
            var root = try await read()
            var items = Self.items(in: root, matching: selector)
            if first {
                let giveUp = now().addingTimeInterval(patience)
                while items.isEmpty, now() < giveUp {
                    await pause(1)
                    root = try await read()
                    items = Self.items(in: root, matching: selector)
                }
                guard !items.isEmpty else {
                    throw RPCError(code: RPCErrorCode.notFound, message: "Nothing in the list matches the items' role, text or identifier. Try `find` or `snapshot` to see what's there.")
                }
            }
            first = false
            let shown = entries(in: root)
            let identities = shown.map(\.identity)
            var fresh = 0
            for (index, isNew) in seen.unseen(in: identities).enumerated() where isNew {
                let found = shown[index].found
                taken.append(found)
                fresh += 1
                let holdsText = until.map { found.text.localizedCaseInsensitiveContains($0) } ?? false
                if holdsText || taken.count >= max {
                    seen.take(identities, first: index + 1)
                    return (taken, holdsText ? .until : .max)
                }
            }
            seen.take(identities, first: identities.count)
            idle = fresh == 0 ? idle + 1 : 0
            if idle >= idleLimit { return (taken, .end) }
            if now() >= deadline { return (taken, .time) }
            guard let last = items.last else { return (taken, .stuck) }
            if try await !scroll(last) {
                await pause(1)
                guard try await scroll(last) else { return (taken, .stuck) }
            }
            if idle > 0 { await pause(idle) }
        }
    }
}

/// What each session has collected from each list, so `continue` leaves it out.
package actor CollectMemory {
    package static let shared = CollectMemory()

    private var entries: [String: (seen: ItemTracker, date: Date)] = [:]
    private let capacity = 50
    private let lifetime: TimeInterval = 3600

    /// The memory key for a session's collection from one list with one item selector.
    package static func key(owner: String, place: String, params: CollectMethod.Params) -> String {
        let item = params.item
        return [owner, place, params.within ?? "", item.role ?? "", item.text ?? "", item.identifier ?? "", item.exact ? "exact" : "", params.key ?? ""]
            .joined(separator: "|")
    }

    package func seen(_ key: String, now: Date = Date()) -> ItemTracker {
        guard let entry = entries[key], now.timeIntervalSince(entry.date) < lifetime else { return ItemTracker() }
        return entry.seen
    }

    package func remember(_ key: String, seen: ItemTracker, now: Date = Date()) {
        entries = entries.filter { now.timeIntervalSince($0.value.date) < lifetime }
        entries[key] = (seen, now)
        if entries.count > capacity, let oldest = entries.min(by: { $0.value.date < $1.value.date })?.key {
            entries[oldest] = nil
        }
    }
}
