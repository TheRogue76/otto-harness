import Foundation
import Glibc
import HarnessClient
import HarnessProtocol

/// The talk bar's connections to the helper that started it: the first, made with the bar's token,
/// tells the helper what the bar needs and gets tickets for the others, which wait for what the bar has
/// to do and carry the person's requests.
final class BarClient: @unchecked Sendable {
    let variant: HarnessVariant
    private let socket: String
    private let queue = DispatchQueue(label: "tower.bar.control", qos: .userInitiated)
    private let control: HarnessConnection

    /// The variables that tell the bar's app apart and let it in, which its own children don't get.
    private static let variables = ["TOWER_BAR", "TOWER_TOKEN", "TOWER_SOCKET"].map(HarnessProduct.environmentVariable)

    /// Nil when the helper didn't start this process, or doesn't let it in.
    init?(environment: [String: String] = ProcessInfo.processInfo.environment) {
        for name in Self.variables { unsafe unsetenv(name) }
        guard let token = HarnessProduct.environmentValue("TOWER_TOKEN", in: environment), let socket = HarnessProduct.environmentValue("TOWER_SOCKET", in: environment) else { return nil }
        self.socket = socket
        variant = HarnessVariant(rawValue: HarnessProduct.environmentValue("VARIANT", in: environment) ?? "") ?? .release
        guard let control = try? HarnessConnection.connect(socketPath: socket, variant: variant),
              (try? control.call(TowerBarJoinMethod.self, .init(secret: token, part: .control), timeout: 10)) != nil else { return nil }
        self.control = control
    }

    /// One more connection, let in with a ticket.
    private func connect(as part: TowerBarJoinMethod.Part) throws -> HarnessConnection {
        let ticket = try queue.sync { try control.call(TowerBarTicketMethod.self, .init(), timeout: 10).ticket }
        let made = try HarnessConnection.connect(socketPath: socket, variant: variant)
        _ = try made.call(TowerBarJoinMethod.self, .init(secret: ticket, part: part), timeout: 10)
        return made
    }

    /// A connection whose requests are the person's.
    func person() throws -> HarnessConnection { try connect(as: .person) }

    /// Hands on what the helper wants of the bar, on a thread of its own, until the helper is gone.
    func listen(_ take: @escaping @MainActor (TowerBarMethod.Result) -> Void, ended: @escaping @Sendable () -> Void) {
        Thread.detachNewThread { [self] in
            if let connection = try? connect(as: .listening) {
                while let result = try? connection.call(TowerBarMethod.self, .init(), timeout: 40) {
                    guard result != TowerBarMethod.Result() else { continue }
                    Task { @MainActor in take(result) }
                }
            }
            ended()
        }
    }

    /// Tells the helper something about an opening, and returns once it has dealt with it; says whether
    /// agents' keys are kept out for the bar then.
    @discardableResult
    func say(_ event: TowerBarSayMethod.Event, opening: Int) async -> Bool { await ask(event, opening: opening)?.isGuarded ?? false }

    /// Tells the helper something as `say` does, and returns all that it answers; nil when it doesn't.
    func ask(_ event: TowerBarSayMethod.Event, opening: Int) async -> TowerBarSayMethod.Result? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                continuation.resume(returning: try? control.call(TowerBarSayMethod.self, .init(event: event, opening: opening), timeout: 10))
            }
        }
    }
}
