import SwiftUI
import SenseDiveCore

/// Shows what to add to Claude Desktop. The user adds it, because the file is theirs.
struct ClaudeDesktopSheet: View {
    @ObservedObject var m: Model
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    private let settings = SpeechTool.settings(executable: Bundle.main.executablePath ?? "")

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Claude Desktop ile kullan").font(.title2.bold())
            Text("1. Claude uygulamasında Settings, Developer, Edit Config yolunu izle ve bu metni açılan dosyaya ekle. Dosyada “mcpServers” bölümü varsa yalnızca “sensedive” kısmını onun içine ekle.")
            Text(verbatim: settings).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12).background { RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)) }
            Button(copied ? "Metin kopyalandı" : "Metni kopyala") {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(settings, forType: .string)
            }
            Text("2. Claude uygulamasını tamamen kapatıp yeniden aç. Sonra sorunun sonuna “yanıtını SenseDive ile oku” yaz.")
            Text("Claude yalnızca okunmasını istediğin metni gönderir. Aracı atlayabilir veya metni biraz değiştirebilir. Sohbetlerin SenseDive’a açılmaz.")
                .foregroundStyle(.secondary)
            Divider()
            Toggle("Claude Desktop’ın gönderdiği metinleri oku", isOn: $m.readsClaudeDesktop).toggleStyle(.switch).controlSize(.small)
            if let date = m.lastClaudeDesktopAnswer {
                CheckRow(state: .done, text: "Claude Desktop’tan son metin \(date.formatted(date: .omitted, time: .standard)) geldi.")
            } else {
                CheckRow(state: .waiting, text: m.readsClaudeDesktop ? "Claude Desktop’tan henüz metin gelmedi." : "Önce anahtarı aç.")
            }
            HStack { Spacer(); Button("Tamam") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.fixedSize(horizontal: false, vertical: true).padding(24).frame(width: 500)
    }
}
