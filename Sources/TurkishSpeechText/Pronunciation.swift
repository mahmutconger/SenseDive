import Foundation

/// How one word or phrase should be said, for example "GitHub" as "git hab".
public struct Pronunciation: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var written: String
    public var spoken: String

    public init(written: String, spoken: String, id: UUID = UUID()) {
        self.id = id
        self.written = written
        self.spoken = spoken
    }
    /// An unfinished entry changes nothing, so it never silences a word.
    public var isComplete: Bool { !Self.trim(written).isEmpty && !Self.trim(spoken).isEmpty }

    /// Replaces whole words only, in one pass, so no replacement is replaced again.
    static func apply(_ entries: [Pronunciation], to text: String) -> String {
        // Longer entries first: "GitHub Actions" wins over "GitHub".
        let entries = entries.filter(\.isComplete).sorted { trim($0.written).count > trim($1.written).count }
        guard !entries.isEmpty else { return text }
        let words = entries.map { entry in
            let word = NSRegularExpression.escapedPattern(for: trim(entry.written))
            return isCapitals(entry.written) ? "(\(word))" : "((?i:\(word)))"
        }
        let pattern = #"(?<![\p{L}\p{M}\p{N}])(?:"# + words.joined(separator: "|") + #")(?![\p{L}\p{M}\p{N}])"#
        return SpeechText.replace(pattern, in: text.precomposedStringWithCanonicalMapping) { groups in
            groups.dropFirst().firstIndex { !$0.isEmpty }.map { trim(entries[$0 - 1].spoken) }
        }
    }
    /// "IT" must not change "it", which is a Turkish word.
    private static func isCapitals(_ text: String) -> Bool {
        text.contains(where: \.isUppercase) && !text.contains(where: \.isLowercase)
    }
    private static func trim(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }
}
