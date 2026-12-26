import Carbon.HIToolbox

/// One system-wide shortcut. The system reports only this key combination,
/// so it needs no permission and sees nothing else that is typed.
@MainActor
final class HotKey {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let code: Int
    private let modifiers: Int
    private let id: EventHotKeyID
    private let action: () -> Void

    /// Each shortcut needs its own number. Letters move between keyboard layouts, so use other keys.
    init(_ number: UInt32, code: Int, modifiers: Int, action: @escaping () -> Void) {
        self.code = code
        self.modifiers = modifiers
        self.action = action
        id = EventHotKeyID(signature: 0x5344_6976, id: number) // 'SDiv'
    }

    /// Returns false if the system refuses the shortcut.
    @discardableResult func register() -> Bool {
        guard key == nil else { return true }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                var pressed = EventHotKeyID()
                guard let context, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                                     nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed) == noErr
                else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
                let number = pressed.id
                return MainActor.assumeIsolated {
                    // Every shortcut hears about every press, so the others pass it on.
                    guard hotKey.id.id == number else { return OSStatus(eventNotHandledErr) }
                    hotKey.action()
                    return noErr
                }
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { return false }
        }
        return RegisterEventHotKey(UInt32(code), UInt32(modifiers), id,
                                   GetApplicationEventTarget(), 0, &key) == noErr
    }
    func unregister() {
        if let key { UnregisterEventHotKey(key) }
        key = nil
    }
}
