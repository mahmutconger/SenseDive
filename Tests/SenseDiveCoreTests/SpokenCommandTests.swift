import Foundation
import Testing
@testable import SenseDiveCore

@Test(arguments: [
    ("Dur", SpokenCommand.stop), ("dur.", .stop), ("DURDUR!", .stop), ("Lütfen dur", .stop), ("Stop, please.", .stop),
    ("Devam et.", .goOn), ("CONTINUE", .goOn), ("Tekrar oku", .again), ("tekrar  oku lütfen", .again), ("Say that again.", .again),
    ("Sonraki cümle", .next), ("SONRAKİ CÜMLE", .next), ("Skip this sentence", .next), ("Önceki cümle.", .previous),
    ("Hızlan", .faster), ("Daha yavaş oku", .slower), ("Yeni konu", .newTopic)
])
func recognizesACommand(_ text: String, _ command: SpokenCommand) { #expect(SpokenCommand(text) == command) }

@Test(arguments: [
    "", "?", "lütfen", "Dur nedir", "Dur?", "Bu metni tekrar oku ve özetle", "Devam eden projeler neler", "Otobüs nerede dur",
    "How do I stop a process", "Yeni konu öner", "Tekrar oku düğmesi ne yapar"
])
func aQuestionIsNoCommand(_ text: String) { #expect(SpokenCommand(text) == nil) }

@Test func commandInDecomposedLetters() {
    #expect(SpokenCommand("Önceki cümle".decomposedStringWithCanonicalMapping) == .previous)
}

@Test func speedStaysInItsRange() {
    #expect(ReadingSpeed.changed(1, faster: true) == 1.15)
    #expect(ReadingSpeed.changed(1, faster: false) == 0.85)
    #expect(ReadingSpeed.changed(1.3, faster: true) == 1.4)
    #expect(ReadingSpeed.changed(0.75, faster: false) == 0.75)
}
