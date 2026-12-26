import Foundation

/// The agent session whose request is being handled, for code that isn't given the request.
public enum RequestCaller {
    /// The session's instance key; nil outside a request.
    @TaskLocal public static var owner: String?
    /// What is to be done if the request fails; nil outside a request.
    @TaskLocal public static var failure: FailureSteps?
}

/// Steps a request leaves to be done if it fails, such as keeping what its answer would have told.
public final class FailureSteps: @unchecked Sendable {
    private let lock = NSLock()
    private var steps: [@Sendable () async -> Void] = []

    public init() {}

    /// Has `step` done if the request fails.
    public func add(_ step: @escaping @Sendable () async -> Void) {
        lock.withLock { steps.append(step) }
    }

    /// Does the steps, once.
    public func run() async {
        let steps = lock.withLock {
            defer { self.steps = [] }
            return self.steps
        }
        for step in steps { await step() }
    }
}
