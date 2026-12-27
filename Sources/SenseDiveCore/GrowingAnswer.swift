import Foundation
import TurkishSpeechText

/// An answer that is still being written. Reading begins with its first finished sentence.
public struct GrowingAnswer: Sendable {
    public private(set) var text = ""
    /// How much of the text will not change its meaning any more.
    private var settled = 0
    public init() {}

    /// Returns the text up to the last finished sentence if there is a new one.
    public mutating func add(_ piece: String) -> String? {
        text += text.isEmpty ? String(piece.drop(while: \.isWhitespace)) : piece
        let rest = (text as NSString).substring(from: settled)
        // The last sentence can still go on, as "3." does in "3.5".
        var ready = SpeechText.sentences(rest).dropLast().joined()
        // Rows get their column names only once the table is known to be one.
        if let table = ready.range(of: #"(?:(?<=\n)|^)[ \t]*\|[^\n]*\n?(?:[ \t]*\|[^\n]*\n?)*\z"#, options: .regularExpression) {
            ready.removeSubrange(table)
        }
        // A bare number would look like a code to the secret filter before its sentence follows.
        let next = settled + ready.utf16.count
        let whole = (text as NSString).substring(to: next)
        guard next > settled, whole.contains(where: \.isLetter) else { return nil }
        settled = next
        return whole
    }
    /// The text so far is complete, as before a step. What follows begins a new paragraph.
    public mutating func endPart() -> String? {
        let whole = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard whole.contains(where: \.isLetter) else { return nil }
        text = whole + "\n\n"
        settled = text.utf16.count
        return whole
    }
}
