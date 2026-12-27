import SenseDiveCore
import SwiftUI
import TurkishSpeechText

/// Voices, speed, languages and pronunciations.
struct VoicePage: View {
    @ObservedObject var m: Model
    @FocusState private var focused: UUID?

    var body: some View {
        Form {
            Section {
                Picker("Ana dil", selection: $m.language) {
                    ForEach(ReadingLanguage.allCases) { Text(m.name($0)).tag($0) }
                }
                voice("Ses", m.language)
                LabeledContent("Okuma hızı") {
                    HStack {
                        Slider(value: $m.rate, in: ReadingSpeed.range, step: 0.05).labelsHidden().accessibilityLabel("Okuma hızı")
                        Text(verbatim: String(format: "%.2f×", m.rate)).monospacedDigit().foregroundStyle(.secondary).frame(width: 46, alignment: .trailing)
                    }.frame(maxWidth: 280)
                }
                LabeledContent("Ses düzeyi") {
                    HStack {
                        Slider(value: $m.volume, in: 0.1...1, step: 0.1).labelsHidden().accessibilityLabel("Ses düzeyi")
                            .help("Mac’in ses düzeyine göre. Sonraki okumada geçerli olur.")
                        Text(m.volume, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary).frame(width: 46, alignment: .trailing)
                    }.frame(maxWidth: 280)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Yeni sesleri Sistem Ayarları’ndaki Erişilebilirlik bölümünden indirebilirsin.")
                    outputNote
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Diğer diller") {
                Toggle(isOn: $m.readsOtherLanguages) {
                    Explained("Başka dildeki yanıtları o dilin sesiyle oku", "Kısa veya belirsiz yanıtlar ana dilde okunur.")
                }
                if m.readsOtherLanguages {
                    ForEach(ReadingLanguage.allCases.filter { $0 != m.language }) { voice(LocalizedStringKey(m.name($0)), $0) }
                }
            }
            if m.readsClaudeCode {
                Section {
                    ForEach(ReadingLanguage.allCases) { language in
                        LabeledContent(m.name(language)) {
                            HStack {
                                ClaudeCodeVoicePicker(m: m, language: language)
                                sample(language, forClaudeCode: true)
                            }
                        }
                    }
                } header: { Text("Claude Code sesi") } footer: {
                    Text("Ayrı bir ses, yanıtın nereden geldiğini duyurur.").frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Section {
                ForEach(m.pronunciations) { row($0) }
                Button("Sözcük ekle", systemImage: "plus") {
                    let entry = Pronunciation(written: "", spoken: "")
                    m.pronunciations.append(entry)
                    focused = entry.id
                }
            } header: { Text("Telaffuz sözlüğü") } footer: {
                Text("Yanlış okunan sözcükleri ve nasıl okunacaklarını yaz. Ekrandaki yanıt değişmez. Büyük harfle yazılan sözcük yalnızca büyük harfli hâliyle bulunur. Kesme işaretinden sonraki ek korunur.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .onDisappear { m.pronunciations.removeAll { !$0.isComplete } }
    }
    @ViewBuilder private var outputNote: some View {
        switch m.output {
        case .headphones: Text("Ses kulaklıktan çıkıyor.")
        case .speakers: Text("Ses hoparlörden çıkıyor. Skydive’ın mikrofonu açıksa kulaklık tak.")
        case .unknown: Text("Mac’te seslendirilir. Mikrofon açıksa kulaklık kullan.")
        }
    }
    private func voice(_ title: LocalizedStringKey, _ language: ReadingLanguage) -> some View {
        LabeledContent(title) {
            HStack {
                if m.voice(in: language) == nil {
                    Text("Bu dil için ses bulunamadı").foregroundStyle(.secondary)
                } else {
                    VoicePicker(m: m, language: language)
                }
                if language == m.language {
                    Button(m.speaking ? "Durdur" : "Sesi dene", systemImage: m.speaking ? "stop.fill" : "play.fill") {
                        if m.speaking { m.stop() } else { m.demo() }
                    }
                } else {
                    sample(language)
                }
            }
        }
    }
    private func sample(_ language: ReadingLanguage, forClaudeCode: Bool = false) -> some View {
        Button { m.demo(language, forClaudeCode: forClaudeCode) } label: { Image(systemName: "play.fill").frame(width: 24) }
            .buttonStyle(.borderless).disabled(m.voice(in: language) == nil)
            .accessibilityLabel(forClaudeCode ? "Claude Code sesini dene" : "Sesi dene")
            .help(forClaudeCode ? "Claude Code sesini dene" : "Sesi dene")
    }
    private func row(_ entry: Pronunciation) -> some View {
        HStack(spacing: 8) {
            TextField("Yazılışı", text: binding(entry, \.written), prompt: Text(verbatim: "GitHub")).focused($focused, equals: entry.id)
            Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Okunuşu", text: binding(entry, \.spoken), prompt: Text(verbatim: "git hab"))
            Button { m.hear(entry) } label: { Image(systemName: "play.fill").frame(width: 24) }
                .disabled(!entry.isComplete).accessibilityLabel("Dinle").help("Dinle")
            Button { m.pronunciations.removeAll { $0.id == entry.id } } label: { Image(systemName: "trash").frame(width: 24) }
                .accessibilityLabel("Sil").help("Sil")
        }.labelsHidden().textFieldStyle(.roundedBorder).buttonStyle(.borderless)
    }
    /// Looks the entry up by its id, because a deleted row can still be asked for its text.
    private func binding(_ entry: Pronunciation, _ part: WritableKeyPath<Pronunciation, String>) -> Binding<String> {
        Binding(get: { (m.pronunciations.first { $0.id == entry.id } ?? entry)[keyPath: part] }, set: { text in
            guard let i = m.pronunciations.firstIndex(where: { $0.id == entry.id }) else { return }
            m.pronunciations[i][keyPath: part] = text
        })
    }
}

/// Another voice tells by ear where an answer came from.
private struct ClaudeCodeVoicePicker: View {
    @ObservedObject var m: Model
    let language: ReadingLanguage
    var body: some View {
        Picker("Claude Code sesi", selection: Binding(get: { m.claudeCodeVoice(in: language)?.identifier },
                                                      set: { m.chooseForClaudeCode($0, in: language) })) {
            Text("Aynı ses").tag(String?.none)
            ForEach(m.voices[language] ?? [], id: \.identifier) { voice in
                Text(m.label(voice)).tag(String?.some(voice.identifier))
            }
        }.labelsHidden().disabled(m.voice(in: language) == nil)
    }
}

struct VoicePicker: View {
    @ObservedObject var m: Model
    let language: ReadingLanguage
    var body: some View {
        Picker("Ses", selection: Binding(get: { m.voice(in: language)?.identifier ?? "" }, set: { m.choose($0, in: language) })) {
            ForEach(m.voices[language] ?? [], id: \.identifier) { voice in
                Text(m.label(voice)).tag(voice.identifier)
            }
        }.labelsHidden()
    }
}
