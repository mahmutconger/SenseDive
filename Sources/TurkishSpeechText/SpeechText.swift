import Foundation

/// Rewrites numbers, dates and abbreviations the way they are said in Turkish.
/// Only the spoken copy changes. A rule applies only where its meaning is clear:
/// a wrong reading is worse than a clumsy one.
public enum SpeechText {
    /// Your own pronunciations come first, so they win over the rules.
    public static func spoken(_ text: String, pronunciations: [Pronunciation] = []) -> String {
        rewrite(text, pronunciations).text
    }
    /// The spoken form of each sentence, with its place in the given text.
    /// Text in another language is only split, because every rule here is about Turkish.
    public static func spokenSentences(_ text: String, pronunciations: [Pronunciation] = [],
                                       isTurkish: Bool = true) -> [SpokenSentence] {
        let spoken = isTurkish ? rewrite(text, pronunciations) : TrackedText(text)
        var offset = 0
        return sentences(spoken.text).map { sentence in
            let range = offset..<(offset + sentence.utf16.count)
            offset = range.upperBound
            return SpokenSentence(text: sentence, source: spoken.source(of: range))
        }
    }
    private static func rewrite(_ text: String, _ pronunciations: [Pronunciation]) -> TrackedText {
        var result = TrackedText(text)
        Pronunciation.apply(pronunciations, to: &result)
        for rule in rules { result.replace(rule.pattern, with: rule.replacement) }
        return result
    }

