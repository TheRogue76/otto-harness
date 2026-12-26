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
            guard !Self.authority(ofRest: trimmed[...]).contains("@") else { throw Self.credentials }
            throw Refusal(message: "\(scheme): isn't opened: \(Self.kinds) are")
        }
        let rest = trimmed.dropFirst(scheme.count + 1)
        guard rest.hasPrefix("//") else { throw Refusal(message: "\(scheme): is followed by //, like \(scheme == "file" ? "file:///Users/me/page.html" : "https://example.com")") }
        let after = rest.dropFirst(2)
        let site = Self.authority(ofRest: after)
        if scheme == "file" {
            guard site.isEmpty || site.lowercased() == "localhost", after.dropFirst(site.count).hasPrefix("/") else {
                throw Refusal(message: "a file's address has three slashes and the whole path, like file:///Users/me/page.html")
            }
        } else {
            try Self.check(site: String(site))
        }
        text = "\(scheme):" + rest.replacingOccurrences(of: " ", with: "%20")
    }

    /// Whether `other`, as a browser gives it, is this address: the browser may add the last slash,
    /// leave out a usual port or write characters another way, and the part after `#` doesn't count.
    public func isSame(as other: String) -> Bool {
        Self.comparable(text) == Self.comparable(other)
    }

    /// What is recorded of `address`: neither a name and password in it nor what follows `?` or `#`,
    /// any of which can hold a secret; `…` stands for what was cut.
    public static func recorded(_ address: String) -> String {
        guard let start = address.range(of: "://")?.upperBound else { return address }
        let authority = authority(ofRest: address[start...])
        let site = authority.lastIndex(of: "@").map { authority[authority.index(after: $0)...] } ?? authority
        let rest = address[start...].dropFirst(authority.count)
        let kept = rest.prefix { $0 != "?" && $0 != "#" }
        let cut = rest.dropFirst(kept.count).first.map { "\($0)…" } ?? ""
        return address[..<start] + site + kept + cut
    }

    /// `text` with every address in it as `recorded` gives it.
    public static func recording(in text: String) -> String {
        var written = ""
        var rest = text[...]
        while let found = rest.range(of: #"[A-Za-z][A-Za-z0-9+.-]*://[^\s“”"<>]+"#, options: .regularExpression) {
            var address = rest[found]
            while let last = address.last, ".,;:!)'’".contains(last) { address = address.dropLast() }
            written += rest[..<found.lowerBound] + recorded(String(address))
            rest = rest[address.endIndex...]
        }
        return written + rest
    }

    /// Whether what stands in a browser's address bar, which leaves out the scheme, `www.` and the
    /// last slash, is `address`.
    public static func isShown(_ bar: String, for address: String) -> Bool {
        let bar = bar.trimmingCharacters(in: .whitespaces)
        guard !bar.isEmpty else { return false }
        func short(_ address: String) -> String {
            var text = comparable(address)
            if let scheme = text.range(of: "://") { text = String(text[scheme.upperBound...]) }
            if text.hasPrefix("www.") { text = String(text.dropFirst(4)) }
            return text.hasSuffix("/") ? String(text.dropLast()) : text
        }
        let whole = bar.contains("://") || bar.hasPrefix("about:") ? bar : (bar.hasPrefix("/") ? "file://" : "https://") + bar
        return short(whole) == short(address)
    }

    private static func comparable(_ address: String) -> String {
        let page = String(address.replacingOccurrences(of: " ", with: "%20").prefix { $0 != "#" })
        let plain = URL(string: page)?.absoluteString ?? page
        guard let start = plain.range(of: "://")?.upperBound else { return plain.lowercased() }
        let site = authority(ofRest: plain[start...])
        let after = String(plain[start...].dropFirst(site.count))
        var origin = plain[..<start].lowercased() + site.lowercased()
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
        let site = String(authority(ofRest: name[...]))
        let host = String(parts(of: site).host).lowercased()
        let isLocal = ["localhost", "127.0.0.1", "[::1]"].contains(host)
        guard isLocal || host.contains(".") || site.contains("@") else {
            throw Refusal(message: "that isn't an address: write one like example.com or https://example.com/page")
        }
        try check(site: site)
        return (isLocal ? "http://" : "https://") + name.replacingOccurrences(of: " ", with: "%20")
    }

    /// The site `rest`, what follows an address's `//`, starts with, and all else before its path.
    private static func authority(ofRest rest: Substring) -> Substring {
        rest.prefix { !"/?#\\".contains($0) }
    }

    /// A site's name and its port, nil without one.
    private static func parts(of site: String) -> (host: Substring, port: Substring?) {
        let end = site.first == "[" ? site.firstIndex(of: "]").map { site.index(after: $0) } ?? site.endIndex : site.firstIndex(of: ":") ?? site.endIndex
        let after = site[end...]
        return (site[..<end], after.isEmpty ? nil : after.first == ":" ? after.dropFirst() : after)
    }

    private static let credentials = Refusal(message: "a name and password don't go in an address: open the page and sign in on it")

    /// Throws for a site a browser wouldn't go to but search the web for, which would send the whole
    /// address there: one with a port that is no number up to 65535, or a name that doesn't parse or
    /// that no site can have.
    private static func check(site: String) throws {
        guard !site.contains("@") else { throw credentials }
        let (host, port) = parts(of: site)
        guard !host.isEmpty else { throw Refusal(message: "the address names no site; write it like https://example.com") }
        if let port {
            guard port.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(port), (1...65535).contains(number) else {
                throw Refusal(message: "the number after the site's colon is a port, from 1 to 65535")
            }
        }
        guard host.first == "[" ? isIPv6(host) : isName(host) else {
            throw Refusal(message: "no site can have that name, so a browser would search the web for it")
        }
    }

    /// Whether `host`, in square brackets, holds an IPv6 address.
    private static func isIPv6(_ host: Substring) -> Bool {
        guard host.last == "]" else { return false }
        let halves = host.dropFirst().dropLast().components(separatedBy: "::")
        let groups = halves.flatMap { $0.isEmpty ? [] : $0.split(separator: ":", omittingEmptySubsequences: false) }
        let isHex = groups.allSatisfy { (1...4).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isHexDigit } }
        return isHex && (halves.count == 1 ? groups.count == 8 : halves.count == 2 && groups.count < 8)
    }

    /// Whether `host` is a name or four numbers a site can have.
    private static func isName(_ host: Substring) -> Bool {
        let labels = (host.last == "." ? host.dropLast() : host).split(separator: ".", omittingEmptySubsequences: false)
        let isWritten = labels.allSatisfy { label in
            (1...63).contains(label.count) && label.allSatisfy { $0.isASCII ? $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" : $0.isLetter || $0.isNumber || $0.unicodeScalars.allSatisfy(\.properties.isEmoji) }
        }
        guard isWritten, host.count <= 253, let last = labels.last, last.lowercased() != "invalid" else { return false }
        guard last.allSatisfy({ $0.isASCII && $0.isNumber }) || last.lowercased().hasPrefix("0x") else { return true }
        return labels.count == 4 && labels.allSatisfy { label in label.allSatisfy(\.isNumber) && (Int(label) ?? 256) < 256 }
    }
}
