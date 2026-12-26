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
                if m.readsClaudeCode {
                    GridRow {
                        Text(verbatim: "")
                        Text("Genel ses").gridCellColumns(2)
                        Text(verbatim: "Claude Code").gridCellColumns(2)
                    }.font(.callout).foregroundStyle(.secondary)
                }
                ForEach(ReadingLanguage.allCases) { language in
                    GridRow {
                        Text(m.name(language)).fontWeight(language == m.language ? .semibold : .regular)
                        if m.voice(in: language) == nil {
                            Text("Bu dil için ses bulunamadı").foregroundStyle(.secondary)
                        } else {
                            VoicePicker(m: m, language: language)
                        }
                        sample(language)
                        if m.readsClaudeCode {
                            ClaudeCodeVoicePicker(m: m, language: language)
                            sample(language, forClaudeCode: true)
                        }
                    }
                }
            }
            Text("Yeni sesleri Sistem Ayarları’ndaki Erişilebilirlik bölümünden indirebilirsin.").font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Tamam") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width: m.readsClaudeCode ? 640 : 465)
    }
    private func sample(_ language: ReadingLanguage, forClaudeCode: Bool = false) -> some View {
        Button { m.demo(language, forClaudeCode: forClaudeCode) } label: { Image(systemName: "play.fill").frame(width: 24) }
            .buttonStyle(.borderless).disabled(m.voice(in: language) == nil)
            .accessibilityLabel(forClaudeCode ? "Claude Code sesini dene" : "Sesi dene")
            .help(forClaudeCode ? "Claude Code sesini dene" : "Sesi dene")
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
