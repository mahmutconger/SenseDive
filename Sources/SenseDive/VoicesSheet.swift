import SenseDiveCore
import SwiftUI

/// One voice for each language, also for those that are only recognized in answers.
struct VoicesSheet: View {
    @ObservedObject var m: Model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Diller ve sesler").font(.title2.bold())
            Text("Bir yanıt açıkça bu dillerden birindeyse seçtiğin sesle okunur. Kısa veya belirsiz yanıtlar ana dilde okunur.")
                .foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                ForEach(ReadingLanguage.allCases) { language in
                    GridRow {
                        Text(m.name(language)).fontWeight(language == m.language ? .semibold : .regular)
                        if m.voice(in: language) == nil {
                            Text("Bu dil için ses bulunamadı").foregroundStyle(.secondary)
                        } else {
                            VoicePicker(m: m, language: language)
                        }
                        Button { m.demo(language) } label: { Image(systemName: "play.fill").frame(width: 24) }
                            .buttonStyle(.borderless).disabled(m.voice(in: language) == nil)
                            .accessibilityLabel("Sesi dene").help("Sesi dene")
                    }
                }
            }
            Text("Yeni sesleri Sistem Ayarları’ndaki Erişilebilirlik bölümünden indirebilirsin.").font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Tamam") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width: 465)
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
