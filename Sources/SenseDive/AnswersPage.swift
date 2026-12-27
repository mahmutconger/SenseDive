import SenseDiveCore
import SwiftUI

/// What is being read, how answers arrive, and the newest ones.
struct AnswersPage: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NowReading(m: m)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) { ForEach(ReplyMode.allCases, id: \.self, content: choice) }
                Text(about).font(.callout).foregroundStyle(.secondary)
            }
            reply
        }.padding(.horizontal, 22).padding(.bottom, 22)
    }
    private var about: LocalizedStringKey {
        switch m.mode {
        case .audio: "SenseDive yanıtı gizler. Skydive’ın kendi yazısı görünebilir."
        case .text: "Gelen yanıt gösterilir. Otomatik ses kapalı."
        case .both: "SenseDive’a gelen yanıt gösterilir ve otomatik okunur."
        }
    }
    /// The raw value is what the settings store, so it is not the title.
    private func title(_ mode: ReplyMode) -> LocalizedStringKey {
        switch mode {
        case .text: "Yazılı"
        case .audio: "Sesli"
        case .both: "İkisi"
        }
    }
    private func choice(_ mode: ReplyMode) -> some View {
        let selected = m.mode == mode
        return Button { m.changeMode(mode) } label: {
            Label(title(mode), systemImage: mode == .audio ? "speaker.wave.2" : mode == .text ? "text.alignleft" : "captions.bubble")
                .font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 38)
                .foregroundStyle(selected ? Palette.green : Color.primary)
                .background(selected ? Palette.green.opacity(0.12) : Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Palette.green : .secondary.opacity(0.25), lineWidth: selected ? 1.5 : 1))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var reply: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(m.showsEarlier ? "Önceki yanıt" : "Son yanıt").font(.headline)
                if let name = m.session.current?.source.name { Text(verbatim: name).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                if m.session.answers.count + m.session.waiting.count > 1 {
                    Menu {
                        Picker("Son yanıtlar", selection: Binding(get: { m.session.currentID ?? 0 }, set: { m.recall($0) })) {
                            ForEach((m.session.answers + m.session.waiting).reversed()) { answer in Text(verbatim: m.title(answer)).tag(answer.id) }
                        }.pickerStyle(.inline).labelsHidden()
                    } label: { Label("Son yanıtlar", systemImage: "clock") }.fixedSize()
                }
                Button { m.textSize -= 1 } label: { Image(systemName: "textformat.size.smaller") }.buttonStyle(.borderless)
                    .disabled(m.textSize <= Model.textSizes.lowerBound).accessibilityLabel("Yazıyı küçült").help("Yazıyı küçült")
                Button { m.textSize += 1 } label: { Image(systemName: "textformat.size.larger") }.buttonStyle(.borderless)
                    .disabled(m.textSize >= Model.textSizes.upperBound).accessibilityLabel("Yazıyı büyüt").help("Yazıyı büyüt")
            }
            Divider()
            Group {
                if let text = m.session.visibleText {
                    AnswerText(text: text, sentence: m.sentence, size: m.textSize, read: { m.read(from: $0) })
                        .help("Bir cümleden başlatmak için sağ tıkla ve “Buradan oku”yu seç.")
                } else {
                    empty
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack {
                Button { m.repeatLast() } label: {
                    if m.session.waiting.isEmpty {
                        Label(m.showsEarlier ? "Öncekini oku" : "Tekrar oku", systemImage: "arrow.counterclockwise")
                    } else {
                        Label("Bekleyeni oku", systemImage: "play")
                    }
                }.disabled(m.session.waiting.isEmpty && m.session.last?.narration.isEmpty != false)
                if !m.mode.showsBody && m.session.last != nil {
                    Button(m.session.revealed ? "Gizle" : "Metni göster", action: m.toggleBody)
                }
                Spacer()
                Button(action: m.clear) { Label("Temizle", systemImage: "trash") }.disabled(m.session.last == nil && m.session.waiting.isEmpty)
            }
        }
        .padding(16).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.06)))
    }
    @ViewBuilder private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            if m.session.last != nil {
                Text("Yanıt gizli.")
            } else if !m.hasSource {
                Text("SenseDive henüz hiçbir yere bağlı değil.")
                Button("Kurulum…", systemImage: "checklist") { m.showsSetup = true }
            } else if m.usesSkydive {
                Text("Skydive, SenseDive panelindeki Yanıt alanına yazıp Return’e bastığında yanıt burada görünür.")
            } else {
                Text("Yeni yanıtlar burada görünür.")
            }
        }.font(.system(size: 14)).lineSpacing(3).foregroundStyle(.secondary)
    }
}

/// The status in words, with the buttons that fit it.
private struct NowReading: View {
    @ObservedObject var m: Model
    var body: some View {
        HStack(spacing: 16) {
            Bars(isMoving: m.audible && !m.paused)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if m.alert { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange) }
                    Text(m.status).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                }
                Text(m.tally).font(.caption).opacity(0.75).lineLimit(1)
                if m.output == .speakers, m.mode.speaks, m.usesSkydive {
                    Text("Ses hoparlörden çıkıyor. Skydive’ın mikrofonu açıksa kulaklık tak.").font(.caption).opacity(0.75).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                if m.audible {
                    button("Önceki cümle", "backward.end.fill", m.previousSentence)
                    button(m.paused ? "Devam et" : "Duraklat", m.paused ? "play.circle.fill" : "pause.circle.fill", large: true, m.toggleSpeech)
                    button("Sonraki cümle", "forward.end.fill", m.nextSentence)
                } else if m.canContinue {
                    button("Kaldığı cümleden devam et", "play.circle.fill", large: true) { m.continueReading() }
                }
                if m.speaking { button("Sesi durdur", "stop.circle.fill", large: true, m.stop) }
            }
        }
        .foregroundStyle(.white).padding(.horizontal, 18).frame(maxWidth: .infinity, minHeight: 84)
        .background(LinearGradient(colors: [Palette.ink, Palette.sea], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 16))
    }
    private func button(_ title: LocalizedStringKey, _ symbol: String, large: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: large ? 30 : 16)).foregroundStyle(Palette.mint).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(title).help(title)
    }
}

/// Moves while something is read. It does not measure the sound.
private struct Bars: View {
    let isMoving: Bool
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    private static let heights = [10.0, 20, 32, 44, 26, 38, 18, 9]
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: !isMoving || reducesMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(Self.heights.indices, id: \.self) { i in
                    Capsule().fill(Palette.mint.opacity(isMoving ? 1 : 0.6))
                        .frame(width: 4, height: Self.heights[i] * (isMoving && !reducesMotion ? 0.65 + 0.35 * sin(time * 6 + Double(i) * 1.3) : 0.7))
                }
            }.frame(height: 46)
        }.accessibilityHidden(true)
    }
}
