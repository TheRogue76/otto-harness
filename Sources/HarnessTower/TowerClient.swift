import Foundation
import HarnessClient
import HarnessProtocol

/// Talks to the helper that started the panel, on a queue of its own so GTK's thread never
/// waits on the socket; answers come back on GTK's thread.
final class TowerClient: @unchecked Sendable {
    let token: String
    let socket: String
    let variant: HarnessVariant
    private let queue = DispatchQueue(label: "tower.client")
    private let talking = DispatchQueue(label: "tower.talk", attributes: .concurrent)
    private var connection: HarnessConnection?

    init?(environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard let token = HarnessProduct.environmentValue("TOWER_TOKEN", in: environment), let socket = HarnessProduct.environmentValue("TOWER_SOCKET", in: environment) else { return nil }
        self.token = token
        self.socket = socket
        variant = HarnessVariant(rawValue: HarnessProduct.environmentValue("VARIANT", in: environment) ?? "") ?? .release
    }

    private func call<M: RPCMethod>(_ method: M.Type, _ params: M.Params, timeout: TimeInterval = 10) throws -> M.Result {
        do {
            let open = try connection ?? HarnessConnection.connect(socketPath: socket, variant: variant)
            connection = open
            return try open.call(method, params, timeout: timeout)
        } catch {
            connection = nil
            throw error
        }
    }

    /// Reads the helper's state, then hands it to `done` on GTK's thread (nil when the helper
    /// didn't answer).
    func state(_ done: @escaping (TowerState?) -> Void) {
        let callback = GtkThread(done)
        queue.async {
            let state = try? self.call(TowerStateMethod.self, .init(token: self.token))
            Gtk.onMain { callback.value(state) }
        }
    }

    /// Waits for what the helper wants the marker app to show next, then hands it to `done` on
    /// GTK's thread: empty when there was nothing for a while, or an error when the helper didn't
    /// answer.
    func next(_ done: @escaping (Result<TowerMarkMethod.Result, any Error>) -> Void) {
        let callback = GtkThread(done)
        queue.async {
            let result = Result { try self.call(TowerMarkMethod.self, .init(token: self.token), timeout: 40) }
            Gtk.onMain { callback.value(result) }
        }
    }

    /// Tells the helper the user's answer to a question, on a connection of its own.
    func answer(_ id: Int, isYes: Bool) {
        talking.async { [socket, variant, token] in
            _ = try? HarnessConnection.connect(socketPath: socket, variant: variant).call(TowerAnswerMethod.self, .init(token: token, id: id, isYes: isYes), timeout: 10)
        }
    }

    /// Tells the helper that a step of pointing something out is done, on a connection of its own.
    func pointed(_ id: Int, _ stage: TowerMarkMethod.Pointing.Stage, note: Size? = nil) {
        talking.async { [socket, variant, token] in
            let done = TowerPointedMethod.Params(token: token, id: id, stage: stage, note: note)
            _ = try? HarnessConnection.connect(socketPath: socket, variant: variant).call(TowerPointedMethod.self, done, timeout: 10)
        }
    }

    /// Changes the user's rules, then calls `done` on GTK's thread.
    func set(_ rules: TowerState.Rules, _ done: @escaping () -> Void) {
        let callback = GtkThread(done)
        queue.async {
            _ = try? self.call(TowerRulesMethod.self, .init(token: self.token, rules: rules))
            Gtk.onMain { callback.value() }
        }
    }

    /// Asks the helper to do something for the user, then calls `done` on GTK's thread.
    func act(_ action: TowerActionMethod.Action, key: String? = nil, _ done: @escaping () -> Void = {}) {
        let callback = GtkThread(done)
        queue.async {
            _ = try? self.call(TowerActionMethod.self, .init(token: self.token, action: action, key: key))
            Gtk.onMain { callback.value() }
        }
    }
}

extension TowerClient {
    /// Changes the talk bar's settings or opens it, on a connection of its own since the desktop may ask
    /// the user first, then hands on what went wrong, if anything, on GTK's thread.
    func talk(_ params: TowerTalkMethod.Params, _ done: @escaping (String?) -> Void = { _ in }) {
        let callback = GtkThread(done)
        talking.async { [socket, variant] in
            var problem: String?
            do {
                problem = try HarnessConnection.connect(socketPath: socket, variant: variant).call(TowerTalkMethod.self, params, timeout: 320).problem
            } catch {
                problem = "\(HarnessProduct.displayName) didn't answer, so nothing was changed."
            }
            Gtk.onMain { [problem] in callback.value(problem) }
        }
    }
}

/// Something made on GTK's thread and only used there, carried through the client's queue.
final class GtkThread<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}
