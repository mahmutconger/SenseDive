import Testing
import SenseDiveCore

@Test func partsFollowWithinTheWindow() {
    var flow = AnswerFlow()
    let start = ContinuousClock.now
    #expect(!flow.follows(startedAt: start))
    flow.submitted(at: start)
    #expect(flow.follows(startedAt: start + .seconds(1)))
    #expect(!flow.follows(startedAt: start + AnswerFlow.window))
    flow.submitted(refused: true, at: start)
    #expect(flow.refused)
    flow.reset()
    #expect(!flow.refused && !flow.follows(startedAt: start + .seconds(1)))
}
@Test func sourcesDoNotMix() {
    var flow = AnswerFlow()
    let other = ReplySource(id: "other")
    let start = ContinuousClock.now
    flow.submitted(at: start, from: .panel)
    #expect(flow.follows(startedAt: start + .seconds(1), from: .panel))
    #expect(!flow.follows(startedAt: start + .seconds(1), from: other))
    flow.submitted(at: start, from: other)
    #expect(!flow.follows(startedAt: start + .seconds(1), from: .panel))
}
@Test func threePartsMakeOneAnswer() throws {
    var s = Session(mode: .both)
    let first = try s.submit("Birinci paragraf.")
    let second = try s.append("İkinci paragraf.")
    let third = try s.append("Üçüncü paragraf.")
    #expect(first == "Birinci paragraf.")
    #expect(second == "İkinci paragraf.")
    #expect(third == "Üçüncü paragraf.")
    #expect(s.count == 1)
    #expect(s.last?.narration == "Birinci paragraf. İkinci paragraf. Üçüncü paragraf.")
}
@Test func repeatedPart() throws {
    var s = Session(mode: .both)
    _ = try s.submit("Tamam.")
    #expect(s.isRepeat(" Tamam.\n"))
    #expect(!s.isRepeat("Tamam"))
    let again = try s.submit("Tamam.")
    #expect(again == "Tamam." && s.count == 2)
}
@Test func codeSplitAcrossParts() throws {
    var s = Session(mode: .both)
    _ = try s.submit("Şöyle yaz:\n```\nlet x = 1")
    let rest = try s.append("let y = 2\n```\nBu kadar.")
    #expect(rest == "Bu kadar.")
}
@Test func markedRefusedAnswerHasNoFurtherParts() {
    let start = ContinuousClock.now
    var flow = AnswerFlow()
    flow.submitted(refused: true, at: start)
    flow.submitted(refused: true, ends: true, at: start)
    #expect(!flow.refused && !flow.follows(startedAt: start + .seconds(1)))
}
@Test func refusedPartKeepsTheAnswer() throws {
    var s = Session(mode: .both)
    _ = try s.submit("Giriş bilgileri aşağıda.")
    #expect(throws: ReplyIssue.sensitive) { try s.append("Parola: deneme") }
    #expect(s.last?.original == "Giriş bilgileri aşağıda.")
}
@Test func longTogether() throws {
    var s = Session(mode: .both)
    _ = try s.submit(String(repeating: "i", count: 3000))
    #expect(throws: ReplyIssue.long) { try s.append(String(repeating: "a", count: 1500)) }
    #expect(s.last?.original.count == 4502)
}
@Test func resumedDeliveryCountsOnce() {
    var log = DeliveryLog()
    log.open()
    log.close(.spoken)
    log.resume()
    #expect(log.isOpen && log.received == 1 && log.spoken == 0)
    log.close(.spoken)
    #expect(log.received == 1 && log.spoken == 1)
}
