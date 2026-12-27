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
            Text(verbatim: "ChatGPT Skydive").font(.headline)
            CheckRow(state: m.running ? .done : .problem, text: m.running ? "Skydive açık" : "Skydive kapalı")
            HStack {
                CheckRow(state: m.panelOpen ? .done : .problem, text: m.panelOpen ? "Panel görünür" : "Panel gizli")
                if !m.panelOpen { Button("Paneli aç", action: m.togglePanel).controlSize(.small) }
            }
            if let last = m.lastPanelAnswer {
                let time = last.date.formatted(date: .omitted, time: .standard)
                if last.hasEndMark {
                    CheckRow(state: .done, text: "Panele son yanıt \(time) geldi.")
                } else {
                    CheckRow(state: .problem, text: "Panele son yanıt \(time) geldi, sonunda [son] yoktu. Özel talimat eski olabilir.")
                }
            } else {
                CheckRow(state: .waiting, text: "Panele henüz yanıt gelmedi. Skydive’a bir soru sor.")
                Text("Gelmezse Skydive’a “Özel talimatlarımda SenseDive hakkında ne yazıyor?” diye sor. Bilmiyorsa metin yanlış yerdedir.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
    private func text(_ time: Duration) -> String { time.inSeconds }
}

private extension Duration {
    var inSeconds: String { formatted(.units(allowed: [.seconds], width: .abbreviated, fractionalPart: .show(length: 1))) }
}

struct ClaudeDesktopCheck: View {
    @ObservedObject var m: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "Claude Desktop").font(.headline)
            if let date = m.lastClaudeDesktopAnswer {
                CheckRow(state: .done, text: "Claude Desktop’tan son metin \(date.formatted(date: .omitted, time: .standard)) geldi.")
            } else {
                CheckRow(state: .waiting, text: "Claude’a bir soru sor ve sonuna “yanıtını SenseDive ile oku” yaz. Aracı kullanmak için izin isterse onayla.")
            }
        }
    }
}

struct ClaudeCodeCheck: View {
    @ObservedObject var m: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: "Claude Code").font(.headline)
                Spacer()
                Button("SenseDive’ı dene", action: m.tryClaudeCode).disabled(m.trial == .running).controlSize(.small)
            }
            switch m.trial {
            case .none: EmptyView()
            case .running: CheckRow(state: .waiting, text: "Deneniyor…")
            case .passed: CheckRow(state: .done, text: "SenseDive tarafı çalışıyor.")
            case .failed: CheckRow(state: .problem, text: "Deneme yanıtı ulaşmadı. SenseDive’ı kapatıp yeniden aç.")
            }
            if let date = m.lastClaudeCodeAnswer {
                CheckRow(state: .done, text: "Claude Code’dan son yanıt \(date.formatted(date: .omitted, time: .standard)) geldi.")
            } else {
                CheckRow(state: .waiting, text: "Claude Code’dan henüz yanıt gelmedi. Yeni bir oturumda bir soru sor.")
            }
        }
    }
}

struct AssistantCheck: View {
    @ObservedObject var m: Model
    @ObservedObject var assistant: Assistant

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Claude paneli").font(.headline)
            if !assistant.hasKey {
                CheckRow(state: .problem, text: "API anahtarı eklenmedi. Geri dönüp ekle.")
            } else if let problem = assistant.problem {
                CheckRow(state: .problem, text: LocalizedStringKey(problem))
            } else if let date = assistant.lastAnswer {
                CheckRow(state: .done, text: "Claude’un son yanıtı \(date.formatted(date: .omitted, time: .standard)) geldi.")
            } else {
                CheckRow(state: .waiting, text: "\(m.shortcut(for: .ask).title) ile paneli aç ve bir soru sor.")
                if m.canListen { Text("Konuşarak sormak için tuşları basılı tut, sorunu söyle ve bırak.").font(.caption).foregroundStyle(.secondary) }
            }
            if let last = m.askTimes.last, let median = m.askTimes.median {
                Text("Sorudan okumanın başlamasına: son \(last.inSeconds), genelde \(median.inSeconds)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
