import AppKit
import SenseDiveCore
import SwiftUI

enum Palette {
    static let green = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 0.38, green: 0.86, blue: 0.73, alpha: 1)
        }
        return NSColor(srgbRed: 0.02, green: 0.42, blue: 0.37, alpha: 1)
    })
    static let ink = Color(red: 0.05, green: 0.19, blue: 0.22)
    static let sea = Color(red: 0.08, green: 0.31, blue: 0.34)
    static let mint = Color(red: 0.58, green: 0.94, blue: 0.79)
}

/// The parts of the settings window.
enum Page: CaseIterable, Identifiable {
    case answers, voice, assistant, connections, general
    var id: Self { self }
    var title: LocalizedStringKey {
        switch self {
        case .answers: "Yanıtlar"
        case .voice: "Ses"
        case .assistant: "Claude paneli"
        case .connections: "Bağlantılar"
        case .general: "Genel"
        }
    }
    var symbol: String {
        switch self {
        case .answers: "text.bubble"
        case .voice: "waveform"
        case .assistant: "sparkle.magnifyingglass"
        case .connections: "point.3.connected.trianglepath.dotted"
        case .general: "gearshape"
        }
    }
}

struct Console: View {
    /// The setup is a sheet, and one that is taller than its window loses its title and buttons.
    static let size = NSSize(width: 800, height: 680), smallest = NSSize(width: 740, height: 620)
    @ObservedObject var m: Model

    var body: some View {
        NavigationSplitView {
            Sidebar(m: m).toolbar(removing: .sidebarToggle).frame(minWidth: 204).navigationSplitViewColumnWidth(min: 204, ideal: 204, max: 260)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                Text(m.page.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 22).padding(.bottom, m.page == .answers ? 14 : 0)
                switch m.page {
                case .answers: AnswersPage(m: m)
                case .voice: VoicePage(m: m)
                case .assistant: AssistantPage(m: m, assistant: m.assistant)
                case .connections: ConnectionsPage(m: m)
                case .general: GeneralPage(m: m)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .tint(Palette.green)
        .frame(minWidth: Self.smallest.width, minHeight: Self.smallest.height)
        .ignoresSafeArea()
        .sheet(isPresented: $m.showsSetup, onDismiss: m.setupClosed) { SetupSheet(m: m) }
        .onAppear { m.showsSetup = m.needsSetup }
    }
}

private struct Sidebar: View {
    @ObservedObject var m: Model
    var body: some View {
        List(selection: Binding<Page?> { m.page } set: { m.page = $0 ?? m.page }) {
            ForEach(Page.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
        }
        .safeAreaInset(edge: .top, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.mint).frame(width: 34, height: 34)
                    .background(LinearGradient(colors: [Palette.ink, Palette.sea], startPoint: .bottomLeading, endPoint: .topTrailing), in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: "SenseDive").font(.system(size: 15, weight: .bold, design: .rounded)).fixedSize()
                    if m.usesSkydive {
                        HStack(spacing: 5) {
                            Circle().fill(m.running ? Palette.green : Color.secondary.opacity(0.5)).frame(width: 6, height: 6)
                            Text(m.running ? "Skydive açık" : "Skydive kapalı")
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 16).padding(.top, 6)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if m.mute == nil {
                    Menu {
                        ForEach(Mute.choices, id: \.self) { minutes in
                            Button { m.mute(minutes: minutes) } label: { Text(verbatim: Model.length(minutes)) }
                        }
                    } label: { Label("Sustur", systemImage: "speaker.slash") }
                        .help("Yanıtlar bu süre boyunca kendiliğinden okunmaz.")
                } else {
                    Button(action: m.unmute) { Label("Susturmayı kaldır", systemImage: "speaker.wave.2") }
                }
                Button(action: m.togglePanel) {
                    Label(m.panelOpen ? "Paneli gizle" : "Paneli aç", systemImage: m.panelOpen ? "rectangle.slash" : "rectangle")
                }
            }.buttonSizing(.flexible).controlSize(.large).padding(14)
        }
    }
}

/// A title with one line about it, for a switch or checkbox.
struct Explained: View {
    let title: LocalizedStringKey
    let about: LocalizedStringKey
    init(_ title: LocalizedStringKey, _ about: LocalizedStringKey) { (self.title, self.about) = (title, about) }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(about).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
