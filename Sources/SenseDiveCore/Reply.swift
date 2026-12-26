import Foundation
import TurkishSpeechText

public enum ReplyMode: String, Sendable, CaseIterable {
    case text = "Yazılı", audio = "Sesli", both = "İkisi"
    public var speaks: Bool { self != .text }
    public var showsBody: Bool { self != .audio }
}

public enum ReplyIssue: Error, Hashable {
    case empty, oversize, long, sensitive, noProse
    /// Too many answers in a short time, which can be an echo.
    case tooOften
    /// The answer is kept and can be shown, although it was not read automatically.
    public var keepsReply: Bool { self == .long || self == .noProse || self == .tooOften }
}

public struct Reply: Sendable, Equatable {
    public let original: String
    public var narration: String { tracked.text }
    /// The narration, with the place of each piece in `original`.
    private let tracked: TrackedText
    /// Longer answers are kept, but only read when the user asks.
    public static let autoReadLimit = 4000
    public var isLong: Bool { original.count > Self.autoReadLimit }
    /// True if the text ended with the mark that the custom instruction asks for.
    public let isComplete: Bool
    /// What the answer has but is not read. The label of a link is read, so only bare addresses count.
    public let leavesOutCode: Bool
    public let leavesOutAddress: Bool
    private static let endMark = #"(?i)\s*\[son\]\s*$"#

