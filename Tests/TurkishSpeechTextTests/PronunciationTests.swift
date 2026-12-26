import Testing
import TurkishSpeechText

private func say(_ text: String, _ entries: [(String, String)]) -> String {
    SpeechText.spoken(text, pronunciations: entries.map { Pronunciation(written: $0.0, spoken: $0.1) })
}

@Test func wholeWordsChangeAndSuffixesStay() {
    let entries = [("GitHub", "git hab")]
    #expect(say("GitHub’a yükledim, github güncel.", entries) == "git hab’a yükledim, git hab güncel.")
    #expect(say("GitHub'dan indir.", entries) == "git hab'dan indir.")
    #expect(say("GitHubcu bir ekip.", entries) == "GitHubcu bir ekip.")
}
@Test func capitalsMatchOnlyCapitals() {
    #expect(say("IT ekibi geldi, it havladı.", [("IT", "ay ti")]) == "ay ti ekibi geldi, it havladı.")
}
@Test func longestEntryWinsAndNothingIsReplacedTwice() {
    let entries = [("GitHub", "git hab"), ("GitHub Actions", "git hab ekşıns"), ("hab", "x")]
    #expect(say("GitHub Actions ve GitHub", entries) == "git hab ekşıns ve git hab")
}
@Test func symbolsAreLiteral() {
    #expect(say("C++ ve a.b, axb", [("C++", "si artı artı"), ("a.b", "a nokta b")]) == "si artı artı ve a nokta b, axb")
    #expect(say("Fiyat", [("Fiyat", "$1 \\0")]) == "$1 \\0")
}
@Test func unfinishedEntriesChangeNothing() {
    #expect(say("API hazır.", [("API", " "), ("", "x"), (" ", "y")]) == "API hazır.")
}
@Test func readingRulesStillApply() {
    #expect(say("API %5 hızlandı.", [("API", "a pe i")]) == "a pe i yüzde 5 hızlandı.")
}
