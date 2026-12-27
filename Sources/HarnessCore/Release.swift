import Foundation

/// A version such as 3.1.0 or 3.1.0-alpha.2, in the order releases come.
public struct ReleaseVersion: Comparable, Sendable, CustomStringConvertible {
    public var numbers: [Int]
    /// The parts of what follows the hyphen; empty for a release that isn't a pre-release.
    public var stage: [String]

    public init?(_ text: String) {
        let bare = text.hasPrefix("v") ? text.dropFirst() : Substring(text)
        let halves = bare.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let numbers = halves.first?.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) } ?? []
        guard numbers.count == 3, !numbers.contains(nil) else { return nil }
        self.numbers = numbers.compactMap(\.self)
        stage = halves.count > 1 ? halves[1].split(separator: ".").map(String.init) : []
    }

    public var isPrerelease: Bool { !stage.isEmpty }

    public var description: String {
        numbers.map(String.init).joined(separator: ".") + (stage.isEmpty ? "" : "-" + stage.joined(separator: "."))
    }

    public static func < (one: ReleaseVersion, other: ReleaseVersion) -> Bool {
        if one.numbers != other.numbers { return one.numbers.lexicographicallyPrecedes(other.numbers) }
        if one.stage.isEmpty || other.stage.isEmpty { return !one.stage.isEmpty && other.stage.isEmpty }
        for (mine, its) in zip(one.stage, other.stage) where mine != its {
            if let first = Int(mine), let second = Int(its) { return first < second }
            if (Int(mine) == nil) != (Int(its) == nil) { return Int(mine) != nil }
            return mine < its
        }
        return one.stage.count < other.stage.count
    }
}

/// A release on GitHub, as its list of releases gives it.
public struct PublishedRelease: Decodable, Equatable, Sendable {
    public var tag: String
    public var page: URL
    public var isDraft: Bool

    enum CodingKeys: String, CodingKey {
        case tag = "tag_name", page = "html_url", isDraft = "draft"
    }

    public init(tag: String, page: URL, isDraft: Bool = false) {
        (self.tag, self.page, self.isDraft) = (tag, page, isDraft)
    }

    /// The newest of `releases` that is newer than `current`; pre-releases count only for someone who
    /// has one.
    public static func newest(of releases: [PublishedRelease], after current: String) -> (version: ReleaseVersion, page: URL)? {
        guard let mine = ReleaseVersion(current) else { return nil }
        return releases.filter { !$0.isDraft }.compactMap { release in ReleaseVersion(release.tag).map { (version: $0, page: release.page) } }
            .filter { $0.version > mine && (mine.isPrerelease || !$0.version.isPrerelease) }
            .max { $0.version < $1.version }
    }
}
