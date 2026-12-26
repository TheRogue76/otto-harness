import Foundation
import HarnessProtocol

/// Makes helper calls: the connection in practice, a fake in tests.
public protocol HarnessCalling: AnyObject {
    func call<M: RPCMethod>(_ method: M.Type, _ params: M.Params, timeout: TimeInterval?) throws -> M.Result

    /// Whether notifications that arrive while a response is awaited are kept.
    var keepsNotifications: Bool { get set }
    /// The id of the request sent last.
    var lastRequestID: Int? { get }
    /// The next notification within `timeout` seconds; nil when none arrives in time.
    func nextNotification(timeout: TimeInterval?) throws -> RPCNotification?
    /// The notifications that arrived while a response was awaited, oldest first.
    func takeQueuedNotifications() -> [RPCNotification]
}

extension HarnessCalling {
    /// Makes a call that takes as long as the caller waits when it isn't told.
    func call<M: RPCMethod>(_ method: M.Type, _ params: M.Params) throws -> M.Result {
        try call(method, params, timeout: nil)
    }
}

/// A caller that hears of nothing but the answers to its calls.
extension HarnessCalling {
    public var keepsNotifications: Bool {
        get { false }
        set {}
    }

    public var lastRequestID: Int? { nil }

    public func nextNotification(timeout: TimeInterval?) throws -> RPCNotification? { nil }

    public func takeQueuedNotifications() -> [RPCNotification] { [] }
}

extension HarnessConnection: HarnessCalling {}
