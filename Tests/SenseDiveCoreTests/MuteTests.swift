import Foundation
import Testing
import SenseDiveCore

@Test func muteEndsOnTime() throws {
    let start = Date(timeIntervalSince1970: 1_000_000)
    let mute = Mute(minutes: 30, from: start)
    #expect(mute.isActive(at: start.addingTimeInterval(1799)))
    #expect(!mute.isActive(at: start.addingTimeInterval(1800)))
    // A restart continues it.
    #expect(Mute(until: mute.until, now: start.addingTimeInterval(60)) == mute)
    #expect(Mute(until: mute.until, now: start.addingTimeInterval(1800)) == nil)
    // The clock was set back by a day.
    #expect(Mute(until: mute.until, now: start.addingTimeInterval(-86_400)) == nil)
}
@Test func trialLooksLikeAnAnswer() throws {
    let answer = try #require(ClaudeCodeAnswer(hookInput: ClaudeCodeAnswer.trialInput(session: "deneme")))
    #expect(answer.session == "deneme" && !answer.text.isEmpty)
}
@Test func endMarkIsRecognized() {
    #expect(Reply.hasEndMark("Bitti. [son]\n") && Reply.hasEndMark("Bitti.[SON]"))
    #expect(!Reply.hasEndMark("[son] ile biter."))
}
