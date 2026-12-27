import Foundation
import HarnessProtocol

/// What the window's pages say, worked out from the helper's state.
enum PageTexts {
    /// Home's heading and the line under it: whether the desktop lets Otto work.
    static func readiness(_ tower: TowerState) -> (title: String, detail: String) {
        let missing = tower.missing.map(\.name)
        guard !missing.isEmpty else { return ("\(tower.appName) is ready", "Your desktop allows all it needs") }
        return ("\(tower.appName) needs \(missing.count == 1 ? "one permission" : "\(missing.count) permissions")", "Missing: \(missing.joined(separator: ", "))")
    }

    /// How many agents are at work, for the mark beside Home's heading; nil for none.
    static func driving(_ tower: TowerState) -> String? {
        let count = tower.sessions.filter { !$0.stopped }.count
        return count == 0 || tower.allStopped ? nil : "\(count) driving"
    }

    /// The number on Home's card for steps.
    static func steps(_ state: TowerWindowState) -> String { state.stepsToday.map { $0.formatted() } ?? "–" }

    /// The number on Home's card for rules: the apps agents are kept out of and the kinds of step the user
    /// is asked about, or one for being asked about all.
    static func rules(_ state: TowerWindowState) -> String {
        let asked = state.tower.rules.map { $0.mode == "chosen" ? $0.kinds.count : $0.mode == "everything" ? 1 : 0 } ?? 0
        let count = asked + state.apps.blocked.count + state.apps.readOnly.count
        return count == 0 ? "None" : count.formatted()
    }

    /// The apps agents are kept out of, and how.
    static func apps(_ apps: TowerWindowState.Apps) -> [(name: String, how: String)] {
        apps.blocked.map { ($0, "Hidden from agents") } + apps.readOnly.map { ($0, "Read only") }
    }

    /// When an agent was allowed, with the year only when it isn't this one.
    static func allowed(_ agent: TowerState.Paired, now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = Calendar.current.isDate(agent.allowedAt, equalTo: now, toGranularity: .year) ? "d MMM" : "d MMM yyyy"
        return "Allowed \(formatter.string(from: agent.allowedAt))"
    }

    /// The time of a step, with the day when that isn't today.
    static func time(_ date: Date, now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = Calendar.current.isDate(date, inSameDayAs: now) ? "HH:mm" : "d MMM HH:mm"
        return formatter.string(from: date)
    }

    /// The line under what an agent did last: when, how many steps and for how long.
    static func progress(_ session: TowerState.Session) -> String {
        let when = session.stopped ? "stopped" : isActing(session) ? "now" : ago(session.quietFor)
        return "\(when) · step \(session.steps) · \(clock(session.runningFor))"
    }

    /// Whether an agent acted in the last ten seconds and isn't stopped.
    static func isActing(_ session: TowerState.Session) -> Bool { session.quietFor < 10 && !session.stopped }

    /// "now", "12 s ago", "3 min ago".
    static func ago(_ seconds: Double) -> String {
        if seconds < 5 { return "now" }
        if seconds < 60 { return "\(Int(seconds)) s ago" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        return "\(Int(seconds / 3600)) h ago"
    }

    /// "mm:ss", or "h:mm:ss" past an hour.
    static func clock(_ seconds: Double) -> String {
        let total = Int(seconds)
        let (hours, minutes, rest) = (total / 3600, total % 3600 / 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%02d:%02d", minutes, rest)
    }
}
