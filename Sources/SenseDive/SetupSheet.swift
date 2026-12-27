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
            case .trial: Scrolling { TrialStep(m: m) }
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
        }.scrollBounceBehavior(.basedOnSize).frame(height: min(height, Console.smallest.height - 190))
    }
}

private struct SourcesStep: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Connection.allCases) { source($0.name, $0.about, isOn: $0.isOn(m)) }
            source(String(localized: "Claude paneli"), "Bir kısayolla Claude’a sor, yanıtını dinle. Her soru API hesabından ücretlendirilir.", isOn: $m.usesAskPanel)
        }
        Text("Seçimini sonra ayarlar penceresinden değiştirebilirsin.").font(.callout).foregroundStyle(.secondary)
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
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Connection.allCases.filter { $0.isOn(m).wrappedValue }) { connection in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: connection.name).font(.headline)
                    ConnectionGuide(connection: connection)
                }
            }
            if m.usesAskPanel {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Claude paneli").font(.headline)
                    Text("Bir API anahtarı gerekir, sorular API hesabından ücretlendirilir. Anahtarın yalnızca bu Mac’in Anahtar Zinciri’nde durur.")
                        .fixedSize(horizontal: false, vertical: true)
                    AssistantKey(assistant: m.assistant)
                    HStack(spacing: 16) { AssistantChoices(assistant: m.assistant).fixedSize() }
                    AssistantOptions(m: m).toggleStyle(.checkbox)
                }
            }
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
