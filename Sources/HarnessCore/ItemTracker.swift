import Foundation

/// Tells the items of a scrolling list apart from one read to the next, so that two items with the
/// same text are both taken and one that is still in view after a scroll isn't taken again.
package struct ItemTracker: Sendable {
    /// The element an item was read from.
    package struct Key: Hashable, @unchecked Sendable {
        let value: AnyHashable

        package init(_ value: AnyHashable) {
            self.value = value
        }
    }

    /// What an item is known by.
    package enum Identity: Hashable, Sendable {
        /// Something no other item of the list has: a link's address, or a row's position.
        case unique(String)
        /// Its text, which other items may have too, and the element it was read from when that
        /// stays the same from read to read.
        case text(String, Key? = nil)
    }

    private struct Item: Hashable {
        var text: String
        var key: Key?
    }

    /// The unique identities taken so far.
    private var unique: Set<String> = []
    /// The items known by their text that were taken so far, in the order they were.
    private var taken: [Item] = []
    /// Where in `taken` the items of the last read are, in the order they were read.
    private var window: [Int] = []

    /// Most items on either side that are compared one with every other.
    private static let comparisonLimit = 1500

    package init() {}

    /// Whether nothing has been taken.
    package var isEmpty: Bool { unique.isEmpty && taken.isEmpty }

    /// Which items of a read, given in the list's order, haven't been taken yet.
    package func unseen(in read: [Identity]) -> [Bool] {
        placements(of: read).map { $0 == .new }
    }

    /// Takes the first `count` items of a read, leaving the ones after them to a later one.
    package mutating func take(_ read: [Identity], first count: Int) {
        var shown: [Int] = []
        for (identity, placement) in zip(read, placements(of: read).prefix(count)) {
            switch (identity, placement) {
            case (.unique(let name), _):
                unique.insert(name)
            case (.text, .again), (.text, .known(nil)):
                continue
            case (.text(let text, let key), .known(let position?)):
                taken[position] = Item(text: text, key: key)
                shown.append(position)
            case (.text(let text, let key), .new):
                shown.append(taken.count)
                taken.append(Item(text: text, key: key))
            }
        }
        if !shown.isEmpty { window = shown }
    }

    /// What an item of a read is.
    private enum Placement: Equatable {
        case new
        /// Already taken, at this position in `taken`; nil for one known by a unique identity.
        case known(Int?)
        /// The same element as one before it in the same read.
        case again
    }

    private func placements(of read: [Identity]) -> [Placement] {
        var placements = Array(repeating: Placement.new, count: read.count)
        var items: [Item] = []
        var indices: [Int] = []
        var uniqueNow: Set<String> = []
        var keysNow: Set<Item> = []
        for (index, identity) in read.enumerated() {
            switch identity {
            case .unique(let name):
                if unique.contains(name) {
                    placements[index] = .known(nil)
                } else if !uniqueNow.insert(name).inserted {
                    placements[index] = .again
                }
            case .text(let text, let key):
                let item = Item(text: text, key: key)
                guard key == nil || keysNow.insert(item).inserted else {
                    placements[index] = .again
                    continue
                }
                items.append(item)
                indices.append(index)
            }
        }
        for (item, position) in positions(of: items).enumerated() {
            if let position { placements[indices[item]] = .known(position) }
        }
        return placements
    }

    /// Where in `taken` each of `items` is; nil for the ones that aren't there. They are compared
    /// with the last read's items first, then with what was taken before and after those; in a
    /// list that has put its items in another order, by their elements first.
    private func positions(of items: [Item]) -> [Int?] {
        guard !taken.isEmpty, !items.isEmpty else { return Array(repeating: nil, count: items.count) }
        if isReordered(items) { return positionsByElement(of: items) }
        var found = align(window, with: items[...])
        guard let first = found.firstIndex(where: { $0 != nil }), let last = found.lastIndex(where: { $0 != nil }),
              let start = found[first], let end = found[last] else {
            let earlier = align(Array(taken.indices), with: items[...])
            let known = earlier.compactMap(\.self).count
            return known > 1 && known * 2 >= items.count ? earlier : found
        }
        let shown = Set(window)
        if first > 0 {
            found.replaceSubrange(..<first, with: align((0..<start).filter { !shown.contains($0) }, with: items[..<first]))
        }
        if last < items.count - 1 {
            let later = (end + 1..<max(taken.count, end + 1)).filter { !shown.contains($0) }
            found.replaceSubrange((last + 1)..., with: align(later, with: items[(last + 1)...]))
        }
        return found
    }

    /// `align` of the items at `positions` in `taken` with `items`, as positions in `taken`.
    private func align(_ positions: [Int], with items: ArraySlice<Item>) -> [Int?] {
        Self.align(positions.map { taken[$0] }, with: Array(items)).map { $0.map { positions[$0] } }
    }

    /// Whether the items the last read has in common with this one, by element and text, come in
    /// another order now. Only texts that occur once in each are looked at, and a list that shows
    /// other texts in as many of its elements is using them again and not sorting its items.
    private func isReordered(_ items: [Item]) -> Bool {
        let before = window.map { taken[$0] }
        func once(_ items: [Item]) -> [String: Item] {
            Dictionary(grouping: items, by: \.text).compactMapValues { $0.count == 1 ? $0[0] : nil }
        }
        let (onceBefore, onceNow) = (once(before), once(items))
        let places = Dictionary(before.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let common = items.compactMap { item -> Int? in
            guard item.key != nil, onceNow[item.text] == item, onceBefore[item.text] == item else { return nil }
            return places[item]
        }
        guard zip(common, common.dropFirst()).contains(where: { $0 > $1 }) else { return false }
        let texts = Dictionary(before.compactMap { item in item.key.map { ($0, item.text) } }, uniquingKeysWith: { first, _ in first })
        let reused = items.filter { item in item.key.flatMap { texts[$0] }.map { $0 != item.text } ?? false }.count
        return common.count > reused
    }

    /// Where in `taken` each of `items` is in a list that changed its order: the same element with
    /// the same text wherever it was, and the rest compared in order with what is left of the
    /// last read.
    private func positionsByElement(of items: [Item]) -> [Int?] {
        let places = Dictionary(taken.enumerated().map { ($1, $0) }, uniquingKeysWith: { _, last in last })
        var found = items.map { $0.key == nil ? nil : places[$0] }
        let used = Set(found.compactMap(\.self))
        let rest = items.indices.filter { found[$0] == nil }
        for (index, position) in zip(rest, align(window.filter { !used.contains($0) }, with: rest.map { items[$0] }[...])) { found[index] = position }
        return found
    }

    /// Which of `before` each of `now` is, in order: the longest end of `before` that `now`
    /// starts with, as a list scrolled down gives, or else the most items both have in the same
    /// order. An element read both times is only ever itself. Items matched by their text alone
    /// don't count when more items than that are gone from the end of `before`.
    private static func align(_ before: [Item], with now: [Item]) -> [Int?] {
        guard !before.isEmpty, !now.isEmpty else { return Array(repeating: nil, count: now.count) }
        let keysBefore = Set(before.filter { $0.key != nil })
        let keysNow = Set(now.filter { $0.key != nil })
        func isSame(_ old: Item, _ new: Item) -> Bool {
            guard old.text == new.text else { return false }
            return old.key == new.key || old.key == nil || new.key == nil || (!keysNow.contains(old) && !keysBefore.contains(new))
        }
        for length in stride(from: min(before.count, now.count), to: 0, by: -1) {
            let start = before.count - length
            if (0..<length).allSatisfy({ isSame(before[start + $0], now[$0]) }) {
                return now.indices.map { $0 < length ? start + $0 : nil }
            }
        }
        let skipped = max(0, before.count - comparisonLimit)
        let old = before[skipped...]
        let new = now.prefix(comparisonLimit)
        let width = new.count + 1
        var lengths = Array(repeating: 0, count: (old.count + 1) * width)
        for (row, item) in old.enumerated() {
            for (column, other) in new.enumerated() {
                lengths[(row + 1) * width + column + 1] = isSame(item, other)
                    ? lengths[row * width + column] + 1
                    : max(lengths[row * width + column + 1], lengths[(row + 1) * width + column])
            }
        }
        var found: [Int?] = Array(repeating: nil, count: now.count)
        var (row, column) = (old.count, new.count)
        while row > 0, column > 0 {
            let here = lengths[row * width + column]
            if lengths[row * width + column - 1] == here {
                column -= 1
            } else if lengths[(row - 1) * width + column] == here {
                row -= 1
            } else {
                found[column - 1] = skipped + row - 1
                (row, column) = (row - 1, column - 1)
            }
        }
        let matched = found.enumerated().compactMap { index, position in position.map { (new: now[index], old: before[$0], at: $0) } }
        guard let last = matched.last?.at, !matched.contains(where: { $0.new.key != nil && $0.new.key == $0.old.key }) else { return found }
        return before.count - 1 - last > matched.count ? Array(repeating: nil, count: now.count) : found
    }
}
