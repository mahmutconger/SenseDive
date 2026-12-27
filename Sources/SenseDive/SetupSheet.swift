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
            case .connect: Scrolling { ConnectStep(m: m) }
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

/// Only scrolls if there is not enough room for all of it. A sheet that is taller than its window loses its title and buttons.
private struct Scrolling<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var height = 0.0
    var body: some View {
        ScrollView {
            content.frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: Double.self, of: { Double($0.size.height) }) { height = $0 }
        }.scrollBounceBehavior(.basedOnSize).frame(height: min(height, 610, Double(NSScreen.main?.visibleFrame.height ?? 900) - 240))
    }
}

private struct SourcesStep: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            source("ChatGPT Skydive", "Yanıtını SenseDive paneline yazar. Bir özel talimat gerekir.", isOn: $m.usesSkydive)
            source("Claude Desktop", "Sohbette istediğinde yanıtını okutur.", isOn: $m.readsClaudeDesktop)
            source("Claude Code", "Bitirdiği her işin son yanıtını okutur.", isOn: $m.readsClaudeCode)
            source(String(localized: "Claude paneli"), "Bir kısayolla Claude’a sor, yanıtını dinle. Her soru API hesabından ücretlendirilir.", isOn: $m.usesAskPanel)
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
            if m.usesAskPanel {
                part(String(localized: "Claude paneli"), "Bir API anahtarı gerekir, sorular API hesabından ücretlendirilir. Anahtarın yalnızca bu Mac’in Anahtar Zinciri’nde durur.") {
                    AssistantSetup(m: m, assistant: m.assistant)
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

private struct AssistantSetup: View {
    @ObservedObject var m: Model
    @ObservedObject var assistant: Assistant
    @State private var key = ""
    @State private var refused = false

    var body: some View {
        if assistant.hasKey {
            HStack {
                CheckRow(state: .done, text: "Anahtar kayıtlı")
                Button("Sil", action: assistant.deleteKey).controlSize(.small).accessibilityLabel("API anahtarını sil")
            }
        } else {
            HStack {
                SecureField("API anahtarı", text: $key).onSubmit(save)
                Button("Kaydet", action: save).disabled(key.isEmpty)
                Link("Anahtar oluştur", destination: URL(string: "https://platform.claude.com/keys/api-keys")!)
            }
            if refused { CheckRow(state: .problem, text: "Anahtar kaydedilemedi. Tamamını kopyaladığından emin ol.") }
        }
        HStack(spacing: 16) {
            Picker("Model", selection: $assistant.model) {
                Text("Haiku 5.5, en hızlı").tag(ClaudeModel.haiku)
                Text("Sonnet 5.6, daha güçlü").tag(ClaudeModel.sonnet)
            }.fixedSize()
            Picker("Aylık sınır", selection: $assistant.limit) {
                ForEach(Assistant.limits, id: \.self) { Text(Assistant.dollars($0)).tag($0) }
            }.fixedSize()
        }
        HStack {
            Toggle("Konuşarak da sor", isOn: Binding { m.asksBySpeaking || m.preparesSpeaking } set: { m.setAsksBySpeaking($0) }).toggleStyle(.checkbox)
            if m.preparesSpeaking { ProgressView().controlSize(.small) }
        }
        Text("Kısayolu basılı tutarken konuşursun. Ses yazıya bu Mac’te dökülür, saklanmaz ve gönderilmez. macOS gerekirse dil dosyalarını Apple’dan indirir.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if let problem = m.speakingProblem { CheckRow(state: .problem, text: LocalizedStringKey(problem)) }
        Text("“Dur”, “devam et”, “tekrar oku” ve “sonraki cümle” gibi komutları SenseDive kendisi yapar. API’ye gitmez, ücreti yoktur.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Toggle("Öndeki pencereyi de gönder", isOn: Binding { m.readsWindow } set: { m.setReadsWindow($0) }).toggleStyle(.checkbox)
        Text("Soru sorduğunda öndeki pencerenin metni de API’ye gider. Parola alanları okunmaz. Panelde her soru için kapatabilirsin.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if m.readsWindow {
            CheckRow(state: m.canReadWindow ? .done : .waiting,
                     text: m.canReadWindow ? "Erişilebilirlik izni verildi" : "Sistem Ayarları’nda Gizlilik ve Güvenlik, Erişilebilirlik bölümünden SenseDive’a izin ver.")
            Toggle("Bu pencerede tıklayıp yazabilsin", isOn: $m.actsInWindow).toggleStyle(.checkbox)
            Text("Claude her adımı önce sorar, sen onaylamadan hiçbir şey yapılmaz. Her adımda pencerenin yeni metni de API’ye gider. Adından parola veya kart alanı olduğu anlaşılan yerlere yazamaz.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func save() {
        refused = !assistant.save(key: key)
        if !refused { key = "" }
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
            if m.usesAskPanel { AssistantCheck(m: m, assistant: m.assistant) }
        }
    }
}
