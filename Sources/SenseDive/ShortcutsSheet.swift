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

/// Choose the keys by pressing them. Only this window sees the key press, and only while it waits for one.
struct ShortcutsSheet: View {
    @ObservedObject var m: Model
    @Environment(\.dismiss) private var dismiss
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Kısayollar").font(.title2.bold())
            Text("Değiştirmek için düğmeye bas, sonra yeni tuşlara birlikte bas. Vazgeçmek için Esc’e bas.").foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                ForEach(ShortcutAction.allCases.filter { $0 != .ask || m.usesAskPanel }) { action in
                    GridRow {
                        Text(title(action))
                        Button { m.recording == action ? stop() : record(action) } label: {
                            Text(m.recording == action ? String(localized: "Tuşlara bas…") : m.shortcut(for: action).title).frame(minWidth: 110)
                        }.accessibilityLabel(Text(title(action))).accessibilityValue(m.shortcut(for: action).title)
                    }
                }
            }
            if let refusal = m.shortcutRefusal { Text(refusal).font(.callout).foregroundStyle(Color.orange) }
            Text("Cümle geçişi tuşları yalnızca okuma sürerken çalışır.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Varsayılana dön") { stop(); m.resetShortcuts() }.disabled(!m.hasOwnShortcuts)
                Spacer()
                Button("Tamam") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.fixedSize(horizontal: false, vertical: true).padding(24).frame(width: 465)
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
