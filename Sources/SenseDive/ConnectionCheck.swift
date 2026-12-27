import SwiftUI
import SenseDiveCore

/// One line of a connection check.
struct CheckRow: View {
    enum State { case done, waiting, problem }
    let state: State
    let text: LocalizedStringKey

    var body: some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: state == .done ? "checkmark.circle.fill" : state == .waiting ? "circle.dotted" : "exclamationmark.triangle.fill")
                .foregroundStyle(state == .done ? Palette.green : state == .waiting ? Color.secondary : Color.orange)
        }.font(.callout)
    }
}

/// Follows a trial question live. It shows when an answer came, never its text.
struct SkydiveCheck: View {
    @ObservedObject var m: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Bağlantı denemesi").font(.headline)
            CheckRow(state: m.running ? .done : .problem, text: m.running ? "Skydive açık" : "Skydive kapalı")
            CheckRow(state: m.panelOpen ? .done : .problem, text: m.panelOpen ? "Panel görünür" : "Panel gizli")
            if let last = m.lastPanelAnswer {
                let time = last.date.formatted(date: .omitted, time: .standard)
                if last.hasEndMark {
                    CheckRow(state: .done, text: "Panele son yanıt \(time) geldi.")
                } else {
                    CheckRow(state: .problem, text: "Panele son yanıt \(time) geldi, sonunda [son] yoktu. Özel talimat eski olabilir.")
                }
            } else {
                CheckRow(state: .waiting, text: "Panele henüz yanıt gelmedi. Skydive’a bir soru sor.")
            }
            Times(m: m)
        }
    }
}

/// Says which part of the wait is SenseDive's. The time before Skydive begins to type cannot be seen from here.
private struct Times: View {
    @ObservedObject var m: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let last = m.typingTimes.last, let median = m.typingTimes.median {
                Text("Yanıtın panele yazılması: son \(text(last)), genelde \(text(median))")
            }
            if let last = m.speechTimes.last, let median = m.speechTimes.median {
                Text("Return’den okumanın başlamasına: son \(text(last)), genelde \(text(median))")
            }
        }.font(.caption).foregroundStyle(.secondary)
    }
    private func text(_ time: Duration) -> String {
        time.formatted(.units(allowed: [.seconds], width: .abbreviated, fractionalPart: .show(length: 1)))
    }
}

struct ClaudeCodeCheck: View {
    @ObservedObject var m: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Bağlantı denemesi").font(.headline)
                Spacer()
                Button("Bağlantıyı dene", action: m.tryClaudeCode).disabled(!m.readsClaudeCode || m.trial == .running)
            }
            switch m.trial {
            case .none: CheckRow(state: .waiting, text: m.readsClaudeCode ? "SenseDive tarafı henüz denenmedi." : "Önce anahtarı aç.")
            case .running: CheckRow(state: .waiting, text: "Deneniyor…")
            case .passed: CheckRow(state: .done, text: "SenseDive tarafı çalışıyor.")
            case .failed: CheckRow(state: .problem, text: "Deneme yanıtı ulaşmadı. SenseDive’ı kapatıp yeniden aç.")
            }
            if let date = m.lastClaudeCodeAnswer {
                CheckRow(state: .done, text: "Claude Code’dan son yanıt \(date.formatted(date: .omitted, time: .standard)) geldi.")
            } else {
                CheckRow(state: .waiting, text: "Claude Code’dan henüz yanıt gelmedi. Ayarı ekledikten sonra bir soru sor.")
            }
        }
    }
}
