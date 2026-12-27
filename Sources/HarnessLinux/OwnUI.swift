import Synchronization

/// Otto's own windows.
public enum OwnUI {
    /// Whether real input is let through, which it isn't while the talk bar has the keyboard.
    public static let keyboard = KeyboardGate()
}

/// Keeps real input back while it is closed.
public final class KeyboardGate: Sendable {
    private let closed = Mutex(false)

    /// Whether real input is kept back now.
    public var isClosed: Bool { closed.withLock { $0 } }

    /// Keeps real input back from now on.
    public func close() { closed.withLock { $0 = true } }

    /// Lets real input through again.
    public func open() { closed.withLock { $0 = false } }
}
