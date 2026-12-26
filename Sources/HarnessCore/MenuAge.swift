import Foundation
import Synchronization

/// How old what an app says of its menus may be. An app looks a menu over for accessibility once a
/// second at most, and what an item shows and does is as it was at the last look: choosing Bold
/// again within that second makes text bold that already is.
public final class MenuAge: Sendable {
    public static let shared = MenuAge()

    /// How long an app goes by its last look at a menu.
    static let lifetime: Duration = .seconds(1)
    /// What is allowed for the app keeping its time a little differently.
    static let margin: Duration = .milliseconds(30)

    /// A menu of an app or an item in one, by the titles that lead to it.
    public struct Place: Hashable, Sendable {
        public var app: Int32
        public var path: [String]

        public init(app: Int32, path: [String]) {
            (self.app, self.path) = (app, path)
        }

        /// The menu an item is in.
        public var menu: Place { Place(app: app, path: path.dropLast()) }
    }

    /// What an item shows of its state.
    public struct ItemState: Equatable, Sendable {
        public var isEnabled: Bool
        public var mark: String?

        public init(isEnabled: Bool, mark: String?) {
            (self.isEnabled, self.mark) = (isEnabled, mark)
        }
    }

    /// An item that was chosen, how it was then, and until when it may go on showing and doing what
    /// it did.
    public struct Behind: Equatable, Sendable {
        public var item: Place
        public var state: ItemState
        public var until: ContinuousClock.Instant
    }

    /// Between when and when the app last looked a menu over, which isn't told: a request that brings
    /// it about can wait for the app a while, and a menu that is about old enough may be looked over
    /// or not.
    fileprivate struct Look: Sendable {
        var earliest: ContinuousClock.Instant
        var latest: ContinuousClock.Instant
    }

    /// A read of a menu under way.
    public struct Reading: Sendable {
        /// Whether what it gives is sure to be of now.
        public var isNew: Bool
        fileprivate var menu: Place
        fileprivate var look: Look?
        fileprivate var mayBeNew: Bool
        fileprivate var began: ContinuousClock.Instant
    }

    private struct Known {
        var looked: [Place: Look] = [:]
        var chosen: [Place: (at: ContinuousClock.Instant, state: ItemState)] = [:]
        /// The items that are the same after they were chosen, such as Bigger.
        var steady: Set<Place> = []
    }

    private let known = Mutex(Known())

    public init() {}

    /// Begins to read `menu`; `ended` is to be called when it has been read.
    public func began(_ menu: Place, now: ContinuousClock.Instant = .now) -> Reading {
        let look = known.withLock { $0.looked[menu] }
        return Reading(
            isNew: look.map { now - $0.latest >= Self.lifetime + Self.margin } ?? true, menu: menu, look: look,
            mayBeNew: look.map { now - $0.earliest >= Self.lifetime - Self.margin } ?? true, began: now
        )
    }

    /// Ends a read, and says until when the app goes by what it gave.
    @discardableResult
    public func ended(_ reading: Reading, now: ContinuousClock.Instant = .now) -> ContinuousClock.Instant {
        var look = reading.look ?? Look(earliest: reading.began, latest: now)
        if reading.mayBeNew { look = Look(earliest: reading.isNew ? reading.began : look.earliest, latest: now) }
        known.withLock { known in
            if known.looked.count > 500 { known.looked = known.looked.filter { now - $0.value.latest < Self.lifetime } }
            known.looked[reading.menu] = look
        }
        return look.latest + Self.lifetime + Self.margin
    }

    /// Notes that `menu` was seen to have been looked over just now.
    public func refreshed(_ menu: Place, now: ContinuousClock.Instant = .now) {
        known.withLock { $0.looked[menu] = Look(earliest: now, latest: now) }
    }

    /// Notes that an item was chosen while it was in `state`.
    public func chose(_ item: Place, in state: ItemState, now: ContinuousClock.Instant = .now) {
        known.withLock { known in
            if known.chosen.count > 500 { (known.chosen, known.steady) = ([:], []) }
            known.chosen[item] = (now, state)
        }
    }

    /// The items of `menu` that were chosen since the app looked it over, and may differ by now.
    public func behind(in menu: Place, now: ContinuousClock.Instant = .now) -> [Behind] {
        known.withLock { known in
            guard let look = known.looked[menu], now < look.latest + Self.lifetime + Self.margin else { return [] }
            return known.chosen.compactMap { item, choice in
                guard item.menu == menu, choice.at >= look.earliest, !known.steady.contains(item) else { return nil }
                return Behind(item: item, state: choice.state, until: look.latest + Self.lifetime + Self.margin)
            }
        }
    }

    /// Learns from an item found in `state` whether choosing it changes it, once the app has looked
    /// its menu over since.
    public func found(_ item: Place, in state: ItemState) {
        known.withLock { known in
            guard let choice = known.chosen[item], let look = known.looked[item.menu], look.earliest > choice.at else { return }
            known.chosen[item] = nil
            if state == choice.state { known.steady.insert(item) } else { known.steady.remove(item) }
        }
    }
}
