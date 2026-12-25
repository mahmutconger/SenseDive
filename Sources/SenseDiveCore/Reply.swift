import Foundation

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
    public let narration: String
    /// Longer answers are kept, but only read when the user asks.
    public static let autoReadLimit = 4000
    public var isLong: Bool { original.count > Self.autoReadLimit }
    /// True if the text ended with the mark that the custom instruction asks for.
    public let isComplete: Bool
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
        var text = clean
        for (pattern, replacement) in [
            (#"(?s)(?:```|~~~).*?(?:```|~~~|$)"#, " "),
            (#"\[([^\]]+)\]\([^)]+\)"#, "$1"),
            (#"(?i)\b(?:https?://|www\.)\S+"#, " "),
            (#"(?m)^\s*(?:#{1,6}|[-*+>])\s+"#, ""),
            (#"\*\*|__|`"#, ""),
            (#"\s+"#, " ")
        ] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        narration = text.trimmingCharacters(in: .whitespacesAndNewlines)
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

public struct Session: Sendable {
    public private(set) var last: Reply?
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
        last = nil
        count = 0
        revealed = false
        lastPart = nil
    }
    /// True if the text equals the newest submission. Only meaningful right after it:
    /// equal answers to separate questions must both be read.
    public func isRepeat(_ text: String) -> Bool {
        lastPart == text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Adds a further part to the current answer and returns what is new to read.
    public mutating func append(_ text: String) throws -> String? {
        guard let previous = last else { return try submit(text) }
        // The filter sees both parts, so a label and its secret cannot be split.
        let joined = try Reply(previous.original + "\n\n" + text)
        let part = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Taking the rest of the joined text keeps code blocks that span parts silent.
        let fresh = joined.narration.hasPrefix(previous.narration)
            ? joined.narration.dropFirst(previous.narration.count).trimmingCharacters(in: .whitespaces)
            : (try? Reply(part))?.narration ?? ""
        last = joined
        if joined.isComplete { knowsEndMark = true }
        lastPart = part
        guard mode.speaks, !fresh.isEmpty else { return nil }
        guard !joined.isLong else { throw ReplyIssue.long }
        return fresh
    }
    public mutating func submit(_ text: String) throws -> String? {
        let reply = try Reply(text)
        last = reply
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
