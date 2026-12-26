import SwiftUI
import TurkishSpeechText

struct PronunciationSheet: View {
    @ObservedObject var m: Model
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Telaffuz sözlüğü").font(.title2.bold())
            Text("Yanlış okunan sözcükleri ve nasıl okunacaklarını yaz. Ekrandaki yanıt değişmez.").foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Text("Yazılışı").frame(maxWidth: .infinity, alignment: .leading)
                Text("Okunuşu").frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 56, height: 1)
            }.font(.callout.weight(.medium))
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(m.pronunciations) { entry in row(entry) }
                }.padding(2)
            }.frame(height: 190)
            Text("Büyük harfle yazılan sözcük yalnızca büyük harfli hâliyle bulunur. Kesme işaretinden sonraki ek korunur.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Sözcük ekle", systemImage: "plus") {
                    let entry = Pronunciation(written: "", spoken: "")
                    m.pronunciations.append(entry)
                    focused = entry.id
                }
                Spacer()
                Button("Tamam") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 465)
        .onDisappear { m.pronunciations.removeAll { !$0.isComplete } }
    }
    private func row(_ entry: Pronunciation) -> some View {
        HStack(spacing: 8) {
            TextField("Yazılışı", text: binding(entry, \.written), prompt: Text(verbatim: "GitHub")).focused($focused, equals: entry.id)
            TextField("Okunuşu", text: binding(entry, \.spoken), prompt: Text(verbatim: "git hab"))
            Button { m.hear(entry) } label: { Image(systemName: "play.fill").frame(width: 24) }
                .disabled(!entry.isComplete).accessibilityLabel("Dinle").help("Dinle")
            Button { m.pronunciations.removeAll { $0.id == entry.id } } label: { Image(systemName: "trash").frame(width: 24) }
                .accessibilityLabel("Sil").help("Sil")
        }.textFieldStyle(.roundedBorder).buttonStyle(.borderless)
    }
    /// Looks the entry up by its id, because a deleted row can still be asked for its text.
    private func binding(_ entry: Pronunciation, _ part: WritableKeyPath<Pronunciation, String>) -> Binding<String> {
        Binding(get: { (m.pronunciations.first { $0.id == entry.id } ?? entry)[keyPath: part] }, set: { text in
            guard let i = m.pronunciations.firstIndex(where: { $0.id == entry.id }) else { return }
            m.pronunciations[i][keyPath: part] = text
        })
    }
}
