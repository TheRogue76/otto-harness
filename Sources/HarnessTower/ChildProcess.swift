import Foundation
import Glibc

/// A program that is run with its output, and its input if it takes any, joined to this process. Neither end
/// is handed on to other programs, so each side sees when the other is gone.
final class ChildProcess: @unchecked Sendable {
    let pid: Int32
    /// Where its output is read, and where its input is written.
    let output: Int32
    private var input: Int32?
    private let lock = NSLock()
    private var hasEnded = false

    /// Starts `program` with only `environment`; what it says to its standard error is dropped.
    init(_ program: String, _ arguments: [String] = [], environment: [String: String] = ProcessInfo.processInfo.environment, takesInput: Bool = false) throws {
        var (out, back): ([Int32], [Int32]) = ([-1, -1], [-1, -1])
        guard Self.join(&out), !takesInput || Self.join(&back) else { throw POSIXError(.EMFILE) }
        var attributes = posix_spawnattr_t()
        unsafe posix_spawnattr_init(&attributes)
        defer { unsafe posix_spawnattr_destroy(&attributes) }
        var (none, all) = (sigset_t(), sigset_t())
        unsafe sigemptyset(&none)
        unsafe sigfillset(&all)
        unsafe posix_spawnattr_setsigmask(&attributes, &none)
        unsafe posix_spawnattr_setsigdefault(&attributes, &all)
        unsafe posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        var actions = unsafe posix_spawn_file_actions_t()
        unsafe posix_spawn_file_actions_init(&actions)
        defer { unsafe posix_spawn_file_actions_destroy(&actions) }
        if takesInput {
            unsafe posix_spawn_file_actions_adddup2(&actions, back[0], 0)
        } else {
            unsafe posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        }
        unsafe posix_spawn_file_actions_adddup2(&actions, out[1], 1)
        unsafe posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        unsafe posix_spawn_file_actions_addclosefrom_np(&actions, 3)
        var words: [UnsafeMutablePointer<CChar>?] = unsafe ([program] + arguments).map { unsafe strdup($0) } + [nil]
        var variables: [UnsafeMutablePointer<CChar>?] = unsafe environment.map { unsafe strdup("\($0.key)=\($0.value)") } + [nil]
        defer { for unsafe word in unsafe words + variables { unsafe free(word) } }
        var pid: pid_t = 0
        let status = unsafe posix_spawn(&pid, program, &actions, &attributes, &words, &variables)
        Glibc.close(out[1])
        if takesInput { Glibc.close(back[0]) }
        guard status == 0 else {
            Glibc.close(out[0])
            if takesInput { Glibc.close(back[1]) }
            throw POSIXError(POSIXErrorCode(rawValue: status) ?? .ENOENT)
        }
        (self.pid, output, input) = (pid, out[0], takesInput ? back[1] : nil)
    }

    deinit {
        end()
        Glibc.close(output)
    }

    /// Makes two ends that read what is written to the other, which other programs don't get.
    static func join(_ ends: inout [Int32]) -> Bool { unsafe socketpair(AF_UNIX, Int32(SOCK_STREAM.rawValue | SOCK_CLOEXEC.rawValue), 0, &ends) == 0 }

    /// Writes all of `data` to its input; false once it reads no more.
    func write(_ data: Data) -> Bool {
        var rest = data[...]
        while !rest.isEmpty {
            guard let input = lock.withLock({ input }) else { return false }
            let written = unsafe rest.withUnsafeBytes { unsafe send(input, $0.baseAddress, $0.count, Int32(MSG_NOSIGNAL)) }
            if written < 0, errno == EINTR { continue }
            guard written > 0 else { return false }
            rest = rest.dropFirst(written)
        }
        return true
    }

    /// Reads what there is of its output, waiting for some; empty at its end.
    func read(most: Int = 1 << 16) -> Data {
        var buffer = [UInt8](repeating: 0, count: most)
        while true {
            let count = unsafe Glibc.read(output, &buffer, most)
            if count < 0, errno == EINTR { continue }
            return Data(buffer.prefix(max(count, 0)))
        }
    }

    /// Lets it know that there is no more for it to read.
    func closeInput() {
        lock.withLock {
            if let input { Glibc.close(input) }
            input = nil
        }
    }

    /// Asks it to end.
    func terminate() { signal(SIGTERM) }

    /// Ends it, by force when it doesn't by itself within `patience`, and returns once it is gone, with the
    /// status it ended with.
    @discardableResult
    func end(patience: Duration = .milliseconds(300)) -> Int32? {
        closeInput()
        terminate()
        let deadline = ContinuousClock.now + patience
        while ContinuousClock.now < deadline {
            if let status = reap(WNOHANG) { return status }
            usleep(5_000)
        }
        signal(SIGKILL)
        return reap(0)
    }

    private func signal(_ number: Int32) {
        lock.withLock { if !hasEnded { kill(pid, number) } }
    }

    private func reap(_ options: Int32) -> Int32? {
        lock.withLock {
            guard !hasEnded else { return 0 }
            var status: Int32 = 0
            var found = unsafe waitpid(pid, &status, options)
            while found < 0, errno == EINTR { found = unsafe waitpid(pid, &status, options) }
            guard found != 0 else { return nil }
            hasEnded = true
            return status
        }
    }
}
