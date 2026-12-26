import Foundation

/// Takes a slider or stepper to a value one step at a time, for one whose value can't be set.
package struct ValueStepper {
    /// Which way a step goes.
    package enum Direction: Sendable {
        case up, down

        /// The other way.
        var opposite: Direction { self == .up ? .down : .up }
    }

    /// The value to get to.
    package var goal: Double
    /// When to stop short of it.
    package var deadline: Date
    /// Most steps sent before the value is read again.
    package var burst = 50

    package init(goal: Double, deadline: Date) {
        self.goal = goal
        self.deadline = deadline
    }

    /// Steps until the value is `goal`, or as near to it as its steps and limits allow, and
    /// returns the value it ends at; nil when `read` gives none. `step` takes one step, and
    /// `settled` returns the value once the steps sent have shown in it, or stays the same. Once
    /// several steps together don't add up, it goes one at a time, and where the value wraps
    /// round to its other end it goes back to the nearest value it had. The deadline is checked
    /// before every step.
    package func run(
        read: () async -> Double?, step: (Direction) async throws -> Void, settled: (Double) async -> Double?
    ) async throws -> Double? {
        guard var value = await read() else { return nil }
        var size: Double?
        var goesSingly = false
        while !isThere(value), Date() < deadline {
            let direction: Direction = value < goal ? .up : .down
            let fit = goesSingly ? 1 : size.map { Int(bounded: ((goal - value).magnitude / $0).rounded(.down)) } ?? 1
            var steps = 0
            while steps < min(max(fit, 1), burst), steps == 0 || Date() < deadline {
                try await step(direction)
                steps += 1
            }
            guard let next = await settled(value) else { return nil }
            let sign: Double = direction == .up ? 1 : -1
            if steps > 1, let size, !SetValue.isClose(next, value + sign * size * Double(steps)) {
                goesSingly = true
                value = next
                continue
            }
            if next == value { return next }
            if (next > value) != (direction == .up) { return try await goBack(to: value, from: next, by: direction.opposite, step: step, settled: settled) }
            if size == nil { size = (next - value).magnitude }
            if !isThere(next), (next > goal) != (value > goal) {
                if (next - goal).magnitude <= (value - goal).magnitude { return next }
                try await step(direction.opposite)
                return await settled(next)
            }
            value = next
        }
        return value
    }

    /// Steps from `value`, where it wrapped round to, back to `nearest`, in at most three steps.
    private func goBack(
        to nearest: Double, from value: Double, by direction: Direction, step: (Direction) async throws -> Void, settled: (Double) async -> Double?
    ) async throws -> Double? {
        var value = value
        for _ in 0..<3 where !SetValue.isClose(value, nearest) {
            try await step(direction)
            guard let next = await settled(value) else { return nil }
            value = next
        }
        return value
    }

    private func isThere(_ value: Double) -> Bool {
        SetValue.isClose(value, goal)
    }
}
