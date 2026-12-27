import SenseDiveCore
import SwiftUI

/// The panel for asking Claude: its key, its cost, and what it may see and do.
struct AssistantPage: View {
    @ObservedObject var m: Model
    @ObservedObject var assistant: Assistant
    var body: some View {
        Form {
            Section {
                Toggle(isOn: $m.usesAskPanel) {
                    Explained("Claude panelini kullan", "Bir kısayolla Claude’a sor, yanıtını dinle. Her soru API hesabından ücretlendirilir.")
                }
                if m.usesAskPanel { LabeledContent("Kısayol") { Text(verbatim: m.shortcut(for: .ask).title) } }
            }
            if m.usesAskPanel {
                Section {
                    AssistantKey(assistant: assistant)
                    AssistantChoices(assistant: assistant)
                    LabeledContent("Bu ay") { Text(Assistant.dollars(assistant.spending.total())) }
                } header: { Text("API hesabı") } footer: {
                    Text("Anahtarın yalnızca bu Mac’in Anahtar Zinciri’nde durur. Tutar tahminidir, kesin tutar Claude Console’dadır.").frame(maxWidth: .infinity, alignment: .leading)
                }
                Section("Neler yapabilir?") { AssistantOptions(m: m) }
            }
        }.formStyle(.grouped)
    }
}

struct AssistantKey: View {
    @ObservedObject var assistant: Assistant
    @State private var key = ""
    @State private var refused = false
    var body: some View {
        if assistant.hasKey {
            HStack {
                CheckRow(state: .done, text: "Anahtar kayıtlı")
                Spacer()
                Button("Sil", action: assistant.deleteKey).controlSize(.small).accessibilityLabel("API anahtarını sil")
            }
        } else {
            HStack {
                SecureField("API anahtarı", text: $key, prompt: Text("API anahtarı")).labelsHidden().textFieldStyle(.roundedBorder).onSubmit(save)
                Button("Kaydet", action: save).disabled(key.isEmpty)
                Link("Anahtar oluştur", destination: URL(string: "https://platform.claude.com/keys/api-keys")!)
            }
            if refused { CheckRow(state: .problem, text: "Anahtar kaydedilemedi. Tamamını kopyaladığından emin ol.") }
        }
    }
    private func save() {
        refused = !assistant.save(key: key)
        if !refused { key = "" }
    }
}

struct AssistantChoices: View {
    @ObservedObject var assistant: Assistant
    var body: some View {
        Picker("Model", selection: $assistant.model) {
            Text("Haiku 5.5, en hızlı").tag(ClaudeModel.haiku)
            Text("Sonnet 5.6, daha güçlü").tag(ClaudeModel.sonnet)
        }
        Picker("Aylık sınır", selection: $assistant.limit) {
            ForEach(Assistant.limits, id: \.self) { Text(Assistant.dollars($0)).tag($0) }
        }
    }
}

/// Each one is off until the user turns it on.
struct AssistantOptions: View {
    @ObservedObject var m: Model
    var body: some View {
        Toggle(isOn: Binding { m.asksBySpeaking || m.preparesSpeaking } set: { m.setAsksBySpeaking($0) }) {
            Explained("Konuşarak da sor", "Kısayolu basılı tutarken konuşursun. Ses yazıya bu Mac’te dökülür, saklanmaz ve gönderilmez. macOS gerekirse dil dosyalarını Apple’dan indirir.")
        }
        if m.preparesSpeaking { ProgressView().controlSize(.small) }
        if let problem = m.speakingProblem { CheckRow(state: .problem, text: LocalizedStringKey(problem)) }
        Toggle(isOn: Binding { m.readsWindow } set: { m.setReadsWindow($0) }) {
            Explained("Öndeki pencereyi de gönder", "Soru sorduğunda öndeki pencerenin metni de API’ye gider. Parola alanları okunmaz. Panelde her soru için kapatabilirsin.")
        }
        if m.readsWindow {
            CheckRow(state: m.canReadWindow ? .done : .waiting,
                     text: m.canReadWindow ? "Erişilebilirlik izni verildi" : "Sistem Ayarları’nda Gizlilik ve Güvenlik, Erişilebilirlik bölümünden SenseDive’a izin ver.")
            Toggle(isOn: $m.actsInWindow) {
                Explained("Bu pencerede tıklayıp yazabilsin", "Claude her adımı önce sorar, sen onaylamadan hiçbir şey yapılmaz. Her adımda pencerenin yeni metni de API’ye gider. Adından parola veya kart alanı olduğu anlaşılan yerlere yazamaz.")
            }
        }
        Text("“Dur”, “devam et”, “tekrar oku” ve “sonraki cümle” gibi komutları SenseDive kendisi yapar. API’ye gitmez, ücreti yoktur.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
