import AppKit
import SenseDiveCore
import SwiftUI

/// Leads through the setup: what to hear, how to connect it, with which voice, and whether an answer arrives.
struct SetupSheet: View {
    @ObservedObject var m: Model
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.sources

    private enum Step: Int, CaseIterable { case sources, connect, voice, trial }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Adım \(step.rawValue + 1) / \(Step.allCases.count)").font(.callout).foregroundStyle(.secondary)
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            }
            switch step {
            case .sources: SourcesStep(m: m)
            case .connect: ConnectStep(m: m)
            case .voice: VoiceStep(m: m)
            case .trial: TrialStep(m: m)
            }
            Spacer(minLength: 0)
            HStack {
                if step == .sources {
                    Button("Kapat") { dismiss() }.keyboardShortcut(.cancelAction)
                } else {
                    Button("Geri") { move(-1) }
                }
                Spacer()
                if step == .trial {
                    Button("Bitti") { dismiss() }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Devam") { move(1) }.keyboardShortcut(.defaultAction).disabled(!m.hasSource)
                }
            }
        }.padding(24).frame(width: 500).frame(minHeight: 400)
    }
    private var title: LocalizedStringKey {
        switch step {
        case .sources: "Neyi dinlemek istiyorsun?"
        case .connect: "Bağla"
        case .voice: "Sesini seç"
        case .trial: "Dene"
        }
    }
    private func move(_ by: Int) { step = Step(rawValue: step.rawValue + by) ?? step }
}

private struct SourcesStep: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            source("ChatGPT Skydive", "Yanıtını SenseDive paneline yazar. Bir özel talimat gerekir.", isOn: $m.usesSkydive)
            source("Claude Desktop", "Sohbette istediğinde yanıtını okutur.", isOn: $m.readsClaudeDesktop)
            source("Claude Code", "Bitirdiği her işin son yanıtını okutur.", isOn: $m.readsClaudeCode)
        }
        Text("Seçimini sonra buradan değiştirebilirsin.").font(.callout).foregroundStyle(.secondary)
    }
    private func source(_ name: String, _ about: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(.headline)
                Text(about).foregroundStyle(.secondary)
            }.padding(.leading, 6)
        }.toggleStyle(.checkbox)
    }
}

private struct ConnectStep: View {
    @ObservedObject var m: Model
    @State private var added: Added?
    private enum Added { case opened, noClaude }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if m.usesSkydive {
                part("ChatGPT Skydive", "Talimatı kopyala. ChatGPT’de Skydive ayarlarını aç, Custom instructions yanındaki Edit’e bas ve sona yapıştır. ChatGPT’nin genel özel talimatları yeterli olmayabilir.") {
                    CopyButton(title: "Talimatı kopyala", text: Model.instructions)
                }
            }
            if m.readsClaudeDesktop {
                part("Claude Desktop", "Claude açılır ve SenseDive eklentisini kurmak için onayını ister.") {
                    HStack {
                        Button("Claude’a ekle", action: addToClaude)
                        switch added {
                        case .opened: CheckRow(state: .waiting, text: "Claude penceresinde kurulumu onayla.")
                        case .noClaude: CheckRow(state: .problem, text: "Claude uygulaması açılamadı. Yüklü mü?")
                        case nil: EmptyView()
                        }
                    }
                }
            }
            if m.readsClaudeCode {
                part("Claude Code", "Komutu Terminal’e yapıştır ve Return’e bas. Açık oturumlar yeniden başlatılınca bağlanır.") {
                    Text(verbatim: Connector.claudeCodeCommand).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10).background { RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)) }
                    CopyButton(title: "Komutu kopyala", text: Connector.claudeCodeCommand)
                }
            }
        }
    }
    private func part(_ name: String, _ steps: LocalizedStringKey, @ViewBuilder action: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: name).font(.headline)
            Text(steps).fixedSize(horizontal: false, vertical: true)
            action()
        }
    }
    /// Claude shows what the extension does and asks before it installs anything.
    private func addToClaude() {
        guard let bundle = Bundle.main.url(forResource: "SenseDive", withExtension: "mcpb"),
              let claude = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") else {
            added = .noClaude
            return
        }
        NSWorkspace.shared.open([bundle], withApplicationAt: claude, configuration: .init()) { _, error in
            let opened = error == nil
            Task { @MainActor in added = opened ? .opened : .noClaude }
        }
    }
}

private struct CopyButton: View {
    let title: LocalizedStringKey
    let text: String
    @State private var copied = false
    var body: some View {
        HStack {
            Button(title) {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(text, forType: .string)
            }
            if copied { CheckRow(state: .done, text: "Kopyalandı") }
        }
    }
}

private struct VoiceStep: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Picker("Ana dil", selection: $m.language) {
                    ForEach(ReadingLanguage.allCases) { Text(m.name($0)).tag($0) }
                }.labelsHidden().fixedSize()
                if m.voice(in: m.language) == nil {
                    Text("Bu dil için ses bulunamadı").foregroundStyle(.secondary)
                } else {
                    VoicePicker(m: m, language: m.language).frame(maxWidth: 190)
                }
                Spacer()
                Button(m.speaking ? "Durdur" : "Sesi dene", systemImage: m.speaking ? "stop.fill" : "play.fill") {
                    if m.speaking { m.stop() } else { m.demo() }
                }
            }
            Text("Yeni sesleri Sistem Ayarları’ndaki Erişilebilirlik bölümünden indirebilirsin.").foregroundStyle(.secondary)
            Text("Hızı, ses düzeyini ve diğer dilleri ayarlar penceresinde değiştirebilirsin.").foregroundStyle(.secondary)
        }
    }
}

/// Turns green by itself when an answer arrives.
private struct TrialStep: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if m.usesSkydive { SkydiveCheck(m: m) }
            if m.readsClaudeDesktop { ClaudeDesktopCheck(m: m) }
            if m.readsClaudeCode { ClaudeCodeCheck(m: m) }
        }
    }
}
