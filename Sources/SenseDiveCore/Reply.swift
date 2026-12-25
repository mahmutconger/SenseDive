import Foundation

public enum ReplyMode: String, Sendable, CaseIterable {
    case text = "Yazılı", audio = "Sesli", both = "İkisi"
    public var speaks: Bool { self != .text }
    public var showsBody: Bool { self != .audio }
}

public enum ReplyIssue: Error, Hashable {
    case empty, oversize, long, sensitive, noProse
    /// The answer is kept and can be shown, although it was not read automatically.
    public var keepsReply: Bool { self == .long || self == .noProse }
}

public struct Reply: Sendable, Equatable {
    public let original: String
    public let narration: String
    /// Longer answers are kept, but only read when the user asks.
    public static let autoReadLimit = 4000
    public var isLong: Bool { original.count > Self.autoReadLimit }

    public init(_ raw: String) throws {
        guard raw.utf8.count <= 32_768 else { throw ReplyIssue.oversize }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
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
    }
    public mutating func submit(_ text: String) throws -> String? {
        let reply = try Reply(text)
        last = reply
        count += 1
        revealed = false
        guard mode.speaks else { return nil }
        guard !reply.narration.isEmpty else { throw ReplyIssue.noProse }
        guard !reply.isLong else { throw ReplyIssue.long }
        return reply.narration
    }
}
