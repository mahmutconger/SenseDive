import Foundation

/// The last answer of a finished Claude Code turn, as its Stop hook reports it.
/// See https://code.claude.com/docs/en/hooks#stop
public struct ClaudeCodeAnswer: Codable, Equatable, Sendable {
    public let session: String
    public let text: String
    /// The argument that makes the app pass on one answer and quit.
    public static let argument = "--claude-code-hook"

    private struct Hook: Decodable {
        let hook_event_name: String
        let session_id: String
        let last_assistant_message: String?
        let stop_hook_active: Bool?
        let agent_id: String?
    }
    /// Nil for anything that is not the final answer of the main agent.
    public init?(hookInput: Data) {
        guard let hook = try? JSONDecoder().decode(Hook.self, from: hookInput),
              hook.hook_event_name == "Stop", hook.agent_id == nil,
              // Another hook keeps the turn going, so this could repeat for a while.
              hook.stop_hook_active != true,
              let text = hook.last_assistant_message,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        session = hook.session_id
        self.text = text
    }
    /// Kept in the user's own Library, so other accounts cannot reach it.
    public static var inboxPath: String {
        URL.applicationSupportDirectory.appending(path: "SenseDive/claude-code.sock").path(percentEncoded: false)
    }
    /// The shell command of the hook.
    public static func command(executable: String) -> String {
        "'" + executable.replacingOccurrences(of: "'", with: #"'\''"#) + "' " + argument
    }
    /// What the hook would get for an answer. Used to try the connection without Claude Code.
    public static func trialInput(session: String) -> Data {
        let input = ["hook_event_name": "Stop", "session_id": session, "last_assistant_message": "SenseDive"]
        return (try? JSONEncoder().encode(input)) ?? Data()
    }
    /// The settings that a user adds to Claude Code. The app never edits them itself.
    public static func settings(executable: String) -> String {
        let hook: [String: Any] = ["type": "command", "command": command(executable: executable), "timeout": 5]
        let settings = ["hooks": ["Stop": [["hooks": [hook]]]]]
        let data = try? JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
