import Foundation

/// One text that a chat app wants to have read. Sent from the tool to the app.
public struct SpeechRequest: Codable, Equatable, Sendable {
    public let text: String
    public init(text: String) { self.text = text }
}

/// A local MCP server with a single tool that reads a text aloud. It opens no files, links or network connections.
/// Newer clients describe themselves in every request, older ones begin with `initialize`. Both work.
/// See https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning
public struct SpeechTool {
    /// The argument that makes the app work as the server and nothing else.
    public static let argument = "--mcp"
    public static let name = "speak_response"
    /// Calls that reach the app. A model that calls the tool again and again must not talk without end.
    public static let callsPerMinute = 5

    private static let current = "2026-07-28"
    private static let older = ["2025-11-25", "2025-06-18", "2024-11-05"]
    private static let supported = [current] + older
    private static let meta = "io.modelcontextprotocol/"

    private let info: [String: String]
    private let deliver: (Data) -> Bool
    private var began = false
    private var calls: [ContinuousClock.Instant] = []

    /// `deliver` returns false if the app does not listen.
    public init(version: String, deliver: @escaping (Data) -> Bool) {
        info = ["name": "SenseDive", "version": version]
        self.deliver = deliver
    }
    public static var inboxPath: String {
        URL.applicationSupportDirectory.appending(path: "SenseDive/claude-desktop.sock").path(percentEncoded: false)
    }
    /// The settings that a user adds to Claude Desktop. The app never edits them itself.
    public static func settings(executable: String) -> String {
        let settings = ["mcpServers": ["sensedive": ["command": executable, "args": [argument]] as [String: Any]]]
        let data = try? JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private struct Failure: Error {
        let code: Int
        let message: String
        /// The protocol version that is not supported.
        var version: String?
    }

    /// The answer to one line, without a line break. Nil if none is expected.
    public mutating func answer(to line: String, at time: ContinuousClock.Instant = .now) -> Data? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8), options: .fragmentsAllowed) else {
            return Self.encode(["id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }
        guard let message = json as? [String: Any], let method = message["method"] as? String else {
            // The server never asks anything, so an answer to it means nothing.
            if let message = json as? [String: Any], message["result"] != nil || message["error"] != nil { return nil }
            return Self.encode(["id": NSNull(), "error": ["code": -32600, "message": "Invalid request"]])
        }
        // A message without an id is a notification.
        guard let id = message["id"] else { return nil }
        guard id is String || id is NSNumber else {
            return Self.encode(["id": NSNull(), "error": ["code": -32600, "message": "Invalid request id"]])
        }
        do {
            return Self.encode(["id": id, "result": try result(method, message["params"] as? [String: Any] ?? [:], time)])
        } catch {
            let failure = error as? Failure ?? Failure(code: -32603, message: "Internal error")
            var body: [String: Any] = ["code": failure.code, "message": failure.message]
            if let version = failure.version { body["data"] = ["supported": Self.supported, "requested": version] }
            return Self.encode(["id": id, "error": body])
        }
    }
    private static func encode(_ body: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: body.merging(["jsonrpc": "2.0"]) { $1 }, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    private mutating func result(_ method: String, _ params: [String: Any], _ time: ContinuousClock.Instant) throws -> [String: Any] {
        let details = params["_meta"] as? [String: Any]
        guard let version = details?[Self.meta + "protocolVersion"] as? String else {
            return try olderResult(method, params, time)
        }
        guard version == Self.current else {
            throw Failure(code: -32022, message: "Unsupported protocol version", version: version)
        }
        guard details?[Self.meta + "clientCapabilities"] is [String: Any] else {
            throw Failure(code: -32602, message: "Missing client capabilities")
        }
        var result: [String: Any]
        switch method {
        case "server/discover":
            result = ["supportedVersions": Self.supported, "capabilities": ["tools": [String: Any]()]]
        case "tools/list": result = ["tools": [Self.tool]]
        case "tools/call": result = try call(params, time)
        default: throw Failure(code: -32601, message: "Method not found")
        }
        if method != "tools/call" {
            result["ttlMs"] = 3_600_000
            result["cacheScope"] = "public"
        }
        result["resultType"] = "complete"
        result["_meta"] = [Self.meta + "serverInfo": info]
        return result
    }
    private mutating func olderResult(_ method: String, _ params: [String: Any], _ time: ContinuousClock.Instant) throws -> [String: Any] {
        if method == "initialize" {
            began = true
            let asked = params["protocolVersion"] as? String
            return ["protocolVersion": asked.flatMap { Self.older.contains($0) ? $0 : nil } ?? Self.older[0],
                    "capabilities": ["tools": [String: Any]()], "serverInfo": info]
        }
        if method == "ping" { return [:] }
        guard began else { throw Failure(code: -32602, message: "Missing protocol version") }
        switch method {
        case "tools/list": return ["tools": [Self.tool]]
        case "tools/call": return try call(params, time)
        default: throw Failure(code: -32601, message: "Method not found")
        }
    }

    private static var tool: [String: Any] {
        ["name": name, "title": "Read aloud with SenseDive",
         "description": """
            Reads a text aloud on the user's Mac. Use it only when the user asks to hear an answer. \
            Call it once for each answer, with the same words as the written answer. \
            Never send passwords, codes, keys or other private data.
            """,
         "inputSchema": [
            "type": "object", "additionalProperties": false, "required": ["text"],
            "properties": ["text": ["type": "string", "minLength": 1, "maxLength": Reply.autoReadLimit,
                                    "description": "The answer to read. Markdown is allowed."] as [String: Any]]
         ] as [String: Any]]
    }
    private mutating func call(_ params: [String: Any], _ time: ContinuousClock.Instant) throws -> [String: Any] {
        guard let name = params["name"] as? String, name == Self.name else {
            throw Failure(code: -32602, message: "Unknown tool")
        }
        func say(_ text: String, isError: Bool = true) -> [String: Any] {
            ["content": [["type": "text", "text": text]], "isError": isError]
        }
        guard let input = params["arguments"] as? [String: Any], input.count == 1, let text = input["text"] as? String else {
            return say("Send only \"text\", as a string.")
        }
        guard text.count <= Reply.autoReadLimit else { return say("The text is longer than \(Reply.autoReadLimit) characters. Nothing was read.") }
        // The app checks again. Here the same check only tells the model what happened.
        do { _ = try Reply(text, isWhole: true) } catch ReplyIssue.sensitive {
            return say("Refused: the text may contain a password, code or key. Do not send it again.")
        } catch { return say("The text has nothing to read.") }
        calls.removeAll { $0.duration(to: time) >= .seconds(60) }
        guard calls.count < Self.callsPerMinute else { return say("Too many calls. Wait a minute.") }
        guard let request = try? JSONEncoder().encode(SpeechRequest(text: text)), deliver(request) else {
            return say("SenseDive is not ready. The user can open it and switch on Claude Desktop in its settings.")
        }
        calls.append(time)
        // It may be muted or busy, so this does not claim that anything was heard.
        return say("SenseDive received the text.", isError: false)
    }
}
