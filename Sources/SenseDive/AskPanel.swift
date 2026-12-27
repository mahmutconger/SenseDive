import AppKit
import SenseDiveCore
import SwiftUI

/// Takes typing without bringing SenseDive to the front, so the app in use stays there.
@MainActor
final class AskPanel: NSPanel {
    private static let width = 480.0
    override var canBecomeKey: Bool { true }

    init(model: Model, close: @escaping () -> Void) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Skydive looks for the name of the app, so this window has another one.
        title = String(localized: "Claude’a sor")
        level = .floating
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        let host = NSHostingView(rootView: AskView(m: model, assistant: model.assistant, listener: model.listener, steps: model.steps, close: close, resized: { [weak self] in self?.fit($0) }))
        host.sizingOptions = []
        contentView = host
    }
    /// The question stays where it is, and the answer opens below it.
    private func fit(_ height: Double) {
        guard height > 0, abs(height - frame.height) > 0.5 else { return }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: Self.width, height: height), display: true)
    }
    func present() {
        if !isVisible, let area = NSScreen.main?.visibleFrame {
            setFrameOrigin(NSPoint(x: area.midX - Self.width / 2, y: area.maxY - area.height * 0.2 - frame.height))
        }
        makeKeyAndOrderFront(nil)
    }
    /// The keys stay with the app that the user is typing in.
    func reveal() { if !isVisible { orderFrontRegardless() } }
}

struct AskView: View {
    @ObservedObject var m: Model
    @ObservedObject var assistant: Assistant
    @ObservedObject var listener: Listener
    @ObservedObject var steps: WindowSteps
    let close: () -> Void
    let resized: (Double) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "sparkle.magnifyingglass").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.green)
                    .accessibilityHidden(true)
                TextField("Claude’a sor", text: $assistant.draft, prompt: Text("Claude’a sor…"), axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 16)).lineLimit(1...5)
                    .focused($focused).onSubmit(submit)
                if m.canListen {
                    Button { listener.isOn ? m.finishListening() : m.listen() } label: {
                        Image(systemName: listener.isOn ? "mic.fill" : "mic").foregroundStyle(listener.state == .listening ? Color.red : Color.secondary).font(.title3)
                    }.accessibilityLabel(listener.isOn ? "Dinlemeyi bitir ve sor" : "Konuşarak sor").help(listener.isOn ? "Dinlemeyi bitir ve sor" : "Konuşarak sor")
                }
                if assistant.isAnswering || m.speaking {
                    Button(action: stop) { Image(systemName: "stop.circle.fill").foregroundStyle(Color.orange).font(.title3) }
                        .accessibilityLabel("Durdur").help("Durdur")
                }
                Button(action: close) { Image(systemName: "xmark").frame(width: 20, height: 22) }
                    .accessibilityLabel("Kapat").help("Kapat")
            }.buttonStyle(.plain)
            if let question = assistant.question {
                Divider()
                Text(question).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                if let note = m.windowNote { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                if let answer = m.askedAnswer {
                    if m.mode.showsBody || (m.session.currentID == answer.id && m.session.revealed) {
                        AnswerText(text: answer.reply.original, sentence: m.session.currentID == answer.id ? m.sentence : nil,
                                   size: m.textSize, read: { if m.session.currentID == answer.id { m.read(from: $0) } }).frame(height: 150)
                    } else {
                        Text("Yanıt gizli.").foregroundStyle(.secondary)
                    }
                }
            }
            if let request = steps.request { StepView(request: request) { steps.decide($0, on: request) }.id(request.id) }
            if m.readsWindow, let app = m.frontApp { window(of: app) }
            HStack(spacing: 6) {
                Text(status).foregroundStyle(problem == nil || listener.isOn || m.commandNote != nil ? Color.secondary : Color.orange).lineLimit(1)
                if !assistant.hasKey { Button("Anahtar ekle…") { m.open(.assistant) }.controlSize(.small) }
                Spacer()
                if assistant.hasConversation {
                    Button("Yeni konu", action: assistant.forget).controlSize(.small)
                        .help("Claude önceki soruları unutur.")
                }
                Text("\(assistant.model.name) · bu ay \(Assistant.dollars(assistant.spending.total()))").foregroundStyle(.secondary).lineLimit(1)
                    .help("Tahminidir. Kesin tutar Claude Console’dadır.")
            }.font(.caption)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(width: 480).fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.green.opacity(0.4)))
        .onGeometryChange(for: Double.self, of: { Double($0.size.height) }, action: resized)
        .frame(maxHeight: .infinity, alignment: .top)
        .onExitCommand { if listener.isOn { m.cancelListening() } else if assistant.isAnswering || m.speaking { stop() } else { close() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) {
            if $0.object is AskPanel { focused = true }
        }
    }
    @ViewBuilder private func window(of app: NSRunningApplication) -> some View {
        let name = app.localizedName ?? ""
        Group {
            if !m.canReadWindow {
                Text("Öndeki pencere okunamıyor, Erişilebilirlik izni kapalı").foregroundStyle(Color.orange)
            } else if !FrontWindow.canRead(app) {
                Text("\(name) penceresi gönderilmez").foregroundStyle(.secondary)
            } else {
                Toggle("\(name) penceresini de gönder", isOn: $m.sendsWindow).toggleStyle(.checkbox).controlSize(.small)
            }
        }.font(.caption).lineLimit(1)
    }
    private var problem: String? { listener.problem ?? assistant.problem }
    private var status: String {
        switch listener.state {
        case .off: break
        case .starting: return String(localized: "Mikrofon açılıyor…")
        case .listening: return String(localized: "Dinliyor…")
        case .finishing: return String(localized: "Yazıya dökülüyor…")
        }
        if let note = m.commandNote { return note }
        if let problem { return problem }
        if !assistant.hasKey { return String(localized: "API anahtarı gerekiyor") }
        if steps.request != nil { return String(localized: "Onayını bekliyor") }
        if m.speaking { return m.status }
        if assistant.isAnswering { return String(localized: "Claude yanıtlıyor…") }
        guard assistant.question == nil else { return m.status }
        return m.canListen ? String(localized: "Yaz ya da \(m.shortcut(for: .ask).title) basılıyken konuş")
            : String(localized: "Sormak için Return, kapatmak için Esc")
    }
    private func submit() {
        if listener.isOn { return m.finishListening() }
        listener.problem = nil
        m.ask()
    }
    private func stop() {
        assistant.stop()
        m.stop()
    }
}
