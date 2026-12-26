import Testing
import SenseDiveCore

@Test func threeModes() throws {
    for mode in ReplyMode.allCases {
        var s = Session(mode: mode)
        let name = "İzmir, Şişli ve Iğdır."
        let audio = try s.submit("  \(name)\n")
        #expect(audio == (mode == .text ? nil : name))
        #expect(s.visibleText == (mode == .audio ? nil : name))
    }
}
@Test func privateMode() throws {
    var s = Session(mode: .audio)
    _ = try s.submit("Özel")
    s.toggleBody()
    #expect(s.visibleText == "Özel")
    _ = try s.submit("Yeni")
    #expect(s.visibleText == nil)
    s.setMode(.both)
    #expect(s.visibleText == "Yeni")
    s.clear()
    #expect(s.visibleText == nil && s.count == 0)
}
@Test func emptySubmitCannotRepeat() throws {
    var s = Session(mode: .both)
    _ = try s.submit("Tamam.")
    #expect(throws: ReplyIssue.empty) { try s.submit("  \n") }
    #expect(s.count == 1)
    let second = try s.submit("Tamam.")
    #expect(second == "Tamam." && s.count == 2)
}
@Test func criticalTurkish() throws {
    let phrase = "Ödeme yapılmadı. Dr. Işık saat 14.30’da 1.250,50 TL, %12,5 ve v2.1.0 dedi."
    #expect(try Reply(phrase).narration == phrase)
}
@Test func markdown() throws {
    let r = try Reply("**Başlık**\n```swift\nlet x = 12\n```\n[Detay](https://example.org)")
    // The code is left out, and the lines around it stay apart.
    #expect(r.narration == "Başlık\nDetay")
    #expect(r.original.contains("swift"))
}
@Test func noCodeOrURLs() {
    var s = Session(mode: .both)
    #expect(throws: ReplyIssue.noProse) { try s.submit("```print(1)```") }
    #expect(throws: ReplyIssue.noProse) { try s.submit("https://example.org") }
}
@Test(arguments: ["Parola: deneme", "Doğrulama kodu 234199", "123456", "sk-proj-thisisnotarealkey", "1111 2222 3333 4444"])
func secrets(_ text: String) {
    var s = Session(mode: .both)
    #expect(throws: ReplyIssue.sensitive) { try s.submit(text) }
    #expect(s.last == nil)
}
@Test(arguments: ["Şifreleme, veriyi okunamaz hale getirir.", "Parolanı düzenli aralıklarla değiştir.", "1923",
                  "Doğrulama kodu telefonuna gönderildi.", "2020-2021-2022-2023", "A risk-adjusted-return ratio."])
func harmless(_ text: String) throws {
    #expect(try Reply(text).original == text)
}
@Test(arguments: ["ŞİFRE: deneme", "GİZLİ ANAHTAR = deneme", "TEK KULLANIMLIK KOD 482913", "Şifreniz mavi42kapı",
                  "482913 doğrulama kodunuz.", "TR00 0000 0000 0000 0000 0000 00"])
func hiddenSecrets(_ text: String) {
    #expect(throws: ReplyIssue.sensitive) { try Reply(text) }
}
@Test func bounds() throws {
    let long = String(repeating: "i", count: 4001)
    var s = Session(mode: .both)
    #expect(throws: ReplyIssue.long) { try s.submit(long) }
    #expect(s.last?.narration == long && s.count == 1)
    #expect(throws: ReplyIssue.oversize) { try s.submit(String(repeating: "i", count: 32_769)) }
    #expect(s.last?.narration == long && s.count == 1)
    var silent = Session(mode: .text)
    let audio = try silent.submit(long)
    #expect(audio == nil && silent.visibleText == long)
}
@Test func staleDelegate() {
    var gate = PlaybackGate()
    let old = gate.begin()
    gate.stop()
    let new = gate.begin()
    let stale = gate.finish(old)
    #expect(!stale)
    #expect(gate.active == new)
    let ok = gate.finish(new)
    #expect(ok)
    let duplicate = gate.finish(new)
    #expect(!duplicate)
}
