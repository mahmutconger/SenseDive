import Foundation

/// The files through which Claude Code and Claude Desktop find the app. They are SenseDive's own.
/// The settings of the other apps are changed only by those apps, when the user adds the connection there.
public enum Connector {
    public static var folder: URL { URL.applicationSupportDirectory.appending(path: "SenseDive") }
    /// The same for every user, so it can also be written in a manual.
    private static let shellFolder = "$HOME/Library/Application Support/SenseDive"
    /// Adds the plugin to Claude Code. The user runs it in Terminal.
    public static let claudeCodeCommand = #"claude plugin install sensedive --marketplace "\#(shellFolder)/claude-code""#
    /// What the plugin runs for each finished turn. Without SenseDive it does nothing.
    public static let hookCommand =
        #"[ ! -f "\#(shellFolder)/connect.sh" ] || /bin/sh "\#(shellFolder)/connect.sh" \#(ClaudeCodeAnswer.argument)"#

    /// Starts the app where it was last opened. The connections stay valid when the app is moved.
    static func launcher(executable: String) -> String {
        """
        #!/bin/sh
        # SenseDive writes this file when it opens, so that its connections find it.
        app='\(executable.replacingOccurrences(of: "'", with: #"'\''"#))'
        [ -x "$app" ] || exit 0
        exec "$app" "$@"

        """
    }
    static func files(executable: String, version: String) throws -> [String: Data] {
        func json(_ object: [String: Any]) throws -> Data {
            try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        }
        let about = "Reads the final answer of each finished turn aloud with SenseDive."
        return [
            "connect.sh": Data(launcher(executable: executable).utf8),
            "claude-code/.claude-plugin/marketplace.json": try json([
                "name": "sensedive", "owner": ["name": "SenseDive"], "description": "The connection to SenseDive on this Mac.",
                "plugins": [["name": "sensedive", "source": "./plugin", "description": about]]]),
            "claude-code/plugin/.claude-plugin/plugin.json": try json([
                "name": "sensedive", "version": version, "description": about, "author": ["name": "SenseDive"]]),
            "claude-code/plugin/hooks/hooks.json": try json([
                "hooks": ["Stop": [["hooks": [["type": "command", "command": hookCommand, "timeout": 5] as [String: Any]]]]]])
        ]
    }
    /// Writes only what is missing or different.
    public static func install(executable: String, version: String, in folder: URL = folder) throws {
        for (path, content) in try files(executable: executable, version: version) {
            let file = folder.appending(path: path)
            if (try? Data(contentsOf: file)) == content { continue }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: file, options: .atomic)
        }
    }
}
