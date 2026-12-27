import Foundation

/// The short names of what an app shows to be pressed, for hearing them right when the user says one.
public enum WindowLabels {
    /// Buttons, links, menu items, tabs, rows and headings.
    static let roles: Set<UInt32> = [43, 129, 62, 7, 130, 44, 88, 35, 8, 45, 59, 37, 32, 90, 91, 56, 83, 33]

    /// At most `most` of them in the app with the process `pid`; none when that takes longer than `timeout`.
    /// Nothing the user has typed is among them.
    public static func short(of pid: Int32, most: Int = 40, timeout: Duration = .milliseconds(700)) async -> [String] {
        await withTaskGroup(of: [String].self) { group in
            group.addTask {
                guard let connection = try? await ATSPIBus.shared.connection(), let apps = try? await ATSPI.apps(on: connection, timeout: timeout) else { return [] }
                var found: [String] = []
                for app in apps where app.pid == pid {
                    found += picked(from: (try? await ATSPI.items(of: app.bus, on: connection, limit: 2_000)) ?? [], most: most - found.count)
                }
                return found
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return []
            }
            defer { group.cancelAll() }
            return await group.next() ?? []
        }
    }

    /// The names worth having among `items`, in their order.
    static func picked(from items: [ATSPIItem], most: Int) -> [String] {
        var (found, seen) = ([String](), Set<String>())
        for item in items where found.count < most {
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard roles.contains(item.role), item.states.contains(.showing), !item.states.contains(.editable), (2...40).contains(name.count),
                  name.split(whereSeparator: \.isWhitespace).count <= 4, seen.insert(name).inserted else { continue }
            found.append(name)
        }
        return found
    }
}
