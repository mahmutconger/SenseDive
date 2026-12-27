import SenseDiveCore
import SwiftUI

/// Asks the user about one step. Only a click agrees, so nothing that types into the panel can.
struct StepView: View {
    let request: WindowSteps.Request
    let decide: (Bool) -> Void
    /// A double click on the step before must not agree to this one.
    @State private var isReady = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(request.title.isEmpty ? request.app : "\(request.app) · \(request.title)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(question).font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            if case .write(_, let text, let replaces) = request.step {
                ScrollView {
                    Text(verbatim: text.isEmpty ? "—" : text).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                }
                .frame(height: text.count > 120 || text.contains("\n") ? 96 : 52)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                if replaces, !request.control.value.isEmpty {
                    Text("Alandaki şu metin silinir: \(request.control.value)").font(.caption).foregroundStyle(Color.orange).lineLimit(2)
                }
            }
            if request.control.kind == .menu {
                Text("Menü açılıp okunur ve kapatılır. Hiçbir şey seçilmez.").font(.caption).foregroundStyle(.secondary)
            }
            if request.control.isRisky {
                Label("Bu adım geri alınamayabilir.", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Color.orange)
            }
            HStack {
                Spacer()
                Button("Vazgeç") { decide(false) }
                Button(action) { decide(true) }.buttonStyle(.borderedProminent).tint(request.control.isRisky ? Color.orange : Palette.green)
                    .disabled(!isReady)
            }
        }
        .padding(12)
        .background(Palette.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .task {
            try? await Task.sleep(for: .milliseconds(700))
            isReady = true
        }
    }
    private var action: LocalizedStringKey {
        switch request.control.kind {
        case .field: "Yaz"
        case .menu: "Bak"
        case .item, .row: "Seç"
        case .button, .link, .checkbox, .option: "Bas"
        }
    }
    private var replaces: Bool { if case .write(_, _, true) = request.step { true } else { false } }
    private var question: String {
        let label = request.control.label
        return switch request.control.kind {
        case .button: String(localized: "“\(label)” düğmesine basılsın mı?")
        case .link: String(localized: "“\(label)” bağlantısı açılsın mı?")
        case .checkbox: String(localized: "“\(label)” kutusu değiştirilsin mi?")
        case .menu: String(localized: "“\(label)” menüsüne bakılsın mı?")
        case .item: String(localized: "“\(request.control.menu)” menüsünden “\(label)” seçilsin mi?")
        case .row: String(localized: "“\(label)” satırı seçilsin mi?")
        case .option: String(localized: "“\(label)” seçilsin mi?")
        case .field: replaces ? String(localized: "“\(label)” alanına şu metin yazılsın mı?") : String(localized: "“\(label)” alanına şu metin eklensin mi?")
        }
    }
}
