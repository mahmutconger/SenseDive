import Carbon.HIToolbox
import SenseDiveCore

/// One system-wide shortcut. The system reports only this key combination,
/// so it needs no permission and sees nothing else that is typed.
@MainActor
final class HotKey {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var shortcut: Shortcut
    private let id: EventHotKeyID
    private let action: () -> Void
    private let released: (() -> Void)?

    /// Each shortcut needs its own number.
    init(_ number: UInt32, _ shortcut: Shortcut, released: (() -> Void)? = nil, action: @escaping () -> Void) {
        self.shortcut = shortcut
        self.action = action
        self.released = released
        id = EventHotKeyID(signature: 0x5344_6976, id: number) // 'SDiv'
    }

    /// Takes other keys. They work after the next `register`.
    func change(to next: Shortcut) {
        guard !next.matches(shortcut) else { return }
        unregister()
        shortcut = next
    }
    /// False if macOS uses the keys, or if another app has them for itself.
    static func isFree(_ shortcut: Shortcut) -> Bool {
        guard !shortcut.isUsedBySystem else { return false }
        var key: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(shortcut.code), UInt32(shortcut.modifiers), EventHotKeyID(signature: 0x5344_6976, id: 0),
                                         GetApplicationEventTarget(), 0, &key)
        if let key { UnregisterEventHotKey(key) }
        return status == noErr
    }

    /// Returns false if the system refuses the shortcut.
    @discardableResult func register() -> Bool {
        guard key == nil else { return true }
        if handler == nil {
            let types = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                var pressed = EventHotKeyID()
                guard let context, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                                     nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed) == noErr
                else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
                let number = pressed.id, isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                return MainActor.assumeIsolated {
                    // Every shortcut hears about every press, so the others pass it on.
                    guard hotKey.id.id == number else { return OSStatus(eventNotHandledErr) }
                    if isDown { hotKey.action() } else { hotKey.released?() }
                    return noErr
                }
            }, types.count, types, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { return false }
        }
        return RegisterEventHotKey(UInt32(shortcut.code), UInt32(shortcut.modifiers), id,
                                   GetApplicationEventTarget(), 0, &key) == noErr
    }
    func unregister() {
        if let key { UnregisterEventHotKey(key) }
        key = nil
    }
}
