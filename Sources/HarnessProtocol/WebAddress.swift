import Foundation

/// A web address a browser is asked to load: `http`, `https`, `file` or `about:blank`.
public struct WebAddress: Equatable, Sendable {
    /// Why a text isn't an address Otto gives a browser.
    public struct Refusal: Error, Equatable, Sendable {
        public var message: String
    }

    /// The address as the browser is given it.
    public let text: String

    /// The kinds of address there are, as a refusal lists them.
    private static let kinds = "http, https and file addresses and about:blank"

    /// The address `given` is. A name such as `example.com` gets `https://`, or `http://` when it is
    /// this computer's own, and a space is written `%20`.
    public init(_ given: String) throws {
        let trimmed = given.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Refusal(message: "an address is needed, like https://example.com") }
        guard !trimmed.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
            throw Refusal(message: "an address can't hold a line break or another control character")
        }
        let lowered = trimmed.lowercased()
        if lowered == "about:blank" {
            text = lowered
            return
        }
        guard let scheme = Self.scheme(of: lowered) else {
            text = try Self.completed(trimmed)
            return
        }
        guard ["http", "https", "file"].contains(scheme) else {
            throw Refusal(message: "\(scheme): isn't opened: \(Self.kinds) are")
        }
        let rest = trimmed.dropFirst(scheme.count + 1)
        guard rest.hasPrefix("//") else { throw Refusal(message: "\(scheme): is followed by //, like \(scheme == "file" ? "file:///Users/me/page.html" : "https://example.com")") }
        let written = "\(scheme):" + rest.replacingOccurrences(of: " ", with: "%20")
        let host = Self.host(of: written)
        if scheme == "file" {
            guard host.isEmpty || host.lowercased() == "localhost", Self.afterAuthority(of: written).hasPrefix("/") else {
                throw Refusal(message: "a file's address has three slashes and the whole path, like file:///Users/me/page.html")
            }
        } else {
            guard Self.isHost(host) else { throw Refusal(message: "the address names no site; write it like https://example.com") }
            try Self.checkCanExist(host)
        }
        text = written
    }

    /// The address without a name and password in it, for what is shown or kept.
    public var shown: String { Self.withoutCredentials(text) }

    /// `address` without the name and password it may hold before its site.
    public static func withoutCredentials(_ address: String) -> String {
        guard let start = address.range(of: "://")?.upperBound else { return address }
        let authority = address[start...].prefix { !"/?#\\".contains($0) }
        guard let at = authority.lastIndex(of: "@") else { return address }
        return String(address[..<start]) + address[address.index(after: at)...]
    }

    /// Whether `other`, as a browser gives it, is this address: the browser may add the last slash,
    /// leave out a usual port or write characters another way, and the part after `#` doesn't count.
    public func isSame(as other: String) -> Bool {
        Self.comparable(text) == Self.comparable(other)
    }

    private static func comparable(_ address: String) -> String {
        let plain = withoutCredentials(address.replacingOccurrences(of: " ", with: "%20"))
        let page = String(plain.prefix { $0 != "#" })
        guard let start = page.range(of: "://")?.upperBound else { return page.lowercased() }
        let site = page[start...].prefix { !"/?".contains($0) }
        let after = String(page[start...].dropFirst(site.count))
        var origin = page[..<start].lowercased() + site.lowercased()
        for port in [("http://", ":80"), ("https://", ":443")] where origin.hasPrefix(port.0) && origin.hasSuffix(port.1) {
            origin = String(origin.dropLast(port.1.count))
        }
        if origin == "file://localhost" { origin = "file://" }
        let path = after.hasPrefix("/") ? after : "/" + after
        return origin + (path.removingPercentEncoding ?? path)
    }

    /// The scheme `text` starts with; nil when it has none, as for `example.com:8080`, whose colon
    /// comes before a port.
    private static func scheme(of text: String) -> String? {
        let word = text.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || "+.-".contains($0)) }
        let rest = text.dropFirst(word.count)
        guard word.first?.isLetter == true, rest.first == ":" else { return nil }
        let port = rest.dropFirst().prefix { !"/?#".contains($0) }
        let isPort = !port.isEmpty && port.allSatisfy { $0.isASCII && $0.isNumber }
        return isPort && (word.contains(".") || word == "localhost") ? nil : String(word)
    }

    /// An address written without its scheme, with it.
    private static func completed(_ name: String) throws -> String {
        guard !"/~.".contains(name.first ?? "/") else {
            throw Refusal(message: "a file's address starts with file://, like file:///Users/me/page.html")
        }
        let site = String(name.prefix { !"/?#\\".contains($0) })
        let host = String(hostname(of: site))
        let isLocal = ["localhost", "127.0.0.1", "[::1]"].contains(host.lowercased())
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard isLocal || (labels.count > 1 && !labels.contains("")), isHost(site), !site.contains("@") else {
            throw Refusal(message: "that isn't an address: write one like example.com or https://example.com/page")
        }
        try checkCanExist(site)
        return (isLocal ? "http://" : "https://") + name.replacingOccurrences(of: " ", with: "%20")
    }

    /// The part of `address` between its `//` and what follows the site.
    private static func authority(of address: String) -> Substring {
        guard let start = address.range(of: "://")?.upperBound else { return "" }
        return address[start...].prefix { !"/?#\\".contains($0) }
    }

    private static func afterAuthority(of address: String) -> Substring {
        guard let start = address.range(of: "://")?.upperBound else { return "" }
        return address[start...].dropFirst(authority(of: address).count)
    }

    /// The site of `address`, without a name and password.
    private static func host(of address: String) -> String {
        let authority = authority(of: address)
        return String(authority.lastIndex(of: "@").map { authority[authority.index(after: $0)...] } ?? authority)
    }

    /// `site` without its port.
    private static func hostname(of site: String) -> Substring {
        guard let colon = site.lastIndex(of: ":"), site[site.index(after: colon)...].allSatisfy(\.isNumber) else { return site[...] }
        return site[..<colon]
    }

    /// Throws for a site that can't exist, which a browser would search the web for: a name ending in
    /// `.invalid`, or four numbers one of which is above 255.
    private static func checkCanExist(_ site: String) throws {
        let labels = hostname(of: site).lowercased().split(separator: ".")
        let numbers = labels.compactMap { UInt64($0) }
        guard labels.last != "invalid", numbers.count < labels.count || (numbers.count <= 4 && numbers.dropLast().allSatisfy { $0 < 256 } && (numbers.count < 4 || numbers[3] < 256)) else {
            throw Refusal(message: "no site can have that name, so a browser would search the web for it")
        }
    }

    /// Whether `site` can name one: something before its port, and no character no name has.
    private static func isHost(_ site: String) -> Bool {
        !hostname(of: site).isEmpty && !site.contains { $0.isWhitespace || "%\"<>".contains($0) }
    }
}
