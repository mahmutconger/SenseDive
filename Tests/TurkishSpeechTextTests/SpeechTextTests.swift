import Foundation
import Testing
import TurkishSpeechText

private struct Sentence: Decodable, Sendable {
    let text: String
    let spoken: String
}

/// Sentences whose two forms are equal must stay as they are.
@Test func spokenForms() throws {
    let file = try #require(Bundle.module.url(forResource: "sentences", withExtension: "json"))
    let sentences = try JSONDecoder().decode([Sentence].self, from: Data(contentsOf: file))
    #expect(!sentences.isEmpty)
    for sentence in sentences {
        #expect(SpeechText.spoken(sentence.text) == sentence.spoken)
    }
}
@Test func sentencesKeepTheText() {
    let text = "Birinci cümle. 19. yüzyılda başladı! A. Kemal sordu mu? Evet."
    let parts = SpeechText.sentences(text)
    #expect(parts.joined() == text)
    #expect(parts == ["Birinci cümle. ", "19. yüzyılda başladı! ", "A. Kemal sordu mu? ", "Evet."])
    #expect(SpeechText.sentences("Noktasız metin") == ["Noktasız metin"])
    #expect(SpeechText.sentences("Sayı: 5\nsonraki satır. Son.") == ["Sayı: 5\n", "sonraki satır. ", "Son."])
}
