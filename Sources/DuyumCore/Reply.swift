import Foundation

public enum ReplyMode: String, Sendable, CaseIterable {
    case text = "Yazılı", audio = "Sesli", both = "İkisi"
    public var speaks: Bool { self != .text }
    public var showsBody: Bool { self != .audio }
}

public enum ReplyIssue: Error, Equatable {
    case empty, long, sensitive, noProse
}

public struct Reply: Sendable, Equatable {
    public let original: String
    public let narration: String

    public init(_ raw: String) throws {
        guard raw.utf8.count <= 32_768 else { throw ReplyIssue.long }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw ReplyIssue.empty }
        guard clean.count <= 4000 else { throw ReplyIssue.long }
        // A last line of defense, not a guarantee of secret detection.
        let checks = [
            #"(?i)(?:sk-(?:proj-)?[a-z0-9_-]{10,}|gh[pousr]_[a-z0-9]{12,}|AKIA[A-Z0-9]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|bearer\s+\S+)"#,
            #"(?i)(?:parola|şifre|password|passcode|pin kod|api[ _-]?(?:key|anahtar)|access[ _-]?token|gizli anahtar|doğrulama kod|güvenlik kod|tek kullanımlık|verification code|\botp\b)"#,
            #"(?:^|\D)(?:\d[ -]?){13,19}(?:$|\D)"#,
            #"^\s*\d{4,8}\s*$"#
        ]
        if checks.contains(where: { clean.range(of: $0, options: .regularExpression) != nil }) {
            throw ReplyIssue.sensitive
        }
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
        return reply.narration
    }
}
