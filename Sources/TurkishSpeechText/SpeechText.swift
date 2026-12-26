import Foundation

/// Rewrites numbers, dates and abbreviations the way they are said in Turkish.
/// Only the spoken copy changes. A rule applies only where its meaning is clear:
/// a wrong reading is worse than a clumsy one.
public enum SpeechText {
    /// Your own pronunciations come first, so they win over the rules.
    public static func spoken(_ text: String, pronunciations: [Pronunciation] = []) -> String {
        rules.reduce(Pronunciation.apply(pronunciations, to: text)) { $1.apply(to: $0) }
    }

    /// Splits at sentence ends. Joined, the parts give the same text.
    public static func sentences(_ text: String) -> [String] {
        var parts: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.bySentences, .substringNotRequired]) { _, _, range, _ in
            let part = String(text[range])
            // "19. yüzyıl" and "A. Kemal" are not sentence ends.
            if let previous = parts.last, previous.range(of: openEnd, options: .regularExpression) != nil
                || part.first?.isLowercase == true {
                parts[parts.count - 1] = previous + part
            } else {
                parts.append(part)
            }
        }
        return parts.isEmpty ? [text] : parts
    }
    private static let openEnd = #"(?:\d|(?<!\p{L})\p{Lu})\.\s*$"#

    private struct Rule: Sendable {
        let pattern: String
        /// Gets the match and its groups. Returns nil to leave the text as it is.
        let replacement: @Sendable ([String]) -> String?

        func apply(to text: String) -> String { SpeechText.replace(pattern, in: text, with: replacement) }
    }
    static func replace(_ pattern: String, in text: String, with replacement: ([String]) -> String?) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var result = ""
        var end = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            let groups = (0..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
            }
            result += text[end..<range.lowerBound]
            result += replacement(groups) ?? groups[0]
            end = range.upperBound
        }
        return result + text[end...]
    }

    private static let months = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran",
                                 "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
    private static let units = ["km²": "kilometrekare", "m²": "metrekare", "m³": "metreküp", "km": "kilometre",
                                "cm": "santimetre", "mm": "milimetre", "kg": "kilogram", "°C": "derece", "°": "derece"]
    private static let amount = #"(\d{1,3}(?:\.\d{3})+|\d+)(?:,(\d{2}))?"#

    @Sendable private static func lira(_ whole: String, _ cents: String) -> String {
        let lira = whole.replacingOccurrences(of: ".", with: "") + " lira"
        guard let kurus = Int(cents), kurus > 0 else { return lira }
        return lira + " \(kurus) kuruş"
    }
    /// Keeps the period when the abbreviation also ends the sentence.
    private static func short(_ pattern: String, _ expansion: String) -> [Rule] {
        [Rule(pattern: pattern + #"\.(?=\s+[\p{Ll}\d]|\s*[,;:)])"#) { _ in expansion },
         Rule(pattern: pattern + #"\."#) { _ in expansion + "." }]
    }

    private static let rules: [Rule] = [
        // 25.12.2026
        Rule(pattern: #"(?<![\d.])(\d{1,2})\.(\d{1,2})\.(\d{4})(?!\d|\.\d)"#) { g in
            guard let day = Int(g[1]), (1...31).contains(day), let month = Int(g[2]), (1...12).contains(month) else { return nil }
            return "\(day) \(months[month - 1]) \(g[3])"
        },
        // saat 14.30. Without "saat" it could be a decimal number.
        Rule(pattern: #"(?<!\p{L})([Ss]aat\s+)(\d{1,2})[.:](\d{2})(?!\d|[.,:]\d)"#) { g in
            guard let hour = Int(g[2]), hour < 24, let minute = Int(g[3]), minute < 60 else { return nil }
            return g[1] + "\(hour)" + (minute == 0 ? "" : " \(g[3])")
        },
        // 1.250,50 TL and ₺50. A suffix as in "TL’ye" would no longer fit the word.
        Rule(pattern: #"(?<![\d.,\p{L}])"# + amount + #"\s?(?:TL|₺)(?![\p{L}\p{N}'’])"#) { lira($0[1], $0[2]) },
        Rule(pattern: #"₺\s?"# + amount + #"(?!\d|[.,]\d|['’])"#) { lira($0[1], $0[2]) },
        // %12,5 and 12,5%
        Rule(pattern: #"%\s?(?=\d)"#) { _ in "yüzde " },
        Rule(pattern: #"(?<![\d.,])(\d+(?:[.,]\d+)?)\s?%"#) { "yüzde \($0[1])" },
        // 85.372.377, but not v2.100 or an IP address
        Rule(pattern: #"(?<![\p{L}\d.,])[1-9]\d{0,2}(?:\.\d{3})+(?!\d|\.\d)"#) { $0[0].replacingOccurrences(of: ".", with: "") },
        // -5, but not 2020-2021
        Rule(pattern: #"(?<![\p{L}\p{N})])[-−](?=\d)"#) { _ in "eksi " },
        Rule(pattern: #"(\d+(?:,\d+)?)\s?km/(?:sa|h)(?![\p{L}'’])"#) { "saatte \($0[1]) kilometre" },
        Rule(pattern: #"(\d)\s?(km²|m²|m³|km|cm|mm|kg|°C|°)(?![\p{L}\p{N}'’/²³])"#) { g in units[g[2]].map { "\(g[1]) \($0)" } },
        Rule(pattern: #"(?<!\p{L})Prof\.(?=\s?\p{Lu})"#) { _ in "Profesör" },
        Rule(pattern: #"(?<!\p{L})Doç\.(?=\s?\p{Lu})"#) { _ in "Doçent" },
        Rule(pattern: #"(?<!\p{L})Dr\.(?=\s?\p{Lu})"#) { _ in "Doktor" },
        Rule(pattern: #"(?<!\p{L})[Öö]rn\."#) { _ in "örneğin" },
        Rule(pattern: #"(?<!\p{L})[Bb]kz\."#) { _ in "bakınız" },
        Rule(pattern: #"(?<!\p{L})M\.Ö\."#) { _ in "milattan önce" },
        Rule(pattern: #"(?<!\p{L})M\.S\."#) { _ in "milattan sonra" },
        Rule(pattern: #"\s&\s"#) { _ in " ve " },
        Rule(pattern: #"≈\s?(?=\d)"#) { _ in "yaklaşık " }
    ] + short(#"(?<!\p{L})vb"#, "ve benzeri") + short(#"(?<!\p{L})vs"#, "vesaire") + short(#"(?<=\d\.)\s?yy"#, " yüzyıl")
}
