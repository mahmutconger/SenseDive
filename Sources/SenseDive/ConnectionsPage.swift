import AppKit
import SenseDiveCore
import SwiftUI

/// Where answers come from. The setup shows the same guides one after another.
enum Connection: CaseIterable, Identifiable {
    case skydive, claudeDesktop, claudeCode
    var id: Self { self }
    var name: String {
        switch self {
        case .skydive: "ChatGPT Skydive"
        case .claudeDesktop: "Claude Desktop"
        case .claudeCode: "Claude Code"
        }
    }
    var about: LocalizedStringKey {
        switch self {
        case .skydive: "Yanıtını SenseDive paneline yazar. Bir özel talimat gerekir."
        case .claudeDesktop: "Sohbette istediğinde yanıtını okutur."
        case .claudeCode: "Bitirdiği her işin son yanıtını okutur."
        }
    }
    @MainActor func isOn(_ m: Model) -> Binding<Bool> {
        switch self {
        case .skydive: Binding { m.usesSkydive } set: { m.usesSkydive = $0 }
        case .claudeDesktop: Binding { m.readsClaudeDesktop } set: { m.readsClaudeDesktop = $0 }
        case .claudeCode: Binding { m.readsClaudeCode } set: { m.readsClaudeCode = $0 }
        }
    }
    @MainActor func lastAnswer(_ m: Model) -> Date? {
        switch self {
        case .skydive: m.lastPanelAnswer?.date
        case .claudeDesktop: m.lastClaudeDesktopAnswer
        case .claudeCode: m.lastClaudeCodeAnswer
        }
    }
}

struct ConnectionsPage: View {
    @ObservedObject var m: Model
    var body: some View {
        Form {
            ForEach(Connection.allCases) { ConnectionSection(m: m, connection: $0) }
            Section {
                LabeledContent {
                    Button("Kurulum…", systemImage: "checklist") { m.showsSetup = true }
                } label: { Explained("Adım adım kurulum", "Bağlar, sesi seçtirir ve ilk yanıtı bekler.") }
            }
        }.formStyle(.grouped)
    }
}

private struct ConnectionSection: View {
    @ObservedObject var m: Model
    let connection: Connection
    @State private var showsGuide = false
    var body: some View {
        let isOn = connection.isOn(m)
        Section {
            Toggle(isOn: isOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: connection.name).font(.headline)
                    Text(connection.about).font(.caption).foregroundStyle(.secondary)
                }
            }
            if isOn.wrappedValue {
                HStack {
                    if let date = connection.lastAnswer(m) {
                        CheckRow(state: .done, text: "Son yanıt \(date.formatted(date: .omitted, time: .standard)) geldi.")
                    } else {
                        CheckRow(state: .waiting, text: "Bu açılışta henüz yanıt gelmedi")
                    }
                    Spacer()
                    Button(showsGuide ? "Gizle" : "Nasıl bağlanır?") { showsGuide.toggle() }.controlSize(.small)
                }
                if showsGuide { ConnectionGuide(connection: connection).padding(.vertical, 4) }
            }
        }.onChange(of: isOn.wrappedValue) { showsGuide = $1 }
    }
}

/// What the user does once to connect it.
struct ConnectionGuide: View {
    let connection: Connection
    @State private var added: Added?
    private enum Added { case opened, noClaude }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(steps).fixedSize(horizontal: false, vertical: true)
            switch connection {
            case .skydive: CopyButton(title: "Talimatı kopyala", text: Model.instructions)
            case .claudeDesktop:
                HStack {
                    Button("Claude’a ekle", action: addToClaude)
                    switch added {
                    case .opened: CheckRow(state: .waiting, text: "Claude penceresinde kurulumu onayla.")
                    case .noClaude: CheckRow(state: .problem, text: "Claude uygulaması açılamadı. Yüklü mü?")
                    case nil: EmptyView()
                    }
                }
            case .claudeCode:
                Text(verbatim: Connector.claudeCodeCommand).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                CopyButton(title: "Komutu kopyala", text: Connector.claudeCodeCommand)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var steps: LocalizedStringKey {
        switch connection {
        case .skydive: "Talimatı kopyala. ChatGPT’de Skydive ayarlarını aç, Custom instructions yanındaki Edit’e bas ve sona yapıştır. ChatGPT’nin genel özel talimatları yeterli olmayabilir."
        case .claudeDesktop: "Claude açılır ve SenseDive eklentisini kurmak için onayını ister."
        case .claudeCode: "Komutu Terminal’e yapıştır ve Return’e bas. Açık oturumlar yeniden başlatılınca bağlanır."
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
