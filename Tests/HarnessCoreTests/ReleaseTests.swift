import Foundation
@testable import HarnessCore
import Testing

@Suite struct ReleaseTests {
    @Test func versionsAreInTheOrderTheyCome() throws {
        let order = ["3.0.0", "3.1.0-alpha.1", "3.1.0-alpha.2", "3.1.0-alpha.10", "3.1.0-rc.1", "3.1.0", "3.1.1", "3.10.0"]
        let versions = try order.map { try #require(ReleaseVersion("v" + $0)) }
        #expect(versions == versions.shuffled().sorted())
        #expect(versions.map(\.description) == order)
        #expect(ReleaseVersion("3.1") == nil)
        #expect(ReleaseVersion("latest") == nil)
    }

    @Test func aPrereleaseIsOnlyOfferedToThoseWhoHaveOne() throws {
        let page = try #require(URL(string: "https://example.com"))
        let releases = ["v3.1.0-alpha.2", "v3.0.1", "v3.0.0", "nightly"].map { PublishedRelease(tag: $0, page: page) } + [PublishedRelease(tag: "v9.0.0", page: page, isDraft: true)]
        #expect(PublishedRelease.newest(of: releases, after: "3.0.0")?.version.description == "3.0.1")
        #expect(PublishedRelease.newest(of: releases, after: "3.1.0-alpha.1")?.version.description == "3.1.0-alpha.2")
        #expect(PublishedRelease.newest(of: releases, after: "3.0.1") == nil)
    }

    @Test func githubsListIsRead() throws {
        let list = #"[{"tag_name":"v3.0.0","html_url":"https://example.com/r","draft":false,"prerelease":false,"body":"x"}]"#
        #expect(try JSONDecoder().decode([PublishedRelease].self, from: Data(list.utf8)).first?.tag == "v3.0.0")
    }
}
