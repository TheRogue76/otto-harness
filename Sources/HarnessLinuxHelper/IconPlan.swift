import Foundation

/// What can show the helper's icon.
enum IconHost: Sendable {
    /// GNOME's top bar, through Otto's Shell extension.
    case topBar
    /// A panel that shows tray icons.
    case tray
}

/// How a host took to being asked whether it shows icons.
enum IconAnswer: Sendable {
    /// It shows them.
    case ready
    /// It never will.
    case refused
    /// It didn't answer, or not well.
    case silent
}

/// Which icon there should be as hosts come and go: at most one, on the first host by preference that is there
/// and takes it.
struct IconPlan {
    /// A host as it last arrived. One that left and came back has forgotten the icon, so that is another place.
    struct Place: Equatable, Sendable {
        var host: IconHost
        var arrival: Int
    }

    /// What to do next.
    enum Step: Equatable {
        case show(Place)
        case takeAway
    }

    /// How long to wait after each time a host didn't answer; it is given up when it doesn't after the last.
    static let waits: [Duration] = [.milliseconds(500), .seconds(1), .seconds(2), .seconds(4)]

    private let preference: [IconHost]
    /// Where the icon was last shown, until it is taken away.
    private(set) var shown: Place?
    private var places: [IconHost: Place] = [:]
    private var arrivals = 0
    private var silences: [IconHost: Int] = [:]
    private var givenUp: Set<IconHost> = []

    init(preference: [IconHost]) {
        self.preference = preference
    }

    /// Takes in that a host has arrived, again or anew.
    mutating func arrived(_ host: IconHost) {
        arrivals += 1
        places[host] = Place(host: host, arrival: arrivals)
        silences[host] = nil
        givenUp.remove(host)
    }

    /// Takes in that a host has gone.
    mutating func left(_ host: IconHost) { places[host] = nil }

    /// Takes in that every host has gone.
    mutating func allLeft() { places = [:] }

    private var wanted: Place? { preference.lazy.filter { !givenUp.contains($0) }.compactMap { places[$0] }.first }

    /// What to do now, or nil when the icon is where it should be.
    var next: Step? {
        guard wanted != shown else { return nil }
        return wanted.map(Step.show) ?? .takeAway
    }

    /// Whether the icon should still go to `place`.
    func wants(_ place: Place) -> Bool { wanted == place }

    /// Takes in that the icon is shown at `place`, or nowhere.
    mutating func isShown(at place: Place?) { shown = place }

    /// Takes in that the host at `place` didn't take the icon, and says how long to wait before the next step.
    mutating func failed(_ place: Place, with answer: IconAnswer) -> Duration? {
        guard places[place.host] == place else { return nil }
        let before = silences[place.host] ?? 0
        silences[place.host] = before + 1
        if answer == .refused || before >= Self.waits.count {
            givenUp.insert(place.host)
            return nil
        }
        return Self.waits[before]
    }
}

/// Shows the icon on a host and takes it away.
@MainActor
protocol IconStage: AnyObject {
    /// Asks a host whether it shows icons, changing nothing.
    func ask(_ host: IconHost) async -> IconAnswer
    /// Shows the icon on a host; says whether that worked.
    func show(on host: IconHost) async -> Bool
    /// Takes the icon away wherever it is.
    func takeAway()
}

/// Keeps one icon on the right host while hosts come and go.
@MainActor
final class IconKeeper {
    /// How long hosts are left to come and go before the icon follows them.
    static let settling: Duration = .milliseconds(300)

    private var plan: IconPlan
    private unowned let stage: any IconStage
    private let pause: @MainActor (Duration) async -> Void
    private var isWorking = false

    init(preference: [IconHost], stage: any IconStage, pause: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }) {
        plan = IconPlan(preference: preference)
        self.stage = stage
        self.pause = pause
    }

    /// Takes in that a host has arrived or gone, and moves the icon once things have settled.
    func heard(_ host: IconHost, isThere: Bool) async {
        if isThere { plan.arrived(host) } else { plan.left(host) }
        await pause(Self.settling)
        await work()
    }

    /// Takes in that every host is gone.
    func lostAll() async {
        plan.allLeft()
        await work()
    }

    /// Does step after step until the icon is where it should be; only once at a time, since each looks again
    /// at what has changed meanwhile.
    private func work() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        while let step = plan.next {
            switch step {
            case .takeAway: takeAway()
            case .show(let place): await show(at: place)
            }
        }
    }

    private func takeAway() {
        guard plan.shown != nil else { return }
        stage.takeAway()
        plan.isShown(at: nil)
    }

    private func show(at place: IconPlan.Place) async {
        var answer = await stage.ask(place.host)
        guard plan.wants(place) else { return }
        if answer == .ready {
            takeAway()
            if await stage.show(on: place.host) { return plan.isShown(at: place) }
            answer = .silent
        }
        if let wait = plan.failed(place, with: answer) { await pause(wait) }
    }
}
