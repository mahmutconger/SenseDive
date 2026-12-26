import Testing
import SenseDiveCore

@Test func onlyTheNewestAnswersAreKept() throws {
    var session = Session(mode: .both)
    for number in 1...12 { _ = try session.submit("Yanıt \(number).") }
    #expect(session.answers.count == Session.answerLimit)
    #expect(session.answers.first?.reply.original == "Yanıt 3.")
    #expect(session.last?.original == "Yanıt 12.")
    #expect(session.count == 12)
    #expect(Set(session.answers.map(\.id)).count == Session.answerLimit)
}
@Test func anOlderAnswerCanBeShownAgain() throws {
    var session = Session(mode: .audio)
    _ = try session.submit("Birinci.")
    _ = try session.submit("İkinci.")
    session.toggleBody()
    session.recall(try #require(session.answers.first?.id))
    #expect(session.showsOlder)
    #expect(session.last?.original == "Birinci.")
    // Choosing an answer must not reveal it in voice-only mode.
    #expect(session.visibleText == nil)
    _ = try session.submit("Üçüncü.")
    #expect(!session.showsOlder)
    #expect(session.last?.original == "Üçüncü.")
}
@Test func aNewPartNeverJoinsAnOlderAnswer() throws {
    var session = Session(mode: .both)
    _ = try session.submit("Birinci.")
    _ = try session.submit("İkinci.")
    session.recall(try #require(session.answers.first?.id))
    _ = try session.append("Devamı.")
    #expect(session.answers.map(\.reply.original) == ["Birinci.", "İkinci.", "Devamı."])
}
@Test func refusedTextIsNotKeptAndClearingRemovesAll() throws {
    var session = Session(mode: .both)
    _ = try session.submit("Birinci.")
    #expect(throws: ReplyIssue.sensitive) { try session.submit("Şifre: mavi42kapı") }
    #expect(session.answers.count == 1)
    session.recall(99)
    #expect(session.last?.original == "Birinci.")
    session.clear()
    #expect(session.answers.isEmpty)
    #expect(session.last == nil)
    #expect(!session.showsOlder)
}
