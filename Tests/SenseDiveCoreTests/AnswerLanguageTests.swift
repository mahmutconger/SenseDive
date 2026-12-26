import Testing
import SenseDiveCore

@Test func theMainLanguageCanChange() {
    #expect(AnswerLanguage.other(in: "The meeting starts tomorrow at three, so please do not be late.", than: "en") == nil)
    #expect(AnswerLanguage.other(in: "Toplantı yarın saat üçte başlayacak, lütfen geç kalma.", than: "en") == "tr")
    #expect(AnswerLanguage.other(in: "Tamam.", than: "en") == nil)
}
@Test(arguments: ReadingLanguage.allCases)
func samplesAreInTheirLanguage(_ language: ReadingLanguage) {
    #expect(AnswerLanguage.other(in: language.sample, than: "") == language.rawValue)
}

@Test(arguments: [
    "Toplantı yarın saat üçte başlayacak, lütfen geç kalma.",
    "GitHub’da pull request açtım, build geçti ve main branch güncel.",
    "Dosyayı Downloads klasöründe buldum ama henüz açmadım.",
    "Tamam.", "OK, done.", "12.500 / 3 = 4.166,67", ""
])
func turkishAndUnclearAnswersStayTurkish(_ text: String) {
    #expect(AnswerLanguage.other(in: text) == nil)
}
@Test(arguments: [
    ("The meeting starts tomorrow at three, so please do not be late.", "en"),
    ("Die Besprechung beginnt morgen um drei Uhr, bitte komm nicht zu spät.", "de"),
    ("La réunion commence demain à trois heures, ne sois pas en retard.", "fr"),
    ("La reunión empieza mañana a las tres, por favor no llegues tarde.", "es")
])
func otherLanguagesAreRecognized(_ text: String, _ code: String) {
    #expect(AnswerLanguage.other(in: text) == code)
}
