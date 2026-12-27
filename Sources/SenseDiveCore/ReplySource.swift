/// Where an answer came from.
/// Sources only bring text in. Nothing passes an answer from one to another.
public struct ReplySource: Hashable, Sendable {
    public let id: String
    /// The source sends finished answers, never parts, and does not use the end mark.
    public let sendsWholeAnswers: Bool
    /// Shown next to its answers. Nil for the panel, where the author is not known.
    public let name: String?
    public init(id: String, sendsWholeAnswers: Bool = false, name: String? = nil) {
        self.id = id
        self.sendsWholeAnswers = sendsWholeAnswers
        self.name = name
    }

    public static let panel = ReplySource(id: "panel")
    /// Each session is a conversation of its own.
    public static func claudeCode(session: String) -> ReplySource {
        ReplySource(id: "claude-code/" + session, sendsWholeAnswers: true, name: claudeCodeName)
    }
    public var isClaudeCode: Bool { name == Self.claudeCodeName }
    private static let claudeCodeName = "Claude Code"
    /// All conversations share it, because the tool is not told which one it is called from.
    public static let claudeDesktop = ReplySource(id: "claude-desktop", sendsWholeAnswers: true, name: "Claude Desktop")
    /// Answers to questions that the user asked in SenseDive.
    public static let ask = ReplySource(id: "ask", sendsWholeAnswers: true, name: "Claude")
}
