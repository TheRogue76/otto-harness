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
    /// The items known by their text that were taken so far, in the list's order.
    private var taken: [Item] = []
    /// Where in `taken` the items of the last read are.
    private var window = 0..<0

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
        let placements = placements(of: read).prefix(count)
        var next = placements.lazy.compactMap(\.position).first ?? window.upperBound
        var first: Int?
        var inserted = 0
        for (identity, placement) in zip(read, placements) {
            switch (identity, placement) {
            case (.unique(let name), _):
                unique.insert(name)
            case (.text, .again), (.text, .known(nil)):
                continue
            case (.text(let text, let key), .known(let position?)):
                let position = position + inserted
                taken[position] = Item(text: text, key: key)
                first = first ?? position
                next = position + 1
            case (.text(let text, let key), .new):
                taken.insert(Item(text: text, key: key), at: next)
                first = first ?? next
                next += 1
                inserted += 1
            }
        }
        if let first { window = first..<next }
    }

    /// What an item of a read is.
    private enum Placement: Equatable {
        case new
        /// Already taken, at this position in `taken`; nil for one known by a unique identity.
        case known(Int?)
        /// The same element as one before it in the same read.
        case again

        var position: Int? {
            guard case .known(let position) = self else { return nil }
            return position
        }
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
    /// with the last read's items first, then with what was taken before and after those.
    private func positions(of items: [Item]) -> [Int?] {
        guard !taken.isEmpty, !items.isEmpty else { return Array(repeating: nil, count: items.count) }
        var found = Self.align(Array(taken[window]), with: items).map { $0.map { $0 + window.lowerBound } }
        guard let first = found.firstIndex(where: { $0 != nil }), let last = found.lastIndex(where: { $0 != nil }) else {
            let earlier = Self.align(taken, with: items)
            let known = earlier.compactMap(\.self).count
            return known > 1 && known * 2 >= items.count ? earlier : found
        }
        if first > 0, let end = found[first] {
            for (index, position) in Self.align(Array(taken[..<end]), with: Array(items[..<first])).enumerated() { found[index] = position }
        }
        if last < items.count - 1, let end = found[last] {
            for (index, position) in Self.align(Array(taken[(end + 1)...]), with: Array(items[(last + 1)...])).enumerated() {
                found[last + 1 + index] = position.map { $0 + end + 1 }
            }
        }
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
