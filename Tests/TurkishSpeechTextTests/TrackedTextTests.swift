import Foundation
import Testing
import TurkishSpeechText

private func sources(_ text: String, _ entries: [Pronunciation] = []) -> [String] {
    SpeechText.spokenSentences(text, pronunciations: entries).map { sentence in
        sentence.source.map { (text as NSString).substring(with: NSRange($0)) } ?? ""
    }
}

@Test func sentencesKnowWhereTheyCameFrom() {
    #expect(sources("Oran %5 arttı. Fiyat 1.250,50 TL. Son.") == ["Oran %5 arttı.", "Fiyat 1.250,50 TL.", "Son."])
}
@Test func changesAtTheEdgesKeepTheirPlace() {
    #expect(sources("%5 arttı. Kaldı 5 km. Bitti.") == ["%5 arttı.", "Kaldı 5 km.", "Bitti."])
    #expect(sources("API hazır. Yeni API", [Pronunciation(written: "API", spoken: "a pe i")]) == ["API hazır.", "Yeni API"])
}
@Test func offsetsCountTheTypedForm() {
    // A decomposed "ş" and the emoji take two units each.
    #expect(sources("Bas\u{327}la 👍 şimdi. Tamam.") == ["Bas\u{327}la 👍 şimdi.", "Tamam."])
}
@Test func trackingDoesNotChangeTheSpokenText() {
    let text = "Prof. Dr. Ayşe Işık, 25.12.2026 günü saat 14.30’da geldi. Hava -5 derece."
    #expect(SpeechText.spokenSentences(text).map(\.text).joined() == SpeechText.spoken(text))
}
@Test func replacementsOfReplacementsPointToTheSource() {
    var text = TrackedText("a bc d")
    text.replace("bc") { _ in "xyz" }
    text.replace("yz d") { _ in "!" }
    #expect(text.text == "a x!")
    #expect(text.source(of: 2..<3) == 2..<4)
    #expect(text.source(of: 3..<4) == 2..<6)
    #expect(text.source(of: 1..<2) == nil)
    #expect(text.source(of: 0..<9) == nil)
}
