import Foundation
import HarnessProtocol
import Synchronization
import Testing
@testable import HarnessLinux

struct EscapeKeyTests {
    /// Writes down when Escape is taken and given back.
    private final class Keys: Sendable {
        let log = Mutex<[String]>([])
        func note(_ event: String) { log.withLock { $0.append(event) } }
        var all: [String] { log.withLock { $0 } }
    }

    private struct Hold: EscapeHold {
        let keys: Keys
        func release() async { keys.note("released") }
    }

    private struct Desktop: Compositor {
        struct Unused: Error {}
        let name = "Fake"
        let keys: Keys
        var canCatch = true

        func windows() async throws -> [CompositorWindow] { [] }
        func capture(_ window: CompositorWindow) async throws -> WindowPicture { throw Unused() }
        func activate(_ window: CompositorWindow) async throws {}
        func arrange(_ window: CompositorWindow, _ change: WindowChange) async throws {}
        func devices() async throws -> any RealInput { throw Unused() }
        func scene() async throws -> Scene { throw Unused() }
        func place(_ window: CompositorWindow, near point: CGPoint) async throws {}
        func raise(_ window: CompositorWindow) async throws {}
        func placeBar(_ window: CompositorWindow, over front: CompositorWindow?) async throws {}
        func catchEscape(_ pressed: @escaping @Sendable () -> Void) async throws -> (any EscapeHold)? {
            guard canCatch else { return nil }
            keys.note("taken")
            return Hold(keys: keys)
        }
    }

    @Test func itIsTakenOnceAndGivenBack() async {
        let keys = Keys()
        let escape = EscapeKey { Desktop(keys: keys) }
        #expect(await escape.take {})
        #expect(await escape.take {})
        await escape.release()
        await escape.release()
        #expect(keys.all == ["taken", "released"])
    }

    @Test func aDesktopThatCantIsSaid() async {
        let keys = Keys()
        #expect(await !EscapeKey { Desktop(keys: keys, canCatch: false) }.take {})
        #expect(await !EscapeKey { nil }.take {})
    }

    @Test func ottosOwnEscapeReachesTheApp() async throws {
        let keys = Keys()
        let escape = EscapeKey { Desktop(keys: keys) }
        try await escape.lettingThrough { keys.note("tap") }
        _ = await escape.take {}
        try await escape.lettingThrough { keys.note("tap") }
        struct Broken: Error {}
        await #expect(throws: Broken.self) { try await escape.lettingThrough { throw Broken() } }
        await escape.release()
        #expect(keys.all == ["tap", "taken", "released", "tap", "taken", "released", "taken", "released"])
    }

    @Test func swayHasTheKeyOnlyOutsideTheUsersOwnModes() {
        var state = SwayEscape.State()
        let binds = "bindsym Escape nop otto stops listening"
        var asked = [state.next(), state.next()]
        #expect(asked == [binds, nil])
        var presses = [
            state.take("binding", change: "run", command: SwayEscape.command), state.take("binding", change: "run", command: "exec foot"),
            state.take("workspace", change: "reload", command: nil),
        ]
        #expect(presses == [true, false, false])
        asked = [state.next()]
        #expect(asked == [binds])
        _ = state.take("mode", change: "resize", command: nil)
        state.isWanted = false
        asked = [state.next()]
        _ = state.take("mode", change: "default", command: nil)
        asked.append(state.next())
        #expect(asked == [nil, "unbindsym Escape"])
        presses = [state.take("binding", change: "run", command: SwayEscape.command)]
        #expect(presses == [false])
    }

    @Test func kwinsScriptLetsGoOnceTheHelperIsGone() {
        let script = KWinEscape.script(helper: ":1.42")
        #expect(script.contains(#"registerShortcut("otto-stop-listening""#))
        #expect(script.contains(#""NameHasOwner", ":1.42""#))
        #expect(script.contains(#""unloadScript", "otto-escape""#))
    }
}
