import Foundation
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessLinuxHelper

/// Who gets in as the talk bar.
struct BarPassTests {
    private static let program = "/opt/example/otto-tower"

    private static func caller(_ pid: Int32, _ path: String = program) -> CallerIdentity {
        let process = ProcessSnapshot(pid: pid, parentPID: 1, path: path, arguments: [path])
        return CallerIdentity(displayName: "Unknown process", key: "test", chain: [process])
    }

    private let bar = caller(500)
    private let control = ConnectionState()
    private let person = ConnectionState()

    private static func pass() -> BarPass { BarPass(pid: 500, executable: program, token: "token") }

    @Test func theBarsConnectionsBecomeThePersonsOnlyWithATicket() throws {
        var pass = Self.pass()
        try pass.join("token", as: .control, caller: bar, connection: control)
        #expect(!control.isPersons)
        let ticket = try pass.ticket(caller: bar, connection: control)
        #expect(ticket != "token")
        try pass.join(ticket, as: .person, caller: bar, connection: person)
        #expect(person.isPersons)
        #expect(!control.isPersons)
    }

    @Test func aTokenAndATicketCountOnce() throws {
        var pass = Self.pass()
        try pass.join("token", as: .control, caller: bar, connection: control)
        #expect(throws: RPCError.self) { try pass.join("token", as: .control, caller: bar, connection: person) }
        #expect(throws: RPCError.self) { try pass.join("token", as: .person, caller: bar, connection: person) }
        let ticket = try pass.ticket(caller: bar, connection: control)
        try pass.join(ticket, as: .listening, caller: bar, connection: ConnectionState())
        #expect(throws: RPCError.self) { try pass.join(ticket, as: .person, caller: bar, connection: person) }
        #expect(!person.isPersons)
    }

    @Test func aWrongTokenIsRefusedAndTheTokenIsNoTicket() throws {
        var pass = Self.pass()
        #expect(throws: RPCError.self) { try pass.join("wrong", as: .control, caller: bar, connection: control) }
        #expect(throws: RPCError.self) { try pass.join("token", as: .person, caller: bar, connection: person) }
        #expect(!person.isPersons)
        try pass.join("token", as: .control, caller: bar, connection: control)
    }

    @Test func noOtherProcessGetsInOrUsesASecretUp() throws {
        var pass = Self.pass()
        let others = [
            Self.caller(501), Self.caller(500, "/usr/bin/python3"), CallerIdentity(displayName: "Nobody", key: "test", chain: []), CallerIdentity.person,
        ]
        for other in others {
            #expect(throws: RPCError.self) { try pass.join("token", as: .control, caller: other, connection: person) }
        }
        try pass.join("token", as: .control, caller: bar, connection: control)
        let ticket = try pass.ticket(caller: bar, connection: control)
        for other in others {
            #expect(throws: RPCError.self) { try pass.join(ticket, as: .person, caller: other, connection: person) }
            #expect(throws: RPCError.self) { try pass.ticket(caller: other, connection: control) }
        }
        #expect(!person.isPersons)
        try pass.join(ticket, as: .person, caller: bar, connection: person)
    }

    @Test func onlyTheFirstConnectionGetsTickets() throws {
        var pass = Self.pass()
        #expect(throws: RPCError.self) { try pass.ticket(caller: bar, connection: control) }
        try pass.join("token", as: .control, caller: bar, connection: control)
        #expect(throws: RPCError.self) { try pass.ticket(caller: bar, connection: person) }
        for _ in 0..<BarPass.mostTickets { _ = try pass.ticket(caller: bar, connection: control) }
        #expect(throws: RPCError.self) { try pass.ticket(caller: bar, connection: control) }
    }

    @Test func aTicketEndsWithTheBarItWasFor() throws {
        var pass = Self.pass()
        try pass.join("token", as: .control, caller: bar, connection: control)
        let ticket = try pass.ticket(caller: bar, connection: control)
        var next = BarPass(pid: 502, executable: Self.program, token: "another")
        #expect(throws: RPCError.self) { try next.join(ticket, as: .person, caller: Self.caller(502), connection: person) }
        #expect(throws: RPCError.self) { try next.join("token", as: .control, caller: Self.caller(502), connection: person) }
        #expect(!person.isPersons)
    }

    @Test func whatTheBarWaitsForGoesToItsListeningConnectionAlone() throws {
        var pass = Self.pass()
        let listening = ConnectionState()
        try pass.join("token", as: .control, caller: bar, connection: control)
        try pass.join(try pass.ticket(caller: bar, connection: control), as: .listening, caller: bar, connection: listening)
        try pass.checkListener(bar, listening)
        #expect(throws: RPCError.self) { try pass.checkListener(bar, control) }
        #expect(throws: RPCError.self) { try pass.checkListener(Self.caller(501), listening) }
        #expect(throws: RPCError.self) { try pass.checkControl(bar, listening) }
    }

    @Test func whatCarriesASecretIsNeverJournaled() {
        let carrying = [TowerTalkMethod.name, TowerBarJoinMethod.name, TowerBarTicketMethod.name, TowerBarMethod.name, TowerBarSayMethod.name, TowerAnswerMethod.name, TowerRulesMethod.name, TowerPracticeMethod.name, TowerPointedMethod.name]
        #expect(Journal.skipped.isSuperset(of: carrying))
        #expect(!Journal.skipped.contains(TalkOpenMethod.name))
    }

    @Test func secretsDifferAndRefusalsDontNameThem() {
        #expect(BarPass.secret() != BarPass.secret())
        #expect(!BarPass.refusal.message.contains("token"))
    }
}
