import Foundation
import Testing
import SenseDiveCore

private let command = Shortcut.command, shift = Shortcut.shift, option = Shortcut.option, control = Shortcut.control

@Test func standardShortcutsAreAllowedAndDiffer() {
    let all = ShortcutAction.allCases.map(\.standard)
    #expect(!all.map(\.isAllowed).contains(false))
    #expect(Set(all).count == all.count)
    #expect(all.map(\.symbols) == ["⌃⇧", "⌃⇧⌘", "⌃⇧⌘", "⌃⇧"])
    #expect(all.map(\.key) == ["Space", "←", "→", "↩"])
}
@Test(arguments: [(0, false), (command, false), (shift, false), (control | option, false),
                  (command | shift, true), (option | command, true), (control | option | shift, true)])
func shortcutsNeedTwoModifiers(_ modifiers: Int, _ allowed: Bool) {
    #expect(Shortcut(code: 40, modifiers: modifiers, key: "K").isAllowed == allowed)
}
@Test func unknownKeysAndOtherFlagsAreIgnored() {
    #expect(!Shortcut(code: 40, modifiers: command | shift, key: "").isAllowed)
    // Bit 10 is Caps Lock.
    #expect(Shortcut(code: 40, modifiers: command | 1 << 10, key: "K").modifiers == command)
}
@Test func sameKeysMatchWhateverTheirName() {
    let i = Shortcut(code: 34, modifiers: command | shift, key: "I")
    #expect(i.matches(Shortcut(code: 34, modifiers: shift | command, key: "İ")))
    #expect(!i.matches(Shortcut(code: 34, modifiers: control | shift, key: "I")))
}
@Test func shortcutsAreStoredWhole() throws {
    let saved = ["pause": Shortcut(code: 40, modifiers: option | command, key: "K")]
    #expect(try JSONDecoder().decode([String: Shortcut].self, from: JSONEncoder().encode(saved)) == saved)
}
