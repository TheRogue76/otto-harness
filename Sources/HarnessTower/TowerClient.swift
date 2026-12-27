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

    /// Takes what the helper gave this process out of its environment, which the user's tools get when it
    /// starts one.
    static func forgetSecrets() {
        for name in ["TOWER_TOKEN", "TOWER_SOCKET", "TOWER_WINDOW"] { unsafe unsetenv(HarnessProduct.environmentVariable(name)) }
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

    /// Reads what the app's window shows, then hands it to `done` on GTK's thread (nil when the helper
    /// didn't answer).
    func window(_ done: @escaping (TowerWindowState?) -> Void) {
        let callback = GtkThread(done)
        queue.async {
            let state = try? self.call(TowerWindowMethod.self, .init(token: self.token))
            Gtk.onMain { callback.value(state) }
        }
    }

    /// Changes what shows on screen while agents work.
    func change(_ onScreen: TowerWindowState.OnScreen) {
        queue.async { _ = try? self.call(TowerOnScreenMethod.self, .init(token: self.token, onScreen: onScreen)) }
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
    /// Asks the helper something on a connection of its own, since the desktop may ask the user first, then
    /// hands its answer to `done` on GTK's thread, or nil when it gave none.
    private func ask<M: RPCMethod>(_ method: M.Type, _ params: M.Params, _ done: @escaping (M.Result?) -> Void) where M.Params: Sendable, M.Result: Sendable {
        let callback = GtkThread(done)
        talking.async { [socket, variant] in
            let result = try? HarnessConnection.connect(socketPath: socket, variant: variant).call(method, params, timeout: 320)
            Gtk.onMain { callback.value(result) }
        }
    }

    /// Changes the talk bar's settings or opens it, then hands on what went wrong, if anything.
    func talk(_ params: TowerTalkMethod.Params, _ done: @escaping (String?) -> Void = { _ in }) {
        ask(TowerTalkMethod.self, params) { done($0 == nil ? "\(HarnessProduct.displayName) didn't answer, so nothing was changed." : $0?.problem) }
    }

    /// Waits for the next thing that happens to the shortcut's keys while the user practises, or ends that.
    func practise(isOver: Bool, _ done: @escaping (TowerPracticeMethod.Result?) -> Void) {
        ask(TowerPracticeMethod.self, .init(token: token, isOver: isOver), done)
    }

    /// Asks for the models at `address`, with a key the user typed or the one that is kept.
    func models(at address: String, key: String?, isAsked: Bool, _ done: @escaping (TowerModelsMethod.Result) -> Void) {
        ask(TowerModelsMethod.self, .init(token: token, address: address, key: key, isAsked: isAsked)) {
            done($0 ?? .init(problem: "\(HarnessProduct.displayName) didn't answer. Try again."))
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
