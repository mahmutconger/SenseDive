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
    public static func hasEndMark(_ text: String) -> Bool {
        text.range(of: endMark, options: .regularExpression) != nil
    }

    /// A whole answer comes from a source that does not use the end mark.
    public init(_ raw: String, isWhole: Bool = false) throws {
        guard raw.utf8.count <= 32_768 else { throw ReplyIssue.oversize }
        let mark = isWhole ? nil : raw.range(of: Self.endMark, options: .regularExpression)
        isComplete = isWhole || mark != nil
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
        FilePath.shorten(&text)
        let hasTable = MarkdownTable.rewrite(&text)
        // Headings and list items often have no period, so they would run into the next line.
        let end = MarkdownTable.rowEnd
        text.replace(#"(?m)^[ \t]*#{1,6}[ \t]+(.+)$"#) { end + $0[1] + end }
        text.replace(#"(?m)^[ \t]*\d{1,2}[.)][ \t]+"#) { end + $0[0] }
        text.replace(#"(?<![.!?…:;,\s])[ \t]*\n[ \t]*\n"#) { _ in end }
        for (pattern, replacement) in [
            (#"(?m)^\s*(?:#{1,6}|[-*+>])\s+"#, end),
            (#"\*\*|__|`"#, ""),
            (#"\s+"#, " "),
            (" ?(?:\(end) ?)+", "\n"),
            (#"^\s+|\s+$"#, "")
        ] {
            text.replace(pattern) { _ in replacement }
        }
        // A column name can label a secret that the filter could not see in the table.
        guard !hasTable || !SecretFilter.matches(text.text) else { throw ReplyIssue.sensitive }
        tracked = text
    }
    /// Where reading continues in the narration for a place in `original`. Nil if nothing follows.
    public func narrationOffset(at place: Int) -> Int? { tracked.position(after: place) }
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
    public let source: ReplySource
    public fileprivate(set) var reply: Reply
}

public struct Session: Sendable {
    public static let answerLimit = 10
    /// The newest answers, oldest first. Only in memory.
    public private(set) var answers: [Answer] = []
    /// The answer on screen: the newest one, unless an older one was chosen.
    public private(set) var currentID: Int?
    public var current: Answer? { answers.first { $0.id == currentID } }
    public var last: Reply? { current?.reply }
    /// Answers that arrived while another one was being read, oldest first.
    public private(set) var waiting: [Answer] = []
    private var nextID = 1
    /// The number of the answer that was accepted last.
    public var newestID: Int { nextID - 1 }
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
        waiting = []
        currentID = nil
        count = 0
        revealed = false
        lastPart = nil
    }
    /// Shows an older answer again. The next one that arrives replaces it on screen.
    public mutating func recall(_ id: Int) {
        if let place = waiting.firstIndex(where: { $0.id == id }) { add(waiting.remove(at: place)) }
        guard answers.contains(where: { $0.id == id }) else { return }
        currentID = id
        revealed = false
    }
    /// Keeps an answer without showing it.
    public mutating func hold(_ text: String, from source: ReplySource, at date: Date = .now) throws {
        waiting.append(try answer(text, source, date))
        waiting.removeFirst(max(waiting.count - Self.answerLimit, 0))
        count += 1
    }
    /// Shows the answer that has waited longest. False if there is none.
    public mutating func showWaiting() -> Bool {
        guard let next = waiting.first else { return false }
        recall(next.id)
        return true
    }
    /// Removes the answers of one source, for example when it closes.
    public mutating func forget(_ source: ReplySource) {
        answers.removeAll { $0.source == source }
        waiting.removeAll { $0.source == source }
        lastPart = nil
        if current == nil {
            currentID = answers.last?.id
            revealed = false
        }
        if answers.isEmpty, waiting.isEmpty { count = 0 }
    }
    private mutating func answer(_ text: String, _ source: ReplySource, _ date: Date) throws -> Answer {
        let reply = try Reply(text, isWhole: source.sendsWholeAnswers)
        defer { nextID += 1 }
        return Answer(id: nextID, date: date, source: source, reply: reply)
    }
    private mutating func add(_ answer: Answer) {
        answers.append(answer)
        answers.removeFirst(max(answers.count - Self.answerLimit, 0))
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
    /// Shows more of a whole answer that is still being written. Returns what is new to read if it is on screen.
    public mutating func grow(_ id: Int, to text: String) throws -> String? {
        let reply = try Reply(text, isWhole: true)
        if let place = waiting.firstIndex(where: { $0.id == id }) { waiting[place].reply = reply }
        guard let place = answers.firstIndex(where: { $0.id == id }) else { return nil }
        let read = answers[place].reply.original.utf16.count
        answers[place].reply = reply
        let fresh = reply.narration(after: read)
        guard id == currentID, mode.speaks, !fresh.isEmpty else { return nil }
        guard !reply.isLong else { throw ReplyIssue.long }
        return fresh
    }
    public mutating func submit(_ text: String, from source: ReplySource = .panel, at date: Date = .now) throws -> String? {
        let answer = try answer(text, source, date)
        let reply = answer.reply
        add(answer)
        currentID = answer.id
        if reply.isComplete, !source.sendsWholeAnswers { knowsEndMark = true }
        lastPart = text.trimmingCharacters(in: .whitespacesAndNewlines)
        count += 1
        revealed = false
        guard mode.speaks else { return nil }
        guard !reply.narration.isEmpty else { throw ReplyIssue.noProse }
        guard !reply.isLong else { throw ReplyIssue.long }
        return reply.narration
    }
}
