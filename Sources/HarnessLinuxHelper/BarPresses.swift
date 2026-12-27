import Foundation

/// The presses of the bar's shortcut. Where a compositor starts a command for each, what tells that the keys
/// came up can be there before what tells that they went down.
struct BarPresses {
    /// How many there have been.
    private(set) var count = 0
    private var down: (number: Int, at: Double)?
    private var lastUp = -Double.infinity

    /// The time as `at` counts it, in milliseconds.
    static var now: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000 }

    /// Takes in that the keys went down, and gives the press its number.
    mutating func press(at time: Double = now) -> Int {
        count += 1
        down = time > lastUp ? (count, time) : nil
        return count
    }

    /// Takes in that they came up, and says which press that ended.
    mutating func release(at time: Double = now) -> Int? {
        lastUp = max(lastUp, time)
        guard let down, down.at <= time else { return nil }
        self.down = nil
        return down.number
    }

    /// For how many milliseconds the keys of a press have been down; nil once they came up.
    func held(_ number: Int, at time: Double = now) -> Double? {
        down.flatMap { $0.number == number ? max(0, time - $0.at) : nil }
    }
}
