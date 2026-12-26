import Carbon.HIToolbox

/// One system-wide shortcut. The system reports only this key combination,
/// so it needs no permission and sees nothing else that is typed.
@MainActor
final class HotKey {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) { self.action = action }

    /// Control-Shift-Space. Control-Option belongs to VoiceOver, and letters move between keyboard layouts.
    /// Returns false if the system refuses the shortcut.
    @discardableResult func register() -> Bool {
        guard key == nil else { return true }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
                guard let context else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { hotKey.action() }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { return false }
        }
        let id = EventHotKeyID(signature: 0x5344_6976, id: 1) // 'SDiv'
        return RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | shiftKey), id,
                                   GetApplicationEventTarget(), 0, &key) == noErr
    }
    func unregister() {
        if let key { UnregisterEventHotKey(key) }
        key = nil
    }
}