    /// Splits at sentence ends and after line breaks. Joined, the parts give the same text.
    public static func sentences(_ text: String) -> [String] {
        var parts: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.byParagraphs, .substringNotRequired]) { _, _, range, _ in
            parts += lineSentences(String(text[range]))
        }
        return parts.isEmpty ? [text] : parts
    }
    private static func lineSentences(_ text: String) -> [String] {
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
    }

    private static let months = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran",
                                 "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
    private static let units = ["km²": "kilometrekare", "m²": "metrekare", "m³": "metreküp", "km": "kilometre",
                                "cm": "santimetre", "mm": "milimetre", "kg": "kilogram", "ml": "mililitre", "°C": "derece", "°": "derece",
                                "KB": "kilobayt", "kB": "kilobayt", "MB": "megabayt", "GB": "gigabayt", "TB": "terabayt",
                                "Mb": "megabit", "Gb": "gigabit", "ms": "milisaniye",
                                "kHz": "kilohertz", "MHz": "megahertz", "GHz": "gigahertz", "kWh": "kilovatsaat"]
    private static let currencies = ["TL": ("lira", "kuruş"), "₺": ("lira", "kuruş"), "$": ("dolar", "sent"), "USD": ("dolar", "sent"),
                                     "€": ("avro", "sent"), "EUR": ("avro", "sent"), "£": ("sterlin", "peni"), "GBP": ("sterlin", "peni")]
    private static let currency = #"(TL|USD|EUR|GBP|[₺$€£])"#
    private static let scale = "(?:bin|milyon|milyar|trilyon)"
    /// Not "$50’ye", "$50M", "$10-20" or a number that goes on.
    private static let amountEnd = #"(?![\p{L}\d'’]|[.,]\d|\s?[-–]\s?\d|\s"# + scale + #"(?!\p{L}))"#
    private static let amount = #"(\d{1,3}(?:\.\d{3})+|\d+)(?:,(\d{2}))?"#

    @Sendable private static func money(_ whole: String, _ cents: String, _ currency: String) -> String? {
        guard let (unit, part) = currencies[currency] else { return nil }
        let amount = whole.filter(\.isNumber) + " " + unit
        guard let cents = Int(cents), cents > 0 else { return amount }
        return amount + " \(cents) \(part)"
    }
    @Sendable private static func prefixed(_ g: [String]) -> String? {
        // "$1" is more often a placeholder in code than a price.
        if g[1] == "$", g[2].count == 1, g[3].isEmpty { return nil }
        return money(g[2], g[3], g[1])
    }
    /// Up to 39, which covers centuries, rulers and chapters.
    private static let roman = "(X{0,3}(?:IX|IV|V?I{0,3}))"
    private static func number(_ roman: String) -> Int {
        let values = roman.map { $0 == "X" ? 10 : $0 == "V" ? 5 : 1 }
        return values.indices.reduce(0) { sum, i in
            i + 1 < values.count && values[i] < values[i + 1] ? sum - values[i] : sum + values[i]
        }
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
        // $1,5 milyar and 5 milyon TL
        Rule(pattern: #"(?<![\p{L}\p{N}])([₺$€£])\s?(\d{1,3}(?:[.,]\d{1,2})?\s"# + scale + #")(?![\p{L}'’])"#) { g in
            currencies[g[1]].map { g[2].replacingOccurrences(of: ".", with: ",") + " " + $0.0 }
        },
        Rule(pattern: #"(\d\s"# + scale + #")\s?"# + currency + #"(?![\p{L}\p{N}'’])"#) { g in currencies[g[2]].map { g[1] + " " + $0.0 } },
        // 1.250,50 TL and ₺50. A suffix as in "TL’ye" would no longer fit the word.
        Rule(pattern: #"(?<![\d.,\p{L}])"# + amount + #"\s?"# + currency + #"(?![\p{L}\p{N}'’])"#) { money($0[1], $0[2], $0[3]) },
        Rule(pattern: #"(?<![\p{L}\p{N}])([₺$€£])\s?"# + amount + amountEnd, replacement: prefixed),
        // $1,250.50, as written in English
        Rule(pattern: #"(?<![\p{L}\p{N}])([$€£])\s?(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{2}))?"# + amountEnd, replacement: prefixed),
        // %12,5 and 12,5%
        Rule(pattern: #"%\s?(?=\d)"#) { _ in "yüzde " },
        Rule(pattern: #"(?<![\d.,])(\d+(?:[.,]\d+)?)\s?%"#) { "yüzde \($0[1])" },
        // 85.372.377, but not v2.100 or an IP address
        Rule(pattern: #"(?<![\p{L}\d.,])[1-9]\d{0,2}(?:\.\d{3})+(?!\d|\.\d)"#) { $0[0].replacingOccurrences(of: ".", with: "") },
        // 2019-2023 arasında. Without "arası" it could be a season, a score or a code.
        Rule(pattern: #"(?<![\p{L}\p{N}₺$€£.,:/–-])(\d+(?:,\d+)?)\s?[-–]\s?((?:yüzde )?\d+(?:,\d+)?)(?=(?:\s\p{L}+)?\s+aras[ıi])"#) {
            "\($0[1]) ile \($0[2])"
        },
        // -5, but not 2020-2021
        Rule(pattern: #"(?<![\p{L}\p{N})])[-−](?=\d)"#) { _ in "eksi " },
        Rule(pattern: #"(\d+(?:,\d+)?)\s?km/(?:sa|h)(?![\p{L}'’])"#) { "saatte \($0[1]) kilometre" },
        Rule(pattern: #"(\d+(?:[.,]\d+)?)\s?([KkMG]B|[MG]b)(?:/sn?|ps)(?![\p{L}'’])"#) { g in
            units[g[2]].map { "saniyede \(g[1]) \($0)" }
        },
        Rule(pattern: #"(\d)\s?(km²|m²|m³|km|cm|mm|kg|ml|°C|°|[KkMGT]B|ms|[kMG]Hz|kWh)(?![\p{L}\p{N}'’/²³])"#) { g in units[g[2]].map { "\(g[1]) \($0)" } },
        Rule(pattern: #"(?<!\p{L})Prof\.(?=\s?\p{Lu})"#) { _ in "Profesör" },
        Rule(pattern: #"(?<!\p{L})Doç\.(?=\s?\p{Lu})"#) { _ in "Doçent" },
        Rule(pattern: #"(?<!\p{L})Dr\.(?=\s?\p{Lu})"#) { _ in "Doktor" },
        Rule(pattern: #"(?<!\p{L})[Öö]rn\."#) { _ in "örneğin" },
        Rule(pattern: #"(?<!\p{L})[Bb]kz\."#) { _ in "bakınız" },
        Rule(pattern: #"(?<!\p{L})M\.Ö\."#) { _ in "milattan önce" },
        Rule(pattern: #"(?<!\p{L})M\.S\."#) { _ in "milattan sonra" },
        // XIX. yüzyıl. The voice reads "19." as an ordinal. One letter alone is often an initial.
        Rule(pattern: #"(?<![\p{L}\p{N}.'’])"# + roman
            + #"\.(?=\s?(?:yy|(?i:yüzyıl|asır|bölüm|kısım|cilt|sınıf|madde|dönem|meşrutiyet)|Dünya Savaş))"#) { g in
            g[1].isEmpty ? nil : "\(number(g[1]))."
        },
        // II. Mahmut, but not "Rocky II. Sonra"
        Rule(pattern: #"(?<![\p{L}\p{N}.'’])(?:(?<=(?:Sultan|Padişah|Kral|Kraliçe|Papa|Çar) )|(?<!\p{Lu}[\p{L}'’]{0,30} ))"#
            + roman + #"\.(?=\s+\p{Lu}\p{Ll})"#) { g in
            g[1].count < 2 ? nil : "\(number(g[1]))."
        },
        Rule(pattern: #"\s&\s"#) { _ in " ve " },
        Rule(pattern: #"≈\s?(?=\d)"#) { _ in "yaklaşık " }
    ] + short(#"(?<!\p{L})vb"#, "ve benzeri") + short(#"(?<!\p{L})vs"#, "vesaire") + short(#"(?<=\d\.)\s?yy"#, " yüzyıl")
        + short(#"(?<=\d)\s?dk"#, " dakika") + short(#"(?<=\d)\s?sn"#, " saniye") + [
            Rule(pattern: #"(?<=\d)\s?dk(?![\p{L}\p{N}'’])"#) { _ in " dakika" },
            Rule(pattern: #"(?<=\d)\s?sn(?![\p{L}\p{N}'’])"#) { _ in " saniye" }
        ]
}

public struct SpokenSentence: Sendable, Equatable {
    public let text: String
    /// UTF-16 offsets in the text that was given. Nil if the sentence has no visible text.
    public let source: Range<Int>?
    public init(text: String, source: Range<Int>?) {
        self.text = text
        self.source = source
    }
}
