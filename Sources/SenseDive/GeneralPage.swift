import AppKit
import Carbon.HIToolbox
import SenseDiveCore
import SwiftUI

extension Shortcut {
    init(_ event: NSEvent) {
        let flags = event.modifierFlags
        let pairs: [(NSEvent.ModifierFlags, Int)] = [(.command, Self.command), (.shift, Self.shift), (.option, Self.option), (.control, Self.control)]
        self.init(code: Int(event.keyCode), modifiers: pairs.reduce(0) { flags.contains($1.0) ? $0 | $1.1 : $0 },
                  key: (event.characters(byApplyingModifiers: []) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased(with: .current))
    }
    var title: String { symbols + (code == Self.space ? String(localized: "Boşluk") : key) }

    /// macOS uses it itself, for example for a screenshot. The system accepts such a shortcut but never reports it.
    var isUsedBySystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return keys.contains { key in
            guard key[kHISymbolicHotKeyEnabled as String] as? Bool == true, key[kHISymbolicHotKeyCode as String] as? Int == code,
                  let used = key[kHISymbolicHotKeyModifiers as String] as? Int else { return false }
            return used & (Self.command | Self.shift | Self.option | Self.control) == modifiers
        }
    }
}

/// How SenseDive behaves on this Mac, and its shortcuts.
struct GeneralPage: View {
    @ObservedObject var m: Model
    @State private var monitor: Any?

    var body: some View {
        Form {
            Section {
                Toggle("Skydive açılınca paneli göster", isOn: $m.autoShow)
                Toggle("Oturum açılınca SenseDive’ı başlat", isOn: Binding { m.loginItem != .off } set: { m.openAtLogin($0) })
                if m.loginItem == .needsApproval { Button("Sistem Ayarları’nda onayla", action: LoginItem.openSystemSettings) }
            }
            Section {
                Toggle(isOn: $m.shortcut) {
                    Explained("Her yerde \(m.shortcut(for: .pause).title) ile duraklat", "Aynı tuş devam ettirir, okuma bitmişse yeniden okur.")
                }
                ForEach(ShortcutAction.allCases.filter { $0 != .ask || m.usesAskPanel }) { action in
                    LabeledContent(title(action)) {
                        Button { m.recording == action ? stop() : record(action) } label: {
                            Text(m.recording == action ? String(localized: "Tuşlara bas…") : m.shortcut(for: action).title).frame(minWidth: 110)
                        }.accessibilityLabel(Text(title(action))).accessibilityValue(m.shortcut(for: action).title)
                    }
                }
                if let refusal = m.shortcutRefusal { Text(refusal).font(.callout).foregroundStyle(Color.orange) }
                if m.hasOwnShortcuts { Button("Varsayılana dön") { stop(); m.resetShortcuts() } }
            } header: { Text("Kısayollar") } footer: {
                Text("Değiştirmek için düğmeye bas, sonra yeni tuşlara birlikte bas. Vazgeçmek için Esc’e bas. Cümle geçişi tuşları yalnızca okuma sürerken çalışır.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stop() }
    }
    private func title(_ action: ShortcutAction) -> LocalizedStringKey {
        switch action {
        case .pause: "Duraklat, devam et, tekrar oku"
        case .previous: "Önceki cümle"
        case .next: "Sonraki cümle"
        case .ask: "Claude’a sor"
        }
    }
    /// Only this window sees the key press, and only while it waits for one.
    private func record(_ action: ShortcutAction) {
        stop()
        m.recording = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard !event.isARepeat else { return nil }
            let pressed = Shortcut(event)
            if pressed.code == Shortcut.escape, pressed.modifiers == 0 { stop() } else if m.choose(pressed) { stop() }
            return nil
        }
    }
    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if m.recording != nil { m.recording = nil }
        m.shortcutRefusal = nil
    }
}
