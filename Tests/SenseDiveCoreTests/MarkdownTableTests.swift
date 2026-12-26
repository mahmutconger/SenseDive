import Foundation
import Testing
import SenseDiveCore
import TurkishSpeechText

@Test(arguments: [
    "| Ad | Yaş |\n|---|:---:|\n| Ali | 5 |\n| Veli | 7 |",
    "Ad | Yaş\n--- | ---\nAli | 5\nVeli | 7",
    "| Ad | Yaş |\n\n|---|---|\n\n| Ali | 5 |\n\n| Veli | 7 |",
    "| Ad | Yaş | |---|---| | Ali | 5 | | Veli | 7 |"
])
func rowsAreReadWithColumnNames(_ table: String) throws {
    #expect(try Reply(table).narration == "Ad: Ali, Yaş: 5\nAd: Veli, Yaş: 7")
    #expect(try Reply("Liste:\n\n" + table + "\n\nBu kadar.").narration == "Liste:\nAd: Ali, Yaş: 5\nAd: Veli, Yaş: 7\nBu kadar.")
}
@Test func rowsAreSeparateSentences() throws {
    let reply = try Reply("| Ad | Yaş |\n|---|---|\n| Ali | 5 |\n| veli | 7 |")
    // "5." would be read as "fifth", so a line break ends the row.
    let rows = SpeechText.spokenSentences(reply.narration)
    #expect(rows.map(\.text) == ["Ad: Ali, Yaş: 5\n", "Ad: veli, Yaş: 7"])
    let place = try #require(rows[1].source.flatMap { reply.place(of: $0, in: reply.narration, at: 0) })
    #expect((reply.original as NSString).substring(with: NSRange(place)) == "| veli | 7 |")
}
@Test func unusualCells() throws {
    // Empty cells are skipped, a value without a column name is still read, and "\|" is not a border.
    #expect(try Reply("| | Fiyat | Not |\n|---|---|---|\n| Elma | - | **iyi** |\n| Armut | 3 TL | a\\|b | ek |").narration
        == "Elma, Not: iyi\nArmut, Fiyat: 3 TL, Not: a|b, ek")
    #expect(try Reply("| Ad | Yaş | |---|---| | Ali | | | Veli | 7 | Son söz.").narration == "Ad: Ali\nAd: Veli, Yaş: 7\nSon söz.")
    #expect(try Reply("| Ad | Yaş |\n|---|---|").narration == "Ad, Yaş")
}
@Test func twoTables() throws {
    let expected = "A: 1, B: 2\nC: 3, D: 4"
    #expect(try Reply("| A | B |\n|---|---|\n| 1 | 2 |\n\n| C | D |\n|---|---|\n| 3 | 4 |").narration == expected)
    #expect(try Reply("| A | B | |---|---| | 1 | 2 | | C | D | |---|---| | 3 | 4 |").narration == expected)
}
@Test(arguments: ["a | b seçeneği", "|x| + |y| toplamı", "ls | grep kod", "Bir\n---\nİki | üç"])
func otherPipesStay(_ text: String) throws {
    #expect(try Reply(text).narration == text.replacingOccurrences(of: "\n", with: " "))
}
@Test func rowsSubmittedOneByOne() throws {
    var s = Session(mode: .both)
    _ = try s.submit("| Ad | Yaş |")
    let separator = try s.append("|---|---|")
    let first = try s.append("| Ali | 5 |")
    let second = try s.append("| Veli | 7 |")
    let end = try s.append("Bu kadar.")
    #expect(separator == nil)
    #expect(first == "Ad: Ali, Yaş: 5")
    #expect(second == "Ad: Veli, Yaş: 7")
    #expect(end == "Bu kadar.")
    #expect(s.last?.narration == "Ad: Ali, Yaş: 5\nAd: Veli, Yaş: 7\nBu kadar.")
}
@Test func aColumnNameCanRevealASecret() {
    #expect(throws: ReplyIssue.sensitive) { try Reply("| Kullanıcı | Parola |\n|---|---|\n| ali | deneme |") }
}
@Test func leftOutPartsAreKnown() throws {
    let both = try Reply("Bak: https://ornek.com\n```\nkod\n```")
    #expect(both.leavesOutCode && both.leavesOutAddress)
    let label = try Reply("[Belge](https://ornek.com) hazır, `x` değişkeni de.")
    #expect(!label.leavesOutCode && !label.leavesOutAddress)
    let table = try Reply("| Ad | Site |\n|---|---|\n| Ali | https://ornek.com|")
    #expect(table.leavesOutAddress && table.narration == "Ad: Ali")
}
