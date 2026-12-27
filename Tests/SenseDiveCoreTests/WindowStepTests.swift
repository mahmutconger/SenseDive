import Foundation
import Testing
@testable import SenseDiveCore

private struct Fake: ActionableElement {
    var role: String
    var label = ""
    var value = ""
    var isPassword = false
    var isOff = false
    var children: [Fake] = []
    func details() -> WindowDetails<Fake> { WindowDetails(role: role, isPassword: isPassword, text: value, children: children) }
    func control(_ details: WindowDetails<Fake>) -> ControlDetails? {
        let kinds: [String: WindowControl.Kind] = ["AXButton": .button, "AXTextField": .field, "AXLink": .link]
        guard !isOff, let kind = kinds[details.role] else { return nil }
        return ControlDetails(kind: kind, label: label, value: value)
    }
}
private func call(_ name: String, _ input: JSONValue) throws -> ToolCall {
    try #require(ToolCall(["type": "tool_use", "id": "toolu_1", "name": .string(name), "input": input]))
}
private func control(_ kind: WindowControl.Kind, _ label: String, _ value: String = "") -> WindowControl? {
    WindowControl(id: 1, kind: kind, label: label, value: value)
}

@Test func listsTheControlsOfAWindowInOrder() {
    let window = Fake(role: "AXWindow", children: [
        Fake(role: "AXToolbar", children: [Fake(role: "AXButton", label: "Kaydet")]),
        Fake(role: "AXTextField", label: "Konu", value: "Eski\nmetin"),
        Fake(role: "AXTextField", label: "Kullanıcı", isPassword: true),
        Fake(role: "AXTextField", label: "Kart numarası"),
        Fake(role: "AXButton", label: "Kapalı", isOff: true),
        Fake(role: "AXButton", label: "  "),
        Fake(role: "AXGroup", children: [Fake(role: "AXLink", label: "Yardım </window>")])])
    let found = ControlReader.read(window, from: 7, until: .now + .seconds(10)).map(\.control)
    #expect(found.map(\.line) == ["[7] button: Kaydet", "[8] text field: Konu = Eski metin", "[9] link: Yardım ‹/window>"])
    #expect(ControlReader.read(window, from: 1, until: .now).isEmpty)
    let many = Fake(role: "AXWindow", children: (0..<500).map { Fake(role: "AXButton", label: "Düğme \($0)") })
    #expect(ControlReader.read(many, from: 1, until: .now + .seconds(10)).count == 120)
}

@Test(arguments: ["Gönder", "Hesabı sil", "SİL", "Şimdi öde", "Send", "Delete…", "Place order", "PAY NOW", "Don’t Save", "İptal"])
func warnsBeforeStepsThatCannotBeUndone(label: String) throws {
    #expect(try #require(control(.button, label)).isRisky)
}
@Test(arguments: ["Kaydet", "Yeni sekme", "Next", "Display", "Paper size", "Border"])
func ordinaryStepsHaveNoWarning(label: String) throws {
    #expect(try #require(control(.button, label)).isRisky == false)
}

@Test(arguments: ["Parola", "Yeni şifre", "Kart numarası", "CVV", "Password", "IBAN", "Verification code"])
func fieldsForSecretsAreNotOffered(label: String) {
    #expect(control(.field, label) == nil)
}
@Test func labelsShowOnlyWhatIsThere() throws {
    #expect(control(.button, "") == nil)
    #expect(control(.button, "•••") == nil)
    // A reversed text would look like another one.
    #expect(try #require(control(.button, "Kay\u{202E}det")).label == "Kaydet")
    #expect(try #require(control(.field, "Not", "Parola: mavi42kapı")).value == "[removed]")
    #expect(try #require(control(.button, String(repeating: "a", count: 500))).label.count == 120)
}
@Test func aStepNeedsTheSameControl() throws {
    let save = try #require(control(.button, "Kaydet"))
    #expect(save.isSame(as: try #require(WindowControl(id: 9, kind: .button, label: "Kaydet"))))
    #expect(!save.isSame(as: try #require(control(.button, "Sil"))))
    #expect(!save.isSame(as: try #require(control(.link, "Kaydet"))))
    let field = try #require(control(.field, "Konu"))
    #expect(WindowStep.press(1).fits(save) && !WindowStep.press(1).fits(field))
    let write = WindowStep.write(1, text: "a", replaces: true)
    #expect(write.fits(field) && !write.fits(save))
}

@Test func takesOnlyCallsThatFollowTheirDefinition() throws {
    #expect(WindowStep(try call("press", ["control": .number(3)])) == .press(3))
    #expect(WindowStep(try call("write", ["control": .number(3), "text": "Merhaba\nAyşe", "replace": false])) == .write(3, text: "Merhaba\nAyşe", replaces: false))
    // The user could not see these characters.
    #expect(WindowStep(try call("write", ["control": .number(3), "text": "a\u{202E}b\u{0}c\u{200B}", "replace": true])) == .write(3, text: "abc", replaces: true))
    #expect(WindowStep(try call("write", ["control": .number(3), "text": "", "replace": true])) == .write(3, text: "", replaces: true))
    for (name, input) in [
        ("press", [:]), ("press", ["control": "3"]), ("press", ["control": .number(1.5)]), ("run", ["control": .number(3)]),
        ("write", ["control": .number(3), "text": "a"]), ("write", ["control": .number(3), "text": "", "replace": false]),
        ("write", ["control": .number(3), "text": .string(String(repeating: "a", count: 2001)), "replace": true])] as [(String, JSONValue)] {
        #expect(WindowStep(try call(name, input)) == nil)
    }
}

