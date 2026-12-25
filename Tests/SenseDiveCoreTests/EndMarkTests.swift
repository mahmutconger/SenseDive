import Testing
import SenseDiveCore

@Test(arguments: ["Hazır. [son]", "Hazır.\n[SON]", "Hazır. [Son] \n"])
func endMarkIsRemoved(_ text: String) throws {
    let reply = try Reply(text)
    #expect(reply.original == "Hazır." && reply.narration == "Hazır." && reply.isComplete)
}
@Test func endMarkOnlyCountsAtTheEnd() throws {
    let reply = try Reply("Listedeki [son] öğe silindi.")
    #expect(!reply.isComplete && reply.original == "Listedeki [son] öğe silindi.")
    #expect(throws: ReplyIssue.empty) { try Reply("[son]") }
}
@Test func endMarkDoesNotHideACode() {
    #expect(throws: ReplyIssue.sensitive) { try Reply("123456 [son]") }
}
@Test func cutAnswerNeedsAKnownMark() throws {
    var s = Session(mode: .both)
    _ = try s.submit("İşaretsiz yanıt.")
    #expect(!s.mayBeCut)
    _ = try s.submit("Tam yanıt. [son]")
    #expect(!s.mayBeCut)
    _ = try s.submit("Yarım kalan yan")
    #expect(s.mayBeCut)
    s.clear()
    #expect(!s.mayBeCut)
}
@Test func lateEndMarkCompletesTheAnswer() throws {
    var s = Session(mode: .both)
    _ = try s.submit("Önceki. [son]")
    _ = try s.submit("Birinci paragraf.")
    let rest = try s.append("[son]")
    #expect(rest == nil && !s.mayBeCut && s.last?.original == "Birinci paragraf.")
}
