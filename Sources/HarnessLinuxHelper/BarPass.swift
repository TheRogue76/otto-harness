import Foundation
import HarnessCore
import HarnessProtocol

/// What lets one bar process in: the token it was started with, which its first connection uses up, and
/// tickets for its others. Both count only from that process, running the program the helper started.
struct BarPass {
    let pid: Int32
    /// The program the helper started, with links followed.
    let executable: String
    private var token: String?
    private var tickets: Set<String> = []
    private weak var control: ConnectionState?
    private weak var listener: ConnectionState?

    /// How many tickets may be waiting to be used.
    static let mostTickets = 8

    init(pid: Int32, executable: String, token: String) {
        self.pid = pid
        self.executable = executable
        self.token = token
    }

    /// Something nobody can guess.
    static func secret() -> String { UUID().uuidString + UUID().uuidString }

    /// Whether the bar's first connection is there.
    var hasControl: Bool { control != nil }

    static let refusal = RPCError(code: RPCErrorCode.failed, message: "Only the bar the helper started may do that.")

    private func check(_ caller: CallerIdentity) throws {
        guard let peer = caller.chain.first, peer.pid == pid, URL(fileURLWithPath: peer.path).resolvingSymlinksInPath().path == executable else { throw Self.refusal }
    }

    /// Makes `connection` the `part` of the bar's it asks to be. Another process is refused before its
    /// secret is looked at, so it can't use one up.
    mutating func join(_ secret: String, as part: TowerBarJoinMethod.Part, caller: CallerIdentity, connection: ConnectionState) throws {
        try check(caller)
        if part == .control {
            guard let token, secret == token else { throw Self.refusal }
            self.token = nil
            control = connection
            return
        }
        guard tickets.remove(secret) != nil else { throw Self.refusal }
        if part == .listening { listener = connection } else { connection.becomePersons() }
    }

    /// A ticket for one more connection, asked for over the first.
    mutating func ticket(caller: CallerIdentity, connection: ConnectionState) throws -> String {
        try checkControl(caller, connection)
        guard tickets.count < Self.mostTickets else { throw Self.refusal }
        let made = Self.secret()
        tickets.insert(made)
        return made
    }

    /// Refuses all but the bar's first connection.
    func checkControl(_ caller: CallerIdentity, _ connection: ConnectionState) throws {
        try check(caller)
        guard control === connection else { throw Self.refusal }
    }

    /// Refuses all but the bar's listening connection.
    func checkListener(_ caller: CallerIdentity, _ connection: ConnectionState) throws {
        try check(caller)
        guard listener === connection else { throw Self.refusal }
    }
}
