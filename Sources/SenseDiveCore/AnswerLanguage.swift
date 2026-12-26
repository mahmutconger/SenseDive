import NaturalLanguage

/// Recognizes answers that are not in the main language. Runs on the Mac.
/// Any doubt means the main language, which is Turkish unless the user chose another one.
public enum AnswerLanguage {
    static let certainty = 0.9
    /// Short texts, such as "Tamam." or "OK, done.", are easily mistaken for another language.
    static let minimumLetters = 20

    /// The language code of the answer, such as "en", or nil to read it in the main one.
    public static func other(in text: String, than main: String = "tr") -> String? {
        let sample = String(text.prefix(2000))
        guard sample.count(where: \.isLetter) >= minimumLetters else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first,
              best.key.rawValue != main, best.key != .undetermined, best.value >= certainty else { return nil }
        return best.key.rawValue
    }
}
