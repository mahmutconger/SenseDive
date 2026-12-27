import Foundation

/// A short request that SenseDive carries out itself, without the Claude API.
public enum SpokenCommand: CaseIterable, Sendable {
    case stop, goOn, again, next, previous, faster, slower, newTopic

    private var phrases: Set<String> {
        switch self {
        case .stop: ["dur", "durdur", "duraklat", "sus", "yeter", "okumayı durdur",
                     "stop", "stop reading", "pause", "be quiet"]
        case .goOn: ["devam", "devam et", "okumaya devam et", "kaldığın yerden devam et",
                     "go on", "continue", "keep reading", "continue reading"]
        case .again: ["tekrar oku", "tekrar et", "tekrarla", "yeniden oku", "bir daha oku", "baştan oku",
                      "read again", "read it again", "read that again", "repeat", "repeat that", "say that again"]
        case .next: ["sonraki cümle", "sonraki cümleye geç", "bu cümleyi atla",
                     "next sentence", "skip this sentence"]
        case .previous: ["önceki cümle", "önceki cümleye dön", "previous sentence"]
        case .faster: ["hızlan", "daha hızlı", "daha hızlı oku", "faster", "read faster", "speed up"]
        case .slower: ["yavaşla", "daha yavaş", "daha yavaş oku", "slower", "read slower", "slow down"]
        case .newTopic: ["yeni konu", "yeni konu aç", "yeni konuya geç", "new topic"]
        }
    }
    private static let polite: Set = ["lütfen", "please"]

    /// Only a text that is nothing but a command counts, so a question that contains one is still a question.
    public init?(_ text: String) {
        let text = text.precomposedStringWithCanonicalMapping
        // Turkish and English turn a capital I into different letters.
        let variants = [text.lowercased(with: Locale(identifier: "tr_TR")), text.lowercased(with: Locale(identifier: "en_US"))].map {
            var words = $0.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            if let last = words.last, Self.polite.contains(last) { words.removeLast() }
            if let first = words.first, Self.polite.contains(first) { words.removeFirst() }
            return words.joined(separator: " ")
        }
        // A question mark asks for an explanation.
        guard !text.contains("?"),
              let found = Self.allCases.first(where: { !$0.phrases.isDisjoint(with: variants) }) else { return nil }
        self = found
    }
}

/// How fast answers are read, compared with the normal speed of the voice.
public enum ReadingSpeed {
    public static let range = 0.75...1.4
    /// Large enough to hear the difference.
    public static func changed(_ speed: Double, faster: Bool) -> Double {
        let next = ((speed + (faster ? 0.15 : -0.15)) * 20).rounded() / 20
        return min(max(next, range.lowerBound), range.upperBound)
    }
}
