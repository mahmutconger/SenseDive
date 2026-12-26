import Foundation
import Testing
import SenseDiveCore

private func hook(_ changes: [String: Any] = [:]) throws -> ClaudeCodeAnswer? {
    var input: [String: Any] = [
        "session_id": "abc123", "transcript_path": "/tmp/x.jsonl", "cwd": "/tmp", "permission_mode": "default",
        "hook_event_name": "Stop", "stop_hook_active": false, "last_assistant_message": "Testler geçti.",
        "background_tasks": [["id": "1", "type": "shell"]], "session_crons": [String]()]
    for (key, value) in changes { input[key] = value }
    return ClaudeCodeAnswer(hookInput: try JSONSerialization.data(withJSONObject: input))
}
@Test func finalAnswersOfTheMainAgent() throws {
    let answer = try #require(try hook())
    #expect(answer.session == "abc123" && answer.text == "Testler geçti.")
    #expect(try JSONDecoder().decode(ClaudeCodeAnswer.self, from: JSONEncoder().encode(answer)) == answer)
}
@Test func everythingElseIsIgnored() throws {
    #expect(try hook(["hook_event_name": "SubagentStop"]) == nil)
    #expect(try hook(["hook_event_name": "StopFailure"]) == nil)
    #expect(try hook(["agent_id": "a1"]) == nil)
    #expect(try hook(["stop_hook_active": true]) == nil)
    #expect(try hook(["last_assistant_message": " \n"]) == nil)
    #expect(try hook(["last_assistant_message": NSNull()]) == nil)
    #expect(ClaudeCodeAnswer(hookInput: Data("bozuk".utf8)) == nil)
}
@Test func settingsKeepUnusualPaths() throws {
    let text = ClaudeCodeAnswer.settings(executable: "/Volumes/Ali'nin Diski/SenseDive")
    let root = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: [String: [[String: [[String: Any]]]]]])
    let entry = try #require(root["hooks"]?["Stop"]?.first?["hooks"]?.first)
    #expect(entry["type"] as? String == "command")
    #expect(entry["command"] as? String == #"'/Volumes/Ali'\''nin Diski/SenseDive' --claude-code-hook"#)
}

private let first = ReplySource.claudeCode(session: "1"), second = ReplySource.claudeCode(session: "2")

@Test func wholeAnswersAreNeverJoinedOrCut() throws {
    var flow = AnswerFlow()
    let start = ContinuousClock.now
    flow.submitted(at: start, from: first)
    let continues = flow.follows(startedAt: start, from: first)
    #expect(!continues)
    var s = Session(mode: .both)
    _ = try s.submit("Skydive yanıtı. [son]")
    _ = try s.submit("Bitti.", from: first)
    #expect(!s.mayBeCut && s.current?.source == first)
    // A mark that only Skydive uses stays part of the text.
    _ = try s.submit("Sona ekle: [son]", from: first)
    #expect(s.last?.original == "Sona ekle: [son]")
}
@Test func aWholeAnswerKeepsARefusalButEndsAnAnswer() {
    let start = ContinuousClock.now
    var refused = AnswerFlow()
    refused.submitted(refused: true, at: start)
    refused.submitted(at: start, from: first)
    #expect(refused.refused && refused.follows(startedAt: start))
    var open = AnswerFlow()
    open.submitted(at: start)
    open.submitted(refused: true, from: first)
    #expect(open.follows(startedAt: start))
    open.submitted(from: first)
    #expect(!open.follows(startedAt: start))
}
@Test func waitingAnswers() throws {
    var s = Session(mode: .both)
    _ = try s.submit("Birinci.")
    try s.hold("İkinci.", from: first)
    try s.hold("Üçüncü.", from: second)
    #expect(s.last?.original == "Birinci." && !s.showsOlder && s.count == 3)
    // The answer on screen can still grow.
    let more = try s.append("Devamı.")
    #expect(more == "Devamı.")
    let shown = s.showWaiting()
    #expect(shown && s.last?.original == "İkinci." && s.waiting.count == 1 && !s.showsOlder)
    s.recall(try #require(s.waiting.first?.id))
    let none = s.showWaiting()
    #expect(!none && s.last?.original == "Üçüncü." && s.answers.count == 3)
    #expect(throws: ReplyIssue.sensitive) { try s.hold("Parola: deneme", from: first) }
    #expect(Set(s.answers.map(\.id)).count == 3)
}
@Test func aClosedSourceIsForgotten() throws {
    var s = Session(mode: .both)
    _ = try s.submit("Skydive.")
    _ = try s.submit("Kod.", from: first)
    s.forget(.panel)
    #expect(s.answers.count == 1 && s.last?.original == "Kod.")
    s.forget(first)
    #expect(s.last == nil && s.count == 0)
}
@Test func heldAnswersAreCounted() {
    var log = DeliveryLog()
    log.open()
    log.hold()
    #expect(log.isOpen && log.received == 2)
}
@Test func listsAndHeadingsAreReadLineByLine() throws {
    let text = "## Sonuç\nTestler geçti.\n\n- **Elma**\n- Armut\n\nSırada\n\n1. Derle\n2. Dene"
    #expect(try Reply(text).narration == "Sonuç\nTestler geçti.\nElma\nArmut\nSırada\n1. Derle\n2. Dene")
    #expect(try Reply("Bir.\n\nİki\nsatır.").narration == "Bir. İki satır.")
}

@Test(.timeLimit(.minutes(1))) func messagesArriveWhole() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sd-\(UUID().uuidString.prefix(8))")
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appending(path: "a.sock").path(percentEncoded: false)
    #expect(!LocalInbox.send(Data("erken".utf8), to: path))
    let (messages, sender) = AsyncStream.makeStream(of: Data.self)
    let inbox = try #require(LocalInbox(path: path) { sender.yield($0) })
    let large = Data(String(repeating: "ş", count: 100_000).utf8)
    #expect(LocalInbox.send(large, to: path))
    var arrived = messages.makeAsyncIterator()
    #expect(await arrived.next() == large)
    // Only one copy of the app may listen.
    #expect(LocalInbox(path: path) { _ in } == nil)
    let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
    inbox.close()
    #expect(!LocalInbox.send(large, to: path) && !FileManager.default.fileExists(atPath: path))
}
@Test func otherFilesAreNotReplaced() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "sd-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "a.sock")
    try Data("önemli".utf8).write(to: file)
    #expect(LocalInbox(path: file.path(percentEncoded: false)) { _ in } == nil)
    #expect(try Data(contentsOf: file) == Data("önemli".utf8))
}
