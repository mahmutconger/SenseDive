/// Languages with their own voice setting. Answers in other languages use the system voice for them.
public enum ReadingLanguage: String, Sendable, CaseIterable, Identifiable {
    case turkish = "tr", english = "en", german = "de", french = "fr", spanish = "es", italian = "it"

    public var id: String { rawValue }
    public var sample: String {
        switch self {
        case .turkish: "Merhaba. Türkçe seslendirme hazır."
        case .english: "Hello. English speech is ready."
        case .german: "Hallo. Die deutsche Sprachausgabe ist bereit."
        case .french: "Bonjour. La lecture en français est prête."
        case .spanish: "Hola. La lectura en español está lista."
        case .italian: "Ciao. La lettura in italiano è pronta."
        }
    }
}
