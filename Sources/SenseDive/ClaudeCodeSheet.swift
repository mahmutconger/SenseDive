import SwiftUI
import SenseDiveCore

/// Shows what to add to Claude Code. The user adds it, because the file is theirs.
struct ClaudeCodeSheet: View {
    @ObservedObject var m: Model
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    private let settings = ClaudeCodeAnswer.settings(executable: Bundle.main.executablePath ?? "")

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Claude Code ile kullan").font(.title2.bold())
            Text("1. Bu metni ~/.claude/settings.json dosyasına ekle. Tek bir proje için o projedeki .claude/settings.local.json dosyasını kullan. Dosyada “hooks” bölümü varsa “Stop” kısmını onun içine ekle.")
            Text(verbatim: settings).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12).background { RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)) }
            Button(copied ? "Metin kopyalandı" : "Metni kopyala") {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(settings, forType: .string)
            }
            Text("2. Claude Code bir işi bitirdiğinde son yanıtı okunur. Ara adımlar, alt ajanlar ve hatalar okunmaz.")
            Text("3. Başka bir yanıt okunuyorsa yeni yanıt bekler. “Bekleyeni oku” ile dinlersin.")
            Text("SenseDive kapalıyken veya ekran kilitliyken yanıt alınmaz. Uygulamayı taşırsan metni yeniden kopyala.")
                .foregroundStyle(.secondary)
            Divider()
            Toggle("Claude Code yanıtlarını da oku", isOn: $m.readsClaudeCode).toggleStyle(.switch).controlSize(.small)
            Text("Farklı bir sesle okutmak için ayarlardaki “Diller…” penceresini aç.").font(.callout).foregroundStyle(.secondary)
            ClaudeCodeCheck(m: m)
            HStack { Spacer(); Button("Tamam") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.fixedSize(horizontal: false, vertical: true).padding(24).frame(width: 500)
    }
}
