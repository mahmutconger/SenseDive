import Foundation
import Testing
@testable import SenseDiveCore

/// A folder that is removed after the test.
private func withFolder(_ body: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "SenseDive \(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(folder)
}
private func run(_ script: URL, _ arguments: String...) throws -> (output: String, status: Int32) {
    let process = Process(), output = Pipe()
    process.executableURL = URL(filePath: "/bin/sh")
    process.arguments = [script.path(percentEncoded: false)] + arguments
    process.standardOutput = output
    try process.run()
    let text = try output.fileHandleForReading.readToEnd() ?? Data()
    process.waitUntilExit()
    return (String(decoding: text, as: UTF8.self), process.terminationStatus)
}

@Test func launcherStartsTheAppAtUnusualPaths() throws {
    try withFolder { folder in
        let app = folder.appending(path: "Ali'nin $HOME \"Diski\"/SenseDive")
        try FileManager.default.createDirectory(at: app.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\necho \"$@\"\n".write(to: app, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: app.path(percentEncoded: false))
        try Connector.install(executable: app.path(percentEncoded: false), version: "1.2.3", in: folder)
        let script = folder.appending(path: "connect.sh")
        #expect(try run(script, "--mcp") == ("--mcp\n", 0))
        // A moved app is found again after it was opened once.
        let moved = folder.appending(path: "SenseDive")
        try FileManager.default.moveItem(at: app, to: moved)
        // Until then nothing happens. An error could keep a turn of Claude Code going.
        #expect(try run(script, "--mcp") == ("", 0))
        try Connector.install(executable: moved.path(percentEncoded: false), version: "1.2.3", in: folder)
        #expect(try run(script, "--mcp") == ("--mcp\n", 0))
    }
}
@Test func pluginFilesFitTogether() throws {
    try withFolder { folder in
        try Connector.install(executable: "/x", version: "1.2.3", in: folder)
        func json(_ path: String) throws -> [String: Any] {
            try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: path))) as? [String: Any])
        }
        let market = try json("claude-code/.claude-plugin/marketplace.json")
        let entry = try #require((market["plugins"] as? [[String: Any]])?.first)
        #expect(entry["source"] as? String == "./plugin")
        let plugin = try json("claude-code/plugin/.claude-plugin/plugin.json")
        #expect(plugin["name"] as? String == entry["name"] as? String && plugin["version"] as? String == "1.2.3")
        let hooks = try json("claude-code/plugin/hooks/hooks.json")["hooks"] as? [String: [[String: [[String: Any]]]]]
        #expect(hooks?["Stop"]?.first?["hooks"]?.first?["command"] as? String == Connector.hookCommand)
    }
}
