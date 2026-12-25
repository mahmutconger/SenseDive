import Testing
import SenseDiveCore

@Test(arguments: ["\n", "\r", "\r\n"])
func loneReturnSubmits(_ text: String) { #expect(text.isLoneReturn) }

@Test(arguments: ["", " ", "a", "Bir.\nİki.", "Bir.\n", "\n\n", "\u{2028}"])
func otherTextDoesNotSubmit(_ text: String) { #expect(!text.isLoneReturn) }
