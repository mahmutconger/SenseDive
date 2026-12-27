/// A key combination that works in every app. The numbers are the ones that the system uses.
public struct Shortcut: Codable, Hashable, Sendable {
    public static let command = 1 << 8, shift = 1 << 9, option = 1 << 11, control = 1 << 12
    public static let space = 49, escape = 53

    /// The place on the keyboard, so it stays the same when the layout changes.
    public let code: Int
    public let modifiers: Int
    /// What the key was called when it was chosen.
    public let key: String

    public init(code: Int, modifiers: Int, key: String) {
        self.code = code
        self.modifiers = modifiers & (Self.command | Self.shift | Self.option | Self.control)
        self.key = Self.names[code] ?? key
    }
    /// A single modifier would take keys such as ⌘C from every app. Control-Option belongs to VoiceOver.
    public var isAllowed: Bool {
        modifiers.nonzeroBitCount >= 2 && modifiers != Self.control | Self.option && !key.isEmpty
    }
    /// Two shortcuts with the same keys, whatever the key was called.
    public func matches(_ other: Shortcut) -> Bool { code == other.code && modifiers == other.modifiers }
    /// In the order that menus use.
    public var symbols: String {
        [(Self.control, "⌃"), (Self.option, "⌥"), (Self.shift, "⇧"), (Self.command, "⌘")]
            .filter { modifiers & $0.0 != 0 }.map(\.1).joined()
    }
    /// Keys that type nothing visible.
    private static let names = [
        space: "Space", escape: "⎋", 36: "↩", 48: "⇥", 51: "⌫", 76: "⌤", 117: "⌦", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
        100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
    ]
}

public enum ShortcutAction: String, CaseIterable, Identifiable, Sendable {
    case pause, previous, next, ask
    public var id: Self { self }

    public var standard: Shortcut {
        switch self {
        // Control-Shift with an arrow switches desktops, so those need Command too.
        case .pause: Shortcut(code: Shortcut.space, modifiers: Shortcut.control | Shortcut.shift, key: "")
        case .previous: Shortcut(code: 123, modifiers: Shortcut.control | Shortcut.shift | Shortcut.command, key: "")
        case .next: Shortcut(code: 124, modifiers: Shortcut.control | Shortcut.shift | Shortcut.command, key: "")
        case .ask: Shortcut(code: 36, modifiers: Shortcut.control | Shortcut.shift, key: "")
        }
    }
}
