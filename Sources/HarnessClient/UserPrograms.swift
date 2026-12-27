#if os(Linux)
import Foundation

/// The programs a Linux user installed for themselves, which an app started by the desktop has to look
/// for, since it doesn't get the shell's list of folders.
enum UserPrograms {
    /// The folders programs are in, those of `path` first, then those of each way to install them; of a
    /// version manager's, the newest version first.
    static func folders(home: String, path: String?) -> [String] {
        let own = [
            ".local/bin", ".claude/local", ".opencode/bin", ".npm-global/bin", ".npm-packages/bin", ".npm/bin", "n/bin", ".volta/bin", ".bun/bin",
            ".local/share/pnpm/bin", ".local/share/pnpm", ".yarn/bin",
        ]
        let versions = [
            (".nvm/versions/node", "bin"), (".config/nvm/versions/node", "bin"), (".local/share/fnm/node-versions", "installation/bin"),
            (".fnm/node-versions", "installation/bin"), (".local/share/mise/installs/node", "bin"), (".asdf/installs/nodejs", "bin"), (".nodenv/versions", "bin"),
        ].flatMap { root, inside in
            let found = (try? FileManager.default.contentsOfDirectory(atPath: "\(home)/\(root)")) ?? []
            return found.sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(root)/\($0)/\(inside)" }
        }
        let user = URL(fileURLWithPath: home).lastPathComponent
        let system = [
            "/home/linuxbrew/.linuxbrew/bin", "\(home)/.linuxbrew/bin", "\(home)/.nix-profile/bin", "\(home)/.local/state/nix/profile/bin",
            "/etc/profiles/per-user/\(user)/bin", "/run/current-system/sw/bin", "/nix/var/nix/profiles/default/bin", "/usr/local/bin", "/usr/bin", "/bin",
        ]
        let listed = (path ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        var seen = Set<String>()
        return (listed + (own + versions + [".local/share/mise/shims"]).map { "\(home)/\($0)" } + system).filter { seen.insert($0).inserted }
    }

    /// The program called `name`, when the user has it.
    static func find(_ name: String, home: String, path: String? = ProcessInfo.processInfo.environment["PATH"]) -> URL? {
        folders(home: home, path: path).first { isProgram("\($0)/\(name)") }.map { URL(fileURLWithPath: "\($0)/\(name)") }
    }

    /// The list of folders to start `program` with: its own, then `path`, then the one Node is in when
    /// neither has it, since the program may be a script for Node.
    static func path(for program: URL, home: String, path: String? = ProcessInfo.processInfo.environment["PATH"]) -> String {
        var folders = [program.deletingLastPathComponent().path] + (path ?? "").split(separator: ":").map(String.init)
        for usual in ["/usr/local/bin", "/usr/bin", "/bin"] where !folders.contains(usual) { folders.append(usual) }
        if !folders.contains(where: { isProgram("\($0)/node") }), let node = find("node", home: home, path: nil) { folders.append(node.deletingLastPathComponent().path) }
        return folders.joined(separator: ":")
    }

    private static func isProgram(_ path: String) -> Bool {
        var isFolder: ObjCBool = false
        let exists = unsafe FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
        return exists && !isFolder.boolValue && FileManager.default.isExecutableFile(atPath: path)
    }
}
#endif
