import AVFoundation
import SwiftUI
import SenseDiveCore

enum Palette {
    static let green = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua {
            return NSColor(srgbRed:0.38, green:0.86, blue:0.73, alpha:1)
        }
        return NSColor(srgbRed:0.02, green:0.42, blue:0.37, alpha:1)
    })
    static let ink = Color(red:0.05,green:0.19,blue:0.22)
    static let mint = Color(red:0.58,green:0.94,blue:0.79)
}

private struct Header: View {
    @ObservedObject var m: Model
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 9) {
                Text(verbatim: "SenseDive").font(.system(size: 32, weight:.bold,design:.rounded))
                HStack(spacing: 7) {
                    Circle().fill(m.running ? Palette.mint : .white.opacity(0.55)).frame(width: 7,height: 7)
                    Text(m.running ? "Skydive açık" : "Skydive kapalı")
                    Text(verbatim: "·")
                    Text(m.panelOpen ? "Panel görünür" : "Panel gizli")
                }.font(.system(size: 13,weight: .medium))
            }
            Spacer()
            HStack(spacing: 5) {
                ForEach(Array([9,22,34,18,8,29,49,61,38,15,9,24,38,20,8].enumerated()),id:\.offset) { i, size in
                    Capsule().fill(Palette.mint.opacity(m.speaking ? 1 : 0.88))
                        .frame(width: 5, height: CGFloat(size))
                }
            }.accessibilityHidden(true)
        }.padding(.horizontal,24).padding(.top,14).frame(height:118).foregroundStyle(.white)
        .background(LinearGradient(colors:[Palette.ink,Color(red:0.08,green:0.31,blue:0.34)],startPoint:.leading,endPoint:.trailing))
    }
}

struct Console: View {
    @ObservedObject var m: Model
    @State private var setup = false
    @State private var copied = false
    @State private var editsPronunciations = false
    @State private var editsVoices = false
    @State private var editsShortcuts = false
    @State private var connectsClaudeCode = false
    @State private var connectsClaudeDesktop = false

