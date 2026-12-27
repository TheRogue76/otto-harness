import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HarnessProtocol

/// A model behind an address: a company's, with the user's key, or a server on this computer or
/// network. It speaks Anthropic's form to Anthropic and OpenAI's to any other.
public final class ModelThinker: Thinker, @unchecked Sendable {
    public let name: String
    private let address: URL
    private let key: String
    private let model: String
    private let isAnthropic: Bool
    private let lock = NSLock()
    private var turns: [JSONValue] = []
    private var answer: Answer?
    private var lastUse = Date.distantPast

    /// A model at `address`, such as `https://api.openai.com/v1`. An address that isn't on this
    /// computer or network has to be https, since the key and the window's text go there.
    public init(address: String, key: String, model: String) throws {
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: typed.contains("://") ? typed : "https://\(typed)"), let host = url.host?.lowercased(), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else { throw ThinkerProblem("“\(address)” isn't an address. One looks like https://api.openai.com/v1 or http://127.0.0.1:8000/v1.") }
        guard scheme == "https" || Self.isNear(host) else { throw ThinkerProblem("\(host) isn't on this computer or network, so its address has to start with https.") }
        guard !model.isEmpty else { throw ThinkerProblem("Say which model to use at \(host).") }
        isAnthropic = host == "anthropic.com" || host.hasSuffix(".anthropic.com")
        self.address = url.appendingPathComponent(isAnthropic ? "messages" : "chat/completions")
        (self.key, self.model, name) = (key, model, model)
    }

    /// Whether `host` is this computer or one on the user's own network.
    static func isNear(_ host: String) -> Bool {
        if ["localhost", "::1", "[::1]"].contains(host) || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4, host.split(separator: ".").count == 4 else { return false }
        return parts[0] == 127 || parts[0] == 10 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1]))
    }

    /// The names of the models at `address`, once the key is known to be accepted.
    public static func models(address: String, key: String) async throws -> [String] {
        let thinker = try ModelThinker(address: address, key: key, model: "any")
        if thinker.address.host == "openrouter.ai" { _ = try await thinker.get("key") }
        let names = modelNames(in: try await thinker.get("models"))
        guard !names.isEmpty else { throw ThinkerProblem("\(thinker.address.host ?? address) lists no models.") }
        return names
    }

    /// What is at `path` beside the one requests go to.
    private func get(_ path: String) async throws -> Data {
        let base = (0..<(isAnthropic ? 1 : 2)).reduce(address) { url, _ in url.deletingLastPathComponent() }
        var request = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: 20)
        if isAnthropic {
            request.url?.append(queryItems: [URLQueryItem(name: "limit", value: "1000")])
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let (name, key) = (address.host ?? name, key)
        let answer = Answer(request)
        defer { answer.cancel() }
        return try await Task.detached {
            if let status = try answer.status(name: name), status != 200 { throw Self.problem(status: status, body: answer.rest(), name: name, key: key) }
            return answer.rest()
        }.value
    }

    /// The names in a list of models.
    static func modelNames(in body: Data) -> [String] {
        let list = (try? JSONDecoder().decode(JSONValue.self, from: body))?["data"]?.arrayValue ?? []
        return list.compactMap { $0["id"]?.stringValue }.map { $0.hasPrefix("models/") ? String($0.dropFirst(7)) : $0 }
    }

    /// How long a server on this computer is taken to keep a model it has loaded.
    private static let staysLoaded: TimeInterval = 300

    /// Asks for one word, so that a server on this computer loads the model, unless it answered lately.
    public func prepare() {
        let isDue = lock.withLock {
            guard Self.isNear(address.host ?? ""), Date().timeIntervalSince(lastUse) > Self.staysLoaded else { return false }
            lastUse = Date()
            return true
        }
        if isDue { try? stream([Self.turn("user", "Write done.")], canCancel: false) { _ in } }
    }

    public func cancel() { lock.withLock { answer }?.cancel() }

    /// Whether the model takes pictures, which it is taken to do until it has turned one down.
    public var takesPictures: Bool { lock.withLock { !refusesPictures } }
    private var refusesPictures = false

    public func ask(_ message: String, picture: String?, startsAnew: Bool, hear: (String) throws -> Void) throws {
        if startsAnew { turns = [] }
        var whole = ""
        func take(_ text: String) throws {
            whole += text
            try hear(text)
        }
        let shown = takesPictures ? picture : nil
        let plain = Self.turn("user", picture != nil && shown == nil ? message + Self.unseen : message)
        if let shown {
            do {
                try stream(turns + [Self.turn("user", message, picture: shown, isAnthropic: isAnthropic)], hear: take)
            } catch let problem as ThinkerProblem where whole.isEmpty && problem.mayBePicture {
                lock.withLock { refusesPictures = true }
                try stream(turns + [Self.turn("user", message + Self.unseen)], hear: take)
            }
        } else {
            try stream(turns + [plain], hear: take)
        }
        turns += [plain, Self.turn("assistant", whole.isEmpty ? "done" : whole)]
    }

    /// A message with a picture, in the form of the server it goes to.
    static func turn(_ role: String, _ text: String, picture: String, isAnthropic: Bool) -> JSONValue {
        .object(["role": .string(role), "content": .array([.object(["type": .string("text"), "text": .string(text)]), image(picture, isAnthropic: isAnthropic)])])
    }

    /// A picture as a part of a message, in Anthropic's form or OpenAI's.
    static func image(_ png: String, isAnthropic: Bool) -> JSONValue {
        guard isAnthropic else { return .object(["type": .string("image_url"), "image_url": .object(["url": .string("data:image/png;base64,\(png)")])]) }
        return .object(["type": .string("image"), "source": .object(["type": .string("base64"), "media_type": .string("image/png"), "data": .string(png)])])
    }

    private static func turn(_ role: String, _ text: String) -> JSONValue {
        .object(["role": .string(role), "content": .string(text)])
    }

    /// The request for an answer to `turns`.
    func request(_ turns: [JSONValue]) throws -> URLRequest {
        var body: [String: JSONValue] = ["model": .string(model), "stream": .bool(true)]
        var request = URLRequest(url: address, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if isAnthropic {
            body["system"] = .string(ThinkingLoop.instructions)
            body["messages"] = .array(turns)
            body["max_tokens"] = .number(1_024)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else {
            body["messages"] = .array([Self.turn("system", ThinkingLoop.instructions)] + turns)
            if Self.isNear(address.host ?? "") { body["chat_template_kwargs"] = .object(["enable_thinking": .bool(false)]) }
            if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        }
        request.httpBody = try JSONEncoder().encode(JSONValue.object(body))
        return request
    }

    /// The text an event of the answer adds to it; nil when it adds none.
    static func text(in event: JSONValue) -> String? {
        if let text = event["delta"]?["text"]?.stringValue { return text }
        guard case .array(let choices)? = event["choices"] else { return nil }
        return choices.first?["delta"]?["content"]?.stringValue
    }

    /// What a server said, without the key it was sent.
    static func hiding(_ key: String, in text: String) -> String { key.isEmpty ? text : text.replacingOccurrences(of: key, with: "…") }

    /// What a refusal says, for the user.
    static func problem(status: Int, body: Data, name: String, key: String = "") -> ThinkerProblem {
        let said = (try? JSONDecoder().decode(JSONValue.self, from: body))?["error"]
        let why = (said?["message"]?.stringValue ?? said?.stringValue).map { hiding(key, in: $0) }
        switch status {
        case 401, 403: return ThinkerProblem("\(name): the key wasn't accepted.")
        case 404: return ThinkerProblem("\(name): there is no such model, or nothing answers at that address.", mayBePicture: true)
        case 429: return ThinkerProblem("\(name): the limit of your account is reached for now.")
        default: return ThinkerProblem("\(name): \(why.map { String($0.prefix(200)) } ?? "the server answered \(status)").", mayBePicture: [400, 415, 422, 500].contains(status))
        }
    }

    private func stream(_ turns: [JSONValue], canCancel: Bool = true, hear: (String) throws -> Void) throws {
        let answer = Answer(try request(turns))
        if canCancel { lock.withLock { (self.answer, lastUse) = (answer, Date()) } }
        defer {
            if canCancel { lock.withLock { self.answer = nil } }
            answer.cancel()
        }
        if let status = try answer.status(name: name), status != 200 { throw Self.problem(status: status, body: answer.rest(), name: name, key: key) }
        while let line = try answer.next(name: name) {
            guard line.starts(with: Data("data:".utf8)), let event = try? JSONDecoder().decode(JSONValue.self, from: line.dropFirst(5)) else { continue }
            if let said = event["error"]?["message"]?.stringValue { throw ThinkerProblem("\(name): \(Self.hiding(key, in: said).prefix(200))") }
            if let text = Self.text(in: event), !text.isEmpty { try hear(text) }
        }
    }
}

/// An answer that comes over the network, read a line at a time by the thread that waits for it.
private final class Answer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let changed = NSCondition()
    private var unread = Data()
    private var code: Int?
    private var hasEnded = false
    private var error: (any Error)?
    private var task: URLSessionDataTask?

    init(_ request: URLRequest) {
        super.init()
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        let task = session.dataTask(with: request)
        self.task = task
        task.resume()
        session.finishTasksAndInvalidate()
    }

    func cancel() { task?.cancel() }

    /// The status the server answered with.
    func status(name: String) throws -> Int? {
        try waiting(name) { code != nil }
        return code
    }

    /// The next line; nil at the end.
    func next(name: String) throws -> Data? {
        try waiting(name) { unread.contains(UInt8(ascii: "\n")) }
        return changed.withLock {
            guard let end = unread.firstIndex(of: UInt8(ascii: "\n")) else { return nil }
            defer { unread = Data(unread[unread.index(after: end)...]) }
            return Data(unread[..<end])
        }
    }

    /// All that is left, once the answer has ended.
    func rest() -> Data {
        changed.lock()
        defer { changed.unlock() }
        while !hasEnded { changed.wait() }
        return unread
    }

    private func waiting(_ name: String, until isThere: () -> Bool) throws {
        changed.lock()
        defer { changed.unlock() }
        while !hasEnded, !isThere() { changed.wait() }
        if let error, !isThere() { throw ThinkerProblem("\(name) didn't answer: \(error.localizedDescription)") }
    }

    private func change(_ body: () -> Void) {
        changed.lock()
        body()
        changed.broadcast()
        changed.unlock()
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        change { code = (response as? HTTPURLResponse)?.statusCode ?? 0 }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { change { unread += data } }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        change { (self.error, hasEnded) = (error, true) }
    }

    /// Follows no redirect, which could take the key to another server.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) { completionHandler(nil) }
}
