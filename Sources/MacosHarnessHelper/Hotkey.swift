import Carbon
import HarnessHelperCore

/// Runs an action when the user presses a shortcut, from any app.
@MainActor
final class Hotkey {
    /// A key with the modifiers held.
    struct Shortcut {
        var key: Int
        var modifiers: Int

        /// ⌃⌥⌘., which stops every agent.
        static let stop = Shortcut(key: kVK_ANSI_Period, modifiers: controlKey | optionKey | cmdKey)
        /// ⌃Space, which opens the talk bar.
        static let talk = Shortcut(key: kVK_Space, modifiers: controlKey)
    }

    private var hotKey: EventHotKeyRef?
    private let id: UInt32
    /// The actions of the shortcuts in use, by their numbers.
    private static var actions: [UInt32: () -> Void] = [:]
    private static var lastID: UInt32 = 0
    private static var handler: EventHandlerRef?

    /// Whether the system gave Otto the shortcut; another app may have it.
    var isRegistered: Bool { hotKey != nil }

    init(_ shortcut: Shortcut, action: @escaping () -> Void) {
        Self.lastID += 1
        id = Self.lastID
        Self.actions[id] = action
        Self.listen()
        let signature = "MHRN".utf8.reduce(OSType(0)) { $0 << 8 | OSType($1) }
        RegisterEventHotKey(UInt32(shortcut.key), UInt32(shortcut.modifiers), EventHotKeyID(signature: signature, id: id), GetApplicationEventTarget(), 0, &hotKey)
    }

    /// Gives the shortcut back.
    func remove() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        Self.actions[id] = nil
    }

    private static func listen() {
        guard handler == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var pressed = EventHotKeyID()
            GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed
            )
            let id = pressed.id
            DispatchQueue.main.async { Hotkey.actions[id]?() }
            return noErr
        }, 1, &eventType, nil, &handler)
    }
}
