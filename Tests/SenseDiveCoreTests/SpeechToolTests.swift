import Foundation
import Testing
import SenseDiveCore

/// Keeps what the tool delivers.
private final class Box { var texts: [String] = []; var isOpen = true }

private func tool(_ box: Box = Box()) -> SpeechTool {
    SpeechTool(version: "1.0") { data in
        guard box.isOpen, let request = try? JSONDecoder().decode(SpeechRequest.self, from: data) else { return false }
        box.texts.append(request.text)
        return true
    }
}
private var newer: [String: Any] {
    ["io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": [String: Any]()]
}

private func ask(_ tool: inout SpeechTool, _ method: String, _ params: [String: Any] = [:], meta: [String: Any]? = newer,
                 at time: ContinuousClock.Instant = .now) throws -> [String: Any] {
    var params = params
    params["_meta"] = meta
    let line = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 7, "method": method, "params": params])
    let answer = tool.answer(to: String(decoding: line, as: UTF8.self), at: time)
    let data = try #require(answer)
    #expect(!data.contains(10))
    let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(body["jsonrpc"] as? String == "2.0" && body["id"] as? Int == 7)
    return body
}
private func result(_ body: [String: Any]) throws -> [String: Any] { try #require(body["result"] as? [String: Any]) }
private func code(_ body: [String: Any]) -> Int? { (body["error"] as? [String: Any])?["code"] as? Int }
private func call(_ text: Any) -> [String: Any] { ["name": SpeechTool.name, "arguments": ["text": text]] }

@Test func newerClientsNeedNoHandshake() throws {
    var server = tool()
    let found = try result(ask(&server, "server/discover"))
    #expect((found["supportedVersions"] as? [String])?.first == "2026-07-28")
    #expect(found["resultType"] as? String == "complete" && found["ttlMs"] is Int && found["cacheScope"] as? String == "public")
    let list = try result(ask(&server, "tools/list"))
    let tools = try #require(list["tools"] as? [[String: Any]])
    #expect(tools.map { $0["name"] as? String } == [SpeechTool.name])
    #expect((tools[0]["inputSchema"] as? [String: Any])?["additionalProperties"] as? Bool == false)
}
@Test func olderClientsBeginWithAHandshake() throws {
    let box = Box()
    var server = tool(box)
    #expect(code(try ask(&server, "tools/list", meta: nil)) == -32602)
    let hello = try result(ask(&server, "initialize", ["protocolVersion": "2025-06-18"], meta: nil))
    #expect(hello["protocolVersion"] as? String == "2025-06-18")
    let silent = server.answer(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
    #expect(silent == nil)
    #expect(try result(ask(&server, "ping", meta: nil)).isEmpty)
    let list = try result(ask(&server, "tools/list", meta: nil))
    #expect(list["tools"] != nil && list["resultType"] == nil)
    let said = try result(ask(&server, "tools/call", call("Merhaba."), meta: nil))
    #expect(said["isError"] as? Bool == false && box.texts == ["Merhaba."])
    let unknown = try result(ask(&server, "initialize", ["protocolVersion": "1999-01-01"], meta: nil))
    #expect(unknown["protocolVersion"] as? String == "2025-11-25")
}
@Test func wrongRequestsGetTheRightError() throws {
    var server = tool()
    var meta = newer
    meta["io.modelcontextprotocol/protocolVersion"] = "1900-01-01"
    #expect(code(try ask(&server, "tools/list", meta: meta)) == -32022)
    #expect(code(try ask(&server, "tools/list", meta: ["io.modelcontextprotocol/protocolVersion": "2026-07-28"])) == -32602)
    #expect(code(try ask(&server, "resources/list")) == -32601)
    #expect(code(try ask(&server, "tools/call", ["name": "rm", "arguments": [String: Any]()])) == -32602)
    let broken = server.answer(to: "{bozuk"), list = server.answer(to: "[]")
    #expect(String(decoding: try #require(broken), as: UTF8.self).contains("-32700"))
    #expect(String(decoding: try #require(list), as: UTF8.self).contains("-32600"))
}
@Test func onlySafeTextIsDelivered() throws {
    let box = Box()
    var server = tool(box)
    for input in [call("Parola: deneme"), call(" "), call(5), call(String(repeating: "a", count: Reply.autoReadLimit + 1)),
                  ["name": SpeechTool.name, "arguments": ["text": "Merhaba.", "path": "/tmp"]], ["name": SpeechTool.name]] {
        #expect(try result(ask(&server, "tools/call", input))["isError"] as? Bool == true)
    }
    #expect(box.texts.isEmpty)
    let text = "İki satır:\n“ş” ve 👍"
    #expect(try result(ask(&server, "tools/call", call(text)))["isError"] as? Bool == false)
    #expect(box.texts == [text])
}
@Test func callsAreLimited() throws {
    let box = Box()
    var server = tool(box)
    let start = ContinuousClock.now
    box.isOpen = false
    // A closed app does not use up the calls.
    #expect(try result(ask(&server, "tools/call", call("Kapalı."), at: start))["isError"] as? Bool == true)
    box.isOpen = true
    for _ in 0..<SpeechTool.callsPerMinute { _ = try ask(&server, "tools/call", call("Merhaba."), at: start) }
    #expect(try result(ask(&server, "tools/call", call("Fazla."), at: start + .seconds(59)))["isError"] as? Bool == true)
    #expect(try result(ask(&server, "tools/call", call("Sonra."), at: start + .seconds(60)))["isError"] as? Bool == false)
    #expect(box.texts.count == SpeechTool.callsPerMinute + 1 && box.texts.last == "Sonra.")
}
@Test func toolSettingsKeepThePath() throws {
    let text = SpeechTool.settings(executable: "/Volumes/Ali'nin Diski/SenseDive")
    let root = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: [String: [String: Any]]])
    let entry = try #require(root["mcpServers"]?["sensedive"])
    #expect(entry["command"] as? String == "/Volumes/Ali'nin Diski/SenseDive" && entry["args"] as? [String] == ["--mcp"])
}
@Test func sourcesHaveNames() {
    #expect(ReplySource.panel.name == nil && ReplySource.claudeCode(session: "1").isClaudeCode)
    #expect(ReplySource.claudeDesktop.name == "Claude Desktop" && !ReplySource.claudeDesktop.isClaudeCode)
}