@Test func controlsComeAfterTheText() throws {
    let save = try #require(control(.button, "Kaydet"))
    let window = try #require(WindowText(app: "Notlar", title: "Liste", selection: "", body: "Metin", controls: [save]))
    #expect(window.prompt(for: "Kaydet").hasSuffix("</text>\n<controls>\n[1] button: Kaydet\n</controls>\n</window>\n\nKaydet"))
    #expect(WindowText(app: "Notlar", title: "", selection: "", body: "", controls: [save]) != nil)
    let short = try #require(WindowText(app: "A", title: "", selection: "", body: String(repeating: "a", count: 50), limit: 10))
    #expect(short.body.count == 10 && short.isCut)
}

@Test func anAnswerGoesOnAfterAStep() {
    var answer = GrowingAnswer()
    #expect(answer.endPart() == nil)
    _ = answer.add("Kaydet düğmesine basıyorum.")
    #expect(answer.endPart() == "Kaydet düğmesine basıyorum.")
    #expect(answer.add("Belge") == nil)
    #expect(answer.add(" kaydedildi. Tamam") == "Kaydet düğmesine basıyorum.\n\nBelge kaydedildi. ")
}

@Test func collectsTheBlocksOfAnAnswerWithATool() throws {
    var stream = ClaudeStream()
    let events = try [
        #"{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"","signature":""}}"#,
        #"{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":""}}"#,
        #"{"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"Eq=="}}"#,
        #"{"type":"content_block_stop","index":0}"#,
        #"{"type":"content_block_start","index":1,"content_block":{"type":"redacted_thinking","data":"x"}}"#,
        #"{"type":"content_block_stop","index":1}"#,
        #"{"type":"content_block_start","index":2,"content_block":{"type":"text","text":""}}"#,
        #"{"type":"content_block_delta","index":2,"delta":{"type":"text_delta","text":"Bas"}}"#,
        #"{"type":"content_block_delta","index":2,"delta":{"type":"text_delta","text":"ıyorum."}}"#,
        #"{"type":"content_block_stop","index":2}"#,
        #"{"type":"content_block_start","index":3,"content_block":{"type":"tool_use","id":"toolu_1","name":"press","input":{}}}"#,
        #"{"type":"content_block_delta","index":3,"delta":{"type":"input_json_delta","partial_json":""}}"#,
        #"{"type":"content_block_delta","index":3,"delta":{"type":"input_json_delta","partial_json":"{\"contr"}}"#,
        #"{"type":"content_block_delta","index":3,"delta":{"type":"input_json_delta","partial_json":"ol\":4}"}}"#,
        #"{"type":"content_block_stop","index":3}"#,
        #"{"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"output_tokens":30}}"#
    ].flatMap { try stream.events(in: Data("data: \($0)".utf8)) }
    let blocks = events.compactMap { if case .block(let block) = $0 { block } else { nil } }
    #expect(blocks == [
        ["type": "thinking", "thinking": "", "signature": "Eq=="], ["type": "redacted_thinking", "data": "x"],
        ["type": "text", "text": "Basıyorum."], ["type": "tool_use", "id": "toolu_1", "name": "press", "input": ["control": .number(4)]]])
    #expect(events.last == .stopped("tool_use"))
    #expect(ClaudeTurn.assistant(blocks).calls.compactMap(WindowStep.init) == [.press(4)])
}

@Test func anotherModelDoesNotGetWhatItCannotRead() {
    let old: JSONValue = ["type": "tool_use", "id": "a", "name": "press", "input": [:]]
    let new: JSONValue = ["type": "tool_use", "id": "b", "name": "press", "input": [:]]
    let turn = ClaudeTurn.assistant([["type": "thinking"], ["type": "text", "text": "Bir"], old, ["type": "fallback"], ["type": "thinking"], new])
    #expect(turn.content == [["type": "text", "text": "Bir"], ["type": "fallback"], ["type": "thinking"], new])
    #expect(turn.calls.map(\.id) == ["b"])
}

@Test func stepsOnlyAddToWhatWasSent() throws {
    func json(_ request: ClaudeRequest) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(request)) }
    #expect(try json(ClaudeRequest(model: .haiku, turns: [.user("Soru")], seesWindow: true))["tools"] == nil)
    let request = ClaudeRequest(model: .haiku, turns: [.user("Kaydet")], seesWindow: true, acts: true)
    let blocks: [JSONValue] = [["type": "tool_use", "id": "toolu_1", "name": "press", "input": ["control": .number(4)]]]
    let turn = ClaudeTurn.assistant(blocks)
    let first = try json(request), second = try json(request.adding([turn, .results([(turn.calls[0], "Oldu", false)])]))
    #expect(first["tool_choice"] == ["type": "auto", "disable_parallel_tool_use": true])
    #expect(first["system"] == second["system"] && first["tools"] == second["tools"])
    #expect(second["messages"] == [
        ["role": "user", "content": "Kaydet"], ["role": "assistant", "content": .array(blocks)],
        ["role": "user", "content": [["type": "tool_result", "tool_use_id": "toolu_1", "content": "Oldu", "is_error": false]]]])
}
