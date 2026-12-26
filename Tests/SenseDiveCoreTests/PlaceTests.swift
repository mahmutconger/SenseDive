import Foundation
import Testing
import SenseDiveCore

private func shown(_ reply: Reply, _ piece: String, in part: String, at offset: Int) -> String? {
    let range = (part as NSString).range(of: piece)
    return reply.place(of: range.location..<range.upperBound, in: part, at: offset)
        .map { (reply.original as NSString).substring(with: NSRange($0)) }
}

@Test func placesSkipWhatIsNotRead() throws {
    let reply = try Reply("**Merhaba.** Bak: https://ornek.com/a\n\n```\nkod\n```\n- [Belge](https://ornek.com) hazır. Son. [son]")
    let text = reply.narration
    #expect(text == "Merhaba. Bak:\nBelge hazır. Son.")
    #expect(shown(reply, "Merhaba.", in: text, at: 0) == "Merhaba.")
    #expect(shown(reply, "Son.", in: text, at: 0) == "Son.")
    #expect(shown(reply, "Belge hazır.", in: text, at: 0) == "[Belge](https://ornek.com) hazır.")
}
@Test func laterPartsAreFoundInTheWholeAnswer() throws {
    var session = Session(mode: .both)
    _ = try session.submit("Tamam. Bir.")
    let added = try #require(try session.append("Tamam. İki."))
    let reply = try #require(session.last)
    let offset = try #require(reply.offset(ofEnding: added))
    let place = try #require(reply.place(of: 0..<6, in: added, at: offset))
    // The second "Tamam.", not the first.
    #expect(place.lowerBound == ("Tamam. Bir.\n\n" as NSString).length)
}
@Test func aChangedAnswerShowsNoPlace() throws {
    let reply = try Reply("Yeni yanıt.")
    #expect(reply.place(of: 0..<4, in: "Eski yanıt.", at: 0) == nil)
    #expect(reply.place(of: 0..<4, in: "Yeni yanıt.", at: 5) == nil)
    #expect(reply.offset(ofEnding: "başka") == nil)
}
