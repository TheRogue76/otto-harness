import Foundation
import HarnessCore
import HarnessHelperCore
import HarnessProtocol
import Observation

/// Whether a newer version is out, looked up on GitHub when the window opens and once a day at most.
@MainActor
@Observable
final class UpdateNotice {
    private(set) var newer: (version: String, page: URL)?
    @ObservationIgnored private var lastLook: Date?
    @ObservationIgnored private let settings: HelperSettings

    private static let releases = URL(string: "https://api.github.com/repos/TheRogue76/otto-harness/releases?per_page=20")!

    init(settings: HelperSettings) {
        self.settings = settings
    }

    /// Looks, unless the user turned it off or it was done within a day.
    func look() {
        guard settings.looksForUpdates, lastLook.map({ Date().timeIntervalSince($0) > 86_400 }) ?? true else { return }
        lastLook = Date()
        Task {
            var request = URLRequest(url: Self.releases, timeoutInterval: 15)
            request.setValue(HarnessProduct.displayName, forHTTPHeaderField: "User-Agent")
            let session = URLSession(configuration: .ephemeral)
            guard let (data, response) = try? await session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200,
                  let found = try? JSONDecoder().decode([PublishedRelease].self, from: data) else { return }
            newer = PublishedRelease.newest(of: found, after: HarnessVersion.string).map { ($0.version.description, $0.page) }
        }
    }
}