    public init(_ raw: String) throws {
        guard raw.utf8.count <= 32_768 else { throw ReplyIssue.oversize }
        let mark = raw.range(of: Self.endMark, options: .regularExpression)
        isComplete = mark != nil
        // The mark goes first, so it cannot hide a bare code from the filter.
        let clean = raw[..<(mark?.lowerBound ?? raw.endIndex)].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw ReplyIssue.empty }
        guard !SecretFilter.matches(clean) else { throw ReplyIssue.sensitive }
        original = clean
        var text = TrackedText(clean)
        var code = false, address = false
        text.replace(#"(?s)(?:```|~~~).*?(?:```|~~~|$)"#) { _ in code = true; return " " }
        text.replace(#"\[([^\]]+)\]\([^)]+\)"#) { $0[1] }
        text.replace(#"(?i)\b(?:https?://|www\.)[^\s|]+"#) { _ in address = true; return " " }
        (leavesOutCode, leavesOutAddress) = (code, address)
        let hasTable = MarkdownTable.rewrite(&text)
        for (pattern, replacement) in [
            (#"(?m)^\s*(?:#{1,6}|[-*+>])\s+"#, ""),
            (#"\*\*|__|`"#, ""),
            (#"\s+"#, " "),
            (" ?(?:\(MarkdownTable.rowEnd) ?)+", "\n"),
            (#"^\s+|\s+$"#, "")
        ] {
            text.replace(pattern) { _ in replacement }
        }
        // A column name can label a secret that the filter could not see in the table.
        guard !hasTable || !SecretFilter.matches(text.text) else { throw ReplyIssue.sensitive }
        tracked = text
    }
    /// What there is to read from the part of `original` after this offset.
    func narration(after offset: Int) -> String {
        tracked.text(after: offset).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Where a part that ends the narration begins in it.
    public func offset(ofEnding part: String) -> Int? {
        narration.hasSuffix(part) ? narration.utf16.count - part.utf16.count : nil
    }
    /// Finds a piece of a part that is being read in `original`. The part begins at `offset` in the narration.
    /// Nil if the narration has changed since, so a wrong place is never shown.
    public func place(of piece: Range<Int>, in part: String, at offset: Int) -> Range<Int>? {
        let whole = NSRange(location: offset, length: part.utf16.count)
        let text = narration as NSString
        guard offset >= 0, whole.upperBound <= text.length, text.substring(with: whole) == part else { return nil }
        return tracked.source(of: (piece.lowerBound + offset)..<(piece.upperBound + offset))
    }
}

// A deliberate Return in our own field is the only commit boundary.
// A second Return on the cleared field is empty. Equal answers in subsequent
// submissions must remain possible, so there is no global text cache.
public struct PlaybackGate: Sendable {
    public private(set) var active: UUID?
    public init() {}
    @discardableResult public mutating func begin() -> UUID {
        let token = UUID()
        active = token
        return token
    }
    public mutating func stop() { active = nil }
    @discardableResult public mutating func finish(_ token: UUID) -> Bool {
        guard active == token else { return false }
        active = nil
        return true
    }
}

/// An accepted answer. Refused text never becomes one.
public struct Answer: Sendable, Identifiable {
    public let id: Int
    public let date: Date
    public fileprivate(set) var reply: Reply
}

public struct Session: Sendable {
    public static let answerLimit = 10
    /// The newest answers, oldest first. Only in memory.
    public private(set) var answers: [Answer] = []
    /// The answer on screen: the newest one, unless an older one was chosen.
    public private(set) var currentID: Int?
    public var last: Reply? { answers.first { $0.id == currentID }?.reply }
    public var showsOlder: Bool { currentID != answers.last?.id }
    public private(set) var mode: ReplyMode
    public private(set) var revealed = false
    public private(set) var count = 0
    /// The newest submission as it was typed, to recognize an immediate repeat.
    private var lastPart: String?
    /// Skydive has sent the end mark, so its custom instruction asks for it.
    private var knowsEndMark = false
    /// The end mark is missing although earlier answers had it.
    public var mayBeCut: Bool { knowsEndMark && last?.isComplete == false }
    public var visibleText: String? { mode.showsBody || revealed ? last?.original : nil }
    public init(mode: ReplyMode) { self.mode = mode }
    public mutating func setMode(_ value: ReplyMode) {
        mode = value
        revealed = false
    }
    public mutating func toggleBody() { revealed.toggle() }
    public mutating func clear() {
        answers = []
        currentID = nil
        count = 0
        revealed = false
        lastPart = nil
    }
    /// Shows an older answer again. The next one that arrives replaces it on screen.
    public mutating func recall(_ id: Int) {
        guard answers.contains(where: { $0.id == id }) else { return }
        currentID = id
        revealed = false
    }
    /// True if the text equals the newest submission. Only meaningful right after it:
    /// equal answers to separate questions must both be read.
    public func isRepeat(_ text: String) -> Bool {
        lastPart == text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Adds a further part to the current answer and returns what is new to read.
    public mutating func append(_ text: String) throws -> String? {
        guard let previous = last, !showsOlder else { return try submit(text) }
        // The filter sees both parts, so a label and its secret cannot be split.
        let joined = try Reply(previous.original + "\n\n" + text)
        let part = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Taking the rest of the joined text keeps code blocks that span parts silent,
        // and reads table rows with the column names from an earlier part.
        let fresh = joined.narration(after: previous.original.utf16.count)
        answers[answers.count - 1].reply = joined
        if joined.isComplete { knowsEndMark = true }
        lastPart = part
        guard mode.speaks, !fresh.isEmpty else { return nil }
        guard !joined.isLong else { throw ReplyIssue.long }
        return fresh
    }
    public mutating func submit(_ text: String, at date: Date = .now) throws -> String? {
        let reply = try Reply(text)
        let id = (answers.last?.id ?? 0) + 1
        answers.append(Answer(id: id, date: date, reply: reply))
        answers.removeFirst(max(answers.count - Self.answerLimit, 0))
        currentID = id
        if reply.isComplete { knowsEndMark = true }
        lastPart = text.trimmingCharacters(in: .whitespacesAndNewlines)
        count += 1
        revealed = false
        guard mode.speaks else { return nil }
        guard !reply.narration.isEmpty else { throw ReplyIssue.noProse }
        guard !reply.isLong else { throw ReplyIssue.long }
        return reply.narration
    }
}
