import Foundation
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessCore

private struct OpenGate: PairingGate {
    func isPaired(_ caller: CallerIdentity) async -> Bool { true }
    func requestApproval(for caller: CallerIdentity) async -> Bool { true }
}

struct RequestCallerTests {
    @Test(arguments: [true, false]) func whatAFailedRequestLeavesToBeDoneIsDoneOnce(fails: Bool) async {
        let done = Mutex<[String]>([])
        let router = Router(gate: OpenGate())
        router.register(AppsMethod.self) { _, _ in
            RequestCaller.failure?.add { done.withLock { $0.append(RequestCaller.owner ?? "nobody") } }
            #expect(RequestCaller.owner?.hasPrefix("test") == true)
            if fails { throw RPCError(code: RPCErrorCode.failed, message: "No.") }
            return AppsMethod.Result(apps: [])
        }
        let caller = CallerIdentity(displayName: "Test", key: "test", chain: [])
        let request = RPCRequest(id: 1, method: AppsMethod.name, params: .object(["includeBackground": .bool(false)]))
        _ = await router.handle(request, context: RequestContext(caller: caller))
        #expect(done.withLock { $0.count } == (fails ? 1 : 0))
    }
}
