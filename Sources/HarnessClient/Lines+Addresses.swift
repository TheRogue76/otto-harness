import Foundation
import HarnessProtocol

extension Lines {
    /// Most characters of an address a reply gives.
    static let addressLimit = 200

    /// `go <url> [in <tab>]`, from what follows the command word.
    static func go(_ argument: String) -> Parsed {
        parsed {
            let (address, rest) = try address(argument, for: "go")
            guard !rest.isEmpty else { return .go(address, in: nil) }
            let word = rest.prefix { !$0.isWhitespace }
            guard word.lowercased() == "in" else {
                throw LineProblem("go takes one address, and after it only in and the tab to load it in, like go example.com in \"Inbox\"; %20 stands for a space in an address")
            }
            switch element(rest.dropFirst(word.count).trimmingCharacters(in: .whitespaces), for: "go … in") {
            case .target(let tab): return .go(address, in: tab)
            case .problem(let message): throw LineProblem(message)
            }
        }
    }

    /// `open <url>`, from what follows the command word.
    static func open(_ argument: String) -> Parsed {
        parsed {
            let (address, rest) = try address(argument, for: "open")
            guard rest.isEmpty else { throw LineProblem("open takes one address and nothing after it; %20 stands for a space in an address") }
            return .open(address)
        }
    }

    /// The address `text` starts with, in double quotes, in angle brackets or as it is, and what
    /// follows it.
    private static func address(_ text: String, for command: String) throws -> (address: String, rest: String) {
        let start = text.drop { $0.isWhitespace }
        guard !start.isEmpty else { throw LineProblem("\(command) needs a web address, like \(command) https://example.com") }
        var given = String(start.prefix { !$0.isWhitespace })
        var rest = start.dropFirst(given.count)
        if start.first == "\"" {
            guard let (quoted, after) = quotedLabel(start) else { throw LineProblem("\(command) needs a closing double quote after the address") }
            (given, rest) = (quoted, after)
        } else if given.first == "<", given.last == ">" {
            given = String(given.dropFirst().dropLast())
        }
        do {
            return (try WebAddress(given).text, rest.trimmingCharacters(in: .whitespaces))
        } catch let refusal as WebAddress.Refusal {
            throw LineProblem("\(command): \(refusal.message)")
        }
    }

    /// The reply to `go` and `open`: the page and its address, that it is still loading, or that the
    /// tab kept what it had; then the notices.
    static func navigated(_ result: ActionResult) -> String {
        let leftAlone = "the address may be a file that was downloaded, or one another app opens"
        guard let page = result.page else { return reply(result) }
        func short(_ address: String) -> String {
            address.count > addressLimit ? String(address.prefix(addressLimit)) + "…" : address
        }
        var said = switch page.state {
        case .loaded: "loaded " + (page.title.map { Render.quote($0, limit: 80, escaped: true) + " at " } ?? "") + short(page.url)
        case .loading: "loading \(short(page.asked)); it hasn't finished, and a line that reads waits for it"
        case .stayed: "sent \(short(page.asked)), but the tab is still \(page.url.isEmpty ? "empty" : "at " + short(page.url)): \(leftAlone)"
        case .closed: "sent \(short(page.asked)), and the tab opened for it closed again: \(leftAlone)"
        }
        if page.state == .loaded, (try? WebAddress(page.asked).isSame(as: page.url)) == false { said += ", where \(short(page.asked)) led" }
        let opened = page.isNewTab ? ["opened a tab"] : []
        return (opened + [said] + messages(result.notices)).joined(separator: "; ")
    }
}

extension LineSession {
    /// Loads `address` in the tab showing, in `tab`, or in one it opens.
    func navigate(_ address: String, in tab: Lines.Target? = nil, newTab: Bool = false) {
        guard target.simulatorDevice == nil, target.androidDevice == nil else {
            return fail("go and open are for a browser on this computer; on a device, write device open <url>")
        }
        var ref: String?
        if let tab {
            guard let found = tabRef(tab) else { return }
            ref = found
        }
        act(NavigateMethod.self, .init(target: target, url: address, tab: ref, newTab: newTab ? true : nil), worded: Lines.navigated)
    }
}