    var body: some View {
        VStack(spacing:0) {
            Header(m:m)
            VStack(alignment:.leading, spacing:18) {
                HStack {
                    Label("Yanıt biçimi", systemImage:"bubble.left.and.text.bubble.right").font(.headline)
                    Spacer()
                    if m.mute == nil {
                        Menu {
                            ForEach(Mute.choices,id:\.self) { minutes in
                                Button { m.mute(minutes:minutes) } label:{ Text(verbatim:Model.length(minutes)) }
                            }
                        } label: { Label("Sustur",systemImage:"speaker.slash") }.fixedSize()
                            .help("Yanıtlar bu süre boyunca kendiliğinden okunmaz.")
                    } else {
                        Button("Susturmayı kaldır",systemImage:"speaker.wave.2",action:m.unmute)
                    }
                    Button(m.panelOpen ? "Paneli gizle" : "Paneli aç",action:m.togglePanel)
                        .buttonStyle(.borderedProminent).tint(Palette.green)
                }
                choices
                speechSettings
                reply
                HStack {
                    Toggle("Skydive açılınca paneli göster",isOn:$m.autoShow).toggleStyle(.switch).controlSize(.small)
                    Spacer()
                    Button("Kurulum",systemImage:"questionmark.circle") { setup = true }
                }
                HStack {
                    Toggle("Her yerde \(m.shortcut(for:.pause).title) ile duraklat",isOn:$m.shortcut).toggleStyle(.switch).controlSize(.small)
                        .help("Aynı tuş devam ettirir, okuma bitmişse yeniden okur. Okuma sürerken \(m.shortcut(for:.previous).title) önceki, \(m.shortcut(for:.next).title) sonraki cümleye geçer.")
                    Spacer()
                    Button("Kısayollar…",systemImage:"keyboard") { editsShortcuts = true }
                }
                .sheet(isPresented:$editsShortcuts) { ShortcutsSheet(m:m) }
                HStack {
                    Text("Claude yanıtları")
                    Spacer()
                    Button { connectsClaudeCode = true } label: { connection("Claude Code…",isOn:m.readsClaudeCode) }
                    Button { connectsClaudeDesktop = true } label: { connection("Claude Desktop…",isOn:m.readsClaudeDesktop) }
                        .sheet(isPresented:$connectsClaudeDesktop) { ClaudeDesktopSheet(m:m) }
                }
                .sheet(isPresented:$connectsClaudeCode) { ClaudeCodeSheet(m:m) }
                HStack {
                    Toggle("Oturum açılınca SenseDive’ı başlat",isOn:Binding(get:{ m.loginItem != .off },set:{ m.openAtLogin($0) })).toggleStyle(.switch).controlSize(.small)
                    Spacer()
                    if m.loginItem == .needsApproval {
                        Button("Sistem Ayarları’nda onayla",action:LoginItem.openSystemSettings).controlSize(.small)
                    }
                }
                outputNote.font(.callout)
            }.padding(.horizontal,22).padding(.vertical,18)
        }.frame(width:516).background(Color(nsColor:.windowBackgroundColor))
        .sheet(isPresented:$setup) {
            VStack(alignment:.leading,spacing:16) {
                Text("Skydive ile kullan").font(.title2.bold())
                Text("1. ChatGPT uygulamasında Skydive ayarlarını aç, Custom instructions yanındaki Edit’e bas ve bu metni sona bir kez ekle. ChatGPT’nin genel özel talimatları Skydive için geçerli olmayabilir.")
                Text(Model.instructions).font(.callout).lineSpacing(3).textSelection(.enabled)
                    .padding(12).background { RoundedRectangle(cornerRadius:10).fill(Color(nsColor: .controlBackgroundColor)) }
                Button(copied ? "Talimat kopyalandı" : "Talimatı kopyala") {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(Model.instructions, forType:.string)
                }
                Text("2. Skydive’a “Özel talimatlarımda SenseDive hakkında ne yazıyor?” diye sor. Bilmiyorsa metin yanlış yerdedir.")
                Text("3. Panel açıkken Skydive’a yazılı bir soru sor. SenseDive yalnızca kendi Yanıt alanına gönderilen metni okur. Skydive bazen talimatı atlayabilir.")
                Text("4. Otomatik aktarımı durdurmak için paneli gizle. Kaldırmak için özel talimatı da sil.").foregroundStyle(.secondary)
                Divider()
                SkydiveCheck(m:m)
                HStack { Spacer(); Button("Tamam") { setup = false; copied = false }.keyboardShortcut(.defaultAction) }
            }.padding(24).frame(width:465)
        }
    }
    /// The switch is in the window that the button opens.
    @ViewBuilder private func connection(_ title: LocalizedStringKey, isOn: Bool) -> some View {
        if isOn { Label(title,systemImage:"checkmark").accessibilityValue("Açık") } else { Text(title) }
    }
    @ViewBuilder private var outputNote: some View {
        switch m.output {
        case .headphones:
            Label("Ses kulaklıktan çıkıyor.",systemImage:"headphones").foregroundStyle(.secondary)
        case .speakers:
            Label("Ses hoparlörden çıkıyor. Skydive’ın mikrofonu açıksa kulaklık tak.",systemImage:"speaker.wave.2")
                .foregroundStyle(m.mode.speaks ? Color.orange : Color.secondary)
        case .unknown:
            Label("Mac’te seslendirilir. Mikrofon açıksa kulaklık kullan.",systemImage:"headphones").foregroundStyle(.secondary)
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
    private var choices: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                ForEach(ReplyMode.allCases, id:\.self) { mode in
                    let selected = m.mode == mode
                    Button { m.changeMode(mode) } label:{
                        HStack(spacing:7) {
                            Image(systemName: mode == .audio ? "speaker.wave.2" : mode == .text ? "text.alignleft" : "captions.bubble")
                            Text(title(mode))
                        }.font(.system(size:14,weight:.semibold))
                        .frame(maxWidth:.infinity,minHeight:43)
                        .foregroundStyle(selected ? Palette.green : Color.primary)
                        .background(selected ? Palette.green.opacity(0.11) : Color.primary.opacity(0.025),in:RoundedRectangle(cornerRadius:11))
                        .overlay(RoundedRectangle(cornerRadius:11).stroke(selected ? Palette.green : .secondary.opacity(0.28),lineWidth:selected ? 1.5:1))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Text(m.mode == .audio ? "SenseDive yanıtı gizler. Skydive’ın kendi yazısı görünebilir." :
                    m.mode == .text ? "Gelen yanıt gösterilir. Otomatik ses kapalı." :
                    "SenseDive’a gelen yanıt gösterilir ve otomatik okunur.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
    private var speechSettings: some View {
        VStack(alignment:.leading,spacing:13) {
            HStack(spacing:10) {
                Image(systemName:"waveform.circle.fill").font(.title2).foregroundStyle(Palette.green)
                Picker("Ana dil",selection:$m.language) {
                    ForEach(ReadingLanguage.allCases) { Text(m.name($0)).tag($0) }
                }.labelsHidden().fixedSize().help("Ana dil")
                if m.voice(in:m.language) == nil {
                    Text("Bu dil için ses bulunamadı").lineLimit(1)
                } else {
                    VoicePicker(m:m,language:m.language).frame(maxWidth:190)
                }
                Spacer()
                Button(action: { if m.speaking { m.stop() } else { m.demo() } }) {
                    Label(m.speaking ? "Durdur" : "Sesi dene", systemImage: m.speaking ? "stop.fill" : "play.fill")
                }
            }
            HStack(spacing:10) {
                Image(systemName:"speedometer").foregroundStyle(.secondary).help("Okuma hızı").accessibilityHidden(true)
                Slider(value:$m.rate,in:0.75...1.4,step:0.05).tint(Palette.green).accessibilityLabel("Okuma hızı").help("Okuma hızı")
                Text(String(format:"%.2f×",m.rate)).monospacedDigit().frame(width:44)
                Image(systemName:"speaker.wave.2").foregroundStyle(.secondary).help("Ses düzeyi").accessibilityHidden(true)
                Slider(value:$m.volume,in:0.1...1,step:0.1).tint(Palette.green).accessibilityLabel("Ses düzeyi")
                    .help("Mac’in ses düzeyine göre. Sonraki okumada geçerli olur.")
                Text(m.volume,format:.percent.precision(.fractionLength(0))).monospacedDigit().frame(width:44)
                Button("Telaffuz…") { editsPronunciations = true }.fixedSize()
            }
            HStack {
                Toggle("Başka dildeki yanıtları o dilin sesiyle oku",isOn:$m.readsOtherLanguages).toggleStyle(.switch).controlSize(.small)
                Spacer()
                Button("Diller…") { editsVoices = true }
            }
        }
        .padding(15).background { RoundedRectangle(cornerRadius:14).fill(Color(nsColor: .controlBackgroundColor)) }
        .sheet(isPresented:$editsPronunciations) { PronunciationSheet(m:m) }
        // A second sheet on the same view would replace the first one.
        .background { Color.clear.sheet(isPresented:$editsVoices) { VoicesSheet(m:m) } }
    }
    private var reply: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(m.showsEarlier ? "Önceki yanıt" : "Son yanıt").font(.headline)
                if m.session.count > 0 {
                    Text(verbatim: "\(m.session.count)").font(.caption.monospacedDigit()).padding(.horizontal,6).padding(.vertical,2)
                    .background(.secondary.opacity(0.12),in:Capsule())
                }
                if let name = m.session.current?.source.name {
                    Text(verbatim: name).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if m.canContinue {
                    Button("Devam et",systemImage:"play.fill",action:m.continueReading).controlSize(.small)
                        .help("Kaldığı cümleden devam et")
                }
                Text(m.status).font(.callout).foregroundStyle(m.alert ? Color.orange : Palette.green)
            }
            Group {
                if let text = m.session.visibleText {
                    AnswerText(text:text,sentence:m.sentence,size:m.textSize,read:m.read(from:))
                        .help("Bir cümleden başlatmak için sağ tıkla ve “Buradan oku”yu seç.")
                } else {
                    Text(m.session.last == nil ?
                        "Skydive, SenseDive panelindeki Yanıt alanına yazıp Return’e bastığında yanıt burada görünür." : "Yanıt gizli.")
                        .font(.system(size:14)).lineSpacing(3).foregroundStyle(.secondary)
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                }
            }.frame(height:63)
            HStack(spacing:10) {
                Text(m.tally).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { m.textSize -= 1 } label:{ Image(systemName:"textformat.size.smaller") }
                    .disabled(m.textSize <= Model.textSizes.lowerBound).accessibilityLabel("Yazıyı küçült").help("Yazıyı küçült")
                Button { m.textSize += 1 } label:{ Image(systemName:"textformat.size.larger") }
                    .disabled(m.textSize >= Model.textSizes.upperBound).accessibilityLabel("Yazıyı büyüt").help("Yazıyı büyüt")
            }.buttonStyle(.borderless)
            HStack {
                Button(action:m.repeatLast) {
                    if m.session.waiting.isEmpty {
                        Label(m.showsEarlier ? "Öncekini oku" : "Tekrar oku",systemImage:"arrow.counterclockwise")
                    } else {
                        Label("Bekleyeni oku",systemImage:"play")
                    }
                }.disabled(m.session.waiting.isEmpty && m.session.last?.narration.isEmpty != false)
                if !m.mode.showsBody && m.session.last != nil {
                    Button(m.session.revealed ? "Gizle":"Metni göster",action:m.toggleBody)
                }
                Spacer()
                if m.session.answers.count + m.session.waiting.count > 1 {
                    Menu {
                        Picker("Son yanıtlar",selection:Binding(get:{ m.session.currentID ?? 0 },set:{ m.recall($0) })) {
                            ForEach((m.session.answers + m.session.waiting).reversed()) { answer in Text(verbatim:m.title(answer)).tag(answer.id) }
                        }.pickerStyle(.inline).labelsHidden()
                    } label: { Label("Son yanıtlar",systemImage:"clock") }.fixedSize()
                }
                Button(action:m.clear) { Label("Temizle",systemImage:"trash") }.disabled(m.session.last == nil && m.session.waiting.isEmpty)
            }
        }.padding(15).background { RoundedRectangle(cornerRadius:14).fill(Color(nsColor: .controlBackgroundColor)) }
    }
}
