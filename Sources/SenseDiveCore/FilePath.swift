import TurkishSpeechText

/// Reads only the name of a file: "Sources/App/Model.swift:42" becomes "Model.swift".
/// Folders without a file name and pairs such as "ve/veya" stay as they are.
enum FilePath {
    private static let name = #"[\p{L}\p{N}_@+.-]*\.[a-z][a-z0-9]{0,9}"#
    private static let line = #"(?::\d+(?:[:-]\d+)*)?"#
    /// Without a folder, "name:42" could also be a server and its port.
    private static let known = "swift|py|js|jsx|ts|tsx|json|md|txt|html|css|sh|yml|yaml|toml|xml|plist|strings|c|h|cpp|m|rs|go|java|kt|rb|php|sql|log"

    static func shorten(_ text: inout TrackedText) {
        // Code marks show where a path with spaces ends. "/bin/sh -c x/y.sh" is a command, not a path.
        text.replace(#"`(?:[~/]|\.{1,2}/)(?:[^`|\n ]| (?![-/~.]))*/("# + name + ")" + line + "`") { $0[1] }
        text.replace(#"(?<![\p{L}\p{N}_@+.~:/-])(?:~|\.{1,2})?/?(?:[\p{L}\p{N}_@+.-]+/)+("# + name + ")" + line
            + #"(?![\p{L}\p{N}_/])"#) { $0[1] }
        text.replace(#"(?<![\p{L}\p{N}_@+.~:/-])([\p{L}\p{N}_@+.-]+\.(?:"# + known + #")):\d+(?:[:-]\d+)*(?![\p{L}\p{N}_/])"#) { $0[1] }
    }
}
