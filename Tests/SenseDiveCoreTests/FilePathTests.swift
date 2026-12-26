import Foundation
import Testing
import SenseDiveCore

@Test(arguments: [
    ("Hata Sources/App/Model.swift:42 içinde.", "Hata Model.swift içinde."),
    ("`~/.claude/settings.json` dosyası", "settings.json dosyası"),
    ("`/Volumes/Portable SSD/Proje/Rapor.md` hazır", "Rapor.md hazır"),
    ("Bak: ./build.sh, ../Tools/Icon.swift.", "Bak: build.sh, Icon.swift."),
    ("Model.swift:42:7 ve Model.swift:10-20", "Model.swift ve Model.swift"),
    ("src/app.ts’i değiştir", "app.ts’i değiştir"),
    ("`cat a/b.txt` çalıştır", "cat b.txt çalıştır"),
    ("[Model.swift:42](Sources/App/Model.swift:42) düzeldi", "Model.swift düzeldi")
])
func filesAreReadByName(_ text: String, _ spoken: String) throws {
    let reply = try Reply(text)
    #expect(reply.narration == spoken)
    #expect(reply.original == text)
}
@Test(arguments: ["ve/veya", "120 km/sa hız", "25/12/2026", "Sources/App klasörü", "ornek.com:8080", "saat 14.30",
                  "/bin/sh -c", "TCP/IP. Sonra", "1/2 oranı"])
func otherSlashesStay(_ text: String) throws {
    #expect(try Reply(text).narration == text)
}
@Test func readingContinuesAtAPlace() throws {
    let reply = try Reply("**Bir.** Sources/App/A.swift hazır.\n```\nkod\n```\nSon cümle.")
    #expect(reply.narration == "Bir. A.swift hazır. Son cümle.")
    func rest(_ piece: String) -> String? {
        let place = (reply.original as NSString).range(of: piece).location
        return reply.narrationOffset(at: place).map { (reply.narration as NSString).substring(from: $0) }
    }
    #expect(rest("Sources") == "A.swift hazır. Son cümle.")
    #expect(rest("Son") == "Son cümle.")
    // Code is not read, so reading goes on after it.
    #expect(rest("kod")?.trimmingCharacters(in: .whitespaces) == "Son cümle.")
    #expect(reply.narrationOffset(at: reply.original.utf16.count) == nil)
}
