/// Where an answer came from.
/// Sources only bring text in. Nothing passes an answer from one to another.
public struct ReplySource: Hashable, Sendable {
    public let id: String
    /// The source sends finished answers, never parts, and does not use the end mark.
    public let sendsWholeAnswers: Bool
    public init(id: String, sendsWholeAnswers: Bool = false) {
        self.id = id
        self.sendsWholeAnswers = sendsWholeAnswers
    }

    public static let panel = ReplySource(id: "panel")
    /// Each session is a conversation of its own.
    public static func claudeCode(session: String) -> ReplySource {
        ReplySource(id: "claude-code/" + session, sendsWholeAnswers: true)
    }
}
