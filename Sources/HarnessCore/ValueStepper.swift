import Foundation

/// Takes a slider or stepper to a value one step at a time, for one whose value can't be set.
package struct ValueStepper {
    /// Which way a step goes.
    package enum Direction: Sendable {
        case up, down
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
    /// `settled` returns the value once the steps sent have shown in it, or stays the same.
    package func run(
        read: () async -> Double?, step: (Direction) async throws -> Void, settled: (Double) async -> Double?
    ) async throws -> Double? {
        guard var value = await read() else { return nil }
        var size: Double?
        while !isThere(value), Date() < deadline {
            let direction: Direction = value < goal ? .up : .down
            let fit = size.map { Int(bounded: ((goal - value).magnitude / $0).rounded(.down)) } ?? 1
            let steps = min(max(fit, 1), burst)
            for _ in 0..<steps { try await step(direction) }
            guard let next = await settled(value) else { return nil }
            let moved = (next - value).magnitude
            guard moved > 0, (next > value) == (direction == .up) else { return next }
            if size == nil { size = moved }
            if !isThere(next), (next > goal) != (value > goal) {
                guard steps == 1 else {
                    value = next
                    size = nil
                    continue
                }
                if (next - goal).magnitude <= (value - goal).magnitude { return next }
                try await step(direction == .up ? .down : .up)
                return await settled(next)
            }
            value = next
        }
        return value
    }

    private func isThere(_ value: Double) -> Bool {
        SetValue.isClose(value, goal)
    }
}
