import Foundation
import HarnessCore
import HarnessDBus
import HarnessProtocol

extension LinuxDesktop {
    /// `tabs` on a desktop app: a browser window's tabs in order, read again until two reads give
    /// the same, for at most a second, and the address of the page showing.
    public static func tabs(_ params: TabsMethod.Params) async throws -> TabsMethod.Result {
        var place = try await place(params.target, isTelling: false)
        var raw = try await tree(of: place, limit: 8000)
        for _ in 0..<4 {
            try await Task.sleep(for: .milliseconds(250))
            let before = state(of: ElementSearch.tabs(in: raw))
            place = try await self.place(params.target, isTelling: false)
            raw = try await tree(of: place, limit: 8000)
            if state(of: ElementSearch.tabs(in: raw)) == before { break }
        }
        let found = ElementSearch.tabs(in: raw)
        guard !found.isEmpty else {
            throw RPCError(
                code: RPCErrorCode.notFound,
                message: "\(place.ref.name)'s window \(place.info.id) “\(place.info.title)” shows no tabs to accessibility."
            )
        }
        let shaper = TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place))
        let tabs = found.map { tab in
            var node = shaper.makeNode(tab, visible: tab.frame?.intersection(place.frame))
            node.selected = ElementSearch.isSelected(tab: tab)
            node.children = []
            return node
        }
        return TabsMethod.Result(
            window: place.info, tabs: tabs, url: await pageAddress(in: raw, of: place),
            profile: ElementSearch.profile(inTitle: place.info.title, of: place.ref.name)
        )
    }

    /// What tells one read of a window's tabs from another: their titles, and which one shows.
    private static func state(of tabs: [RawNode]) -> [String] {
        tabs.map { "\(ElementSearch.isSelected(tab: $0)) \($0.label ?? "")" }
    }

    /// The address of the page showing in a browser window's tree, not that of one the browser draws
    /// itself, such as the address bar's suggestions.
    private static func pageAddress(in root: RawNode, of place: Place) async -> String? {
        var level = [root]
        while !level.isEmpty {
            for page in level where page.role == "AXWebArea" {
                if let address = await address(of: page, in: place), !ElementSearch.isBrowsersOwn(address: address) { return address }
            }
            level = level.filter { $0.role != "AXWebArea" }.flatMap(\.children)
        }
        return nil
    }

    /// The address of a web page, which Firefox names `DocURL` and Chromium `URI`.
    static func address(of page: RawNode?, in place: Place) async -> String? {
        guard let path = (page?.key?.base as? ATSPIKey)?.path else { return nil }
        return await address(ofPageAt: path, bus: place.app.bus, on: place.connection)
    }

    /// The address of the web page whose element is at `path`.
    static func address(ofPageAt path: String, bus: String, on connection: DBusConnection) async -> String? {
        for name in ["DocURL", "URI"] {
            let value = try? await connection.call(
                bus, path, "org.a11y.atspi.Document", "GetAttributeValue", [.string(name)], timeout: ATSPI.timeout
            ).first?.string
            if let value, !value.isEmpty { return value }
        }
        return nil
    }
}
