import AppKit
import SwiftUI
import SenseDiveCore

// The editor owns its text storage even while inactive. Return and the
// accessibility confirm action share one commit path.
@MainActor
final class AnswerField: NSTextView {
    var commit: (String) -> Void = { _ in }
    var stopAudio: () -> Void = {}
    var editing: (Bool) -> Void = { _ in }
    var submitted: () -> Void = {}
    private var age = DraftAge()
    /// When the text of the current submission began to arrive.
    private(set) var submissionStart = ContinuousClock.now

    func configure() {
        identifier = NSUserInterfaceItemIdentifier("SenseDiveAnswer")
        // Skydive looks for this name, so it is never translated.
        setAccessibilityLabel("Yanıt")
        setAccessibilityHelp(String(localized: "Yanıtı buraya yazın, Return ile gönderin."))
        isRichText = false
        importsGraphics = false
        isEditable = true
        isSelectable = true
        drawsBackground = false
        focusRingType = .none
        allowsUndo = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        // Nothing may add to or rewrite an answer while it is being typed.
        inlinePredictionType = .no
        writingToolsBehavior = .none
        isAutomaticTextCompletionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        smartInsertDeleteEnabled = false
        font = .systemFont(ofSize: 15)
        textColor = .labelColor
        textContainerInset = NSSize(width:0, height:4)
        isHorizontallyResizable = false
        isVerticallyResizable = true
        autoresizingMask = [.width]
        minSize = NSSize(width: 0, height: 26)
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainer?.widthTracksTextView = true
        textContainer?.containerSize.height = .greatestFiniteMagnitude
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard !selectStaleDraft() else { return }
        super.mouseDown(with: event)
    }
    /// Selects an abandoned draft so the next answer replaces it instead of joining it.
    /// Nothing is deleted until someone types.
    @discardableResult func selectStaleDraft() -> Bool {
        guard !string.isEmpty, age.isStale() else { return false }
        selectAll(nil)
        return true
    }
    override func didChangeText() {
        super.didChangeText()
        if string.isEmpty { age.cleared() } else { age.edited() }
        editing(!string.isEmpty)
    }
    /// Accessibility clients insert Return as text instead of pressing the key.
    override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
        guard let replacementString, replacementString.isLoneReturn else {
            return super.shouldChangeText(in: range, replacementString: replacementString)
        }
        // Submitting clears the field, so let the caller finish its edit first.
        DispatchQueue.main.async { [weak self] in self?.submit() }
        return false
    }
    override func insertNewline(_ sender:Any?) { submit() }
    override func insertNewlineIgnoringFieldEditor(_ sender:Any?) { submit() }
    override func cancelOperation(_ sender:Any?) { reset(); stopAudio() }
    override func accessibilityPerformConfirm() -> Bool { submit(); return true }

    func focus() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(self)
    }
    func submit() {
        let content = string
        submissionStart = age.started ?? .now
        reset()
        guard !content.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        // The insertion point stays, so an answer typed without another click still lands here.
        commit(content)
        submitted()
    }
    func reset() {
        string = ""
        age.cleared()
        editing(false)
        setSelectedRange(NSRange(location:0,length:0))
        scrollRangeToVisible(NSRange(location:0,length:0))
    }
}

private struct FieldView: NSViewRepresentable {
    let field: AnswerField
    func makeNSView(context: Context) -> NSScrollView {
        let viewport = NSScrollView()
        viewport.drawsBackground = false
        viewport.borderType = .noBorder
        viewport.documentView = field
        viewport.setContentCompressionResistancePriority(.defaultLow, for:.horizontal)
        return viewport
    }
    func updateNSView(_ view: NSScrollView, context: Context) {}
}

struct ReceiverView: View {
    @ObservedObject var model: Model
    let field: AnswerField
    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: "waveform").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.green)
                Text(verbatim: "SenseDive").font(.system(size: 15,weight: .bold))
                Circle().fill(model.alert ? Color.orange : Palette.green).frame(width: 6,height: 6)
                Text(model.hasDraft ? String(localized: "Return ile gönder") : model.status).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if model.audible {
                    Button(action: model.previousSentence) { Image(systemName: "backward.end.fill").foregroundStyle(Palette.green) }
                        .accessibilityLabel("Önceki cümle").help("Önceki cümle")
                    Button(action: model.toggleSpeech) {
                        Image(systemName: model.paused ? "play.circle.fill" : "pause.circle.fill").foregroundStyle(Palette.green).font(.title3)
                    }.accessibilityLabel(model.paused ? "Devam et" : "Duraklat").help(model.paused ? "Devam et" : "Duraklat")
                    Button(action: model.nextSentence) { Image(systemName: "forward.end.fill").foregroundStyle(Palette.green) }
                        .accessibilityLabel("Sonraki cümle").help("Sonraki cümle")
                }
                if model.canContinue {
                    Button(action: { model.continueReading() }) {
                        Image(systemName: "play.circle.fill").foregroundStyle(Palette.green).font(.title3)
                    }.accessibilityLabel("Kaldığı cümleden devam et").help("Kaldığı cümleden devam et")
                }
                if model.speaking {
                    Button(action: model.stop) { Image(systemName: "stop.circle.fill").foregroundStyle(Color.orange).font(.title3) }
                        .accessibilityLabel("Sesi durdur").help("Sesi durdur")
                }
                Button(action: model.settings) {
                    Image(systemName: "slider.horizontal.3").frame(width: 22,height: 22)
                }.accessibilityLabel("SenseDive ayarları").help("SenseDive ayarları")
                Button(action: model.togglePanel) {
                    Image(systemName: "xmark").frame(width: 20,height: 22)
                }.accessibilityLabel("Paneli gizle").help("Paneli gizle ve sesi durdur")
            }.buttonStyle(.plain)
            HStack(spacing: 8) {
                Button(action: field.focus) { Text(verbatim: "Yanıt") }.buttonStyle(.plain).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.green).accessibilityHidden(true)
                Divider().frame(height: 17)
                FieldView(field: field).frame(maxWidth: .infinity).frame(height: 26)
                Button(action: { field.submit() }) {
                    Image(systemName: "return").font(.system(size: 14, weight:.semibold)).frame(width: 28,height: 25)
                }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Yanıtı gönder").help("Yanıtı gönder")
            }
            .padding(.leading, 11).padding(.trailing, 5).frame(height: 37)
            .background(.background, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9)
                .stroke(model.fieldFocused ? Palette.green : Color.primary.opacity(0.14)))
            if let body = model.panelText {
                Button { model.open(.answers) } label: {
                    Text(model.showsEarlier ? String(localized: "Önceki: \(body)") : body).font(.system(size: model.textSize - 2)).lineLimit(1).frame(maxWidth: .infinity,alignment: .leading)
                }.buttonStyle(.plain).help("Son yanıtı aç").frame(height: model.captionHeight)
            } else {
                Text(model.session.last != nil ? "Yanıt gizli" :
                        model.running ? "Skydive açık · Göndermek için Return" : "Göndermek için Return")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .font(.system(size: 12)).foregroundStyle(.secondary).frame(height: model.captionHeight)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(width: 404)
        .background(Color(nsColor:.windowBackgroundColor), in: RoundedRectangle(cornerRadius:18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.green.opacity(0.4)))
    }
}

@MainActor
final class ReceiverPanel: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func becomeKey() {
        super.becomeKey()
        makeFirstResponder(input)
        input.selectStaleDraft()
        focusChanged(true)
    }
    override func resignKey() {
        super.resignKey()
        focusChanged(false)
    }
    private var focusChanged: (Bool) -> Void = { _ in }
    /// Reports key presses and clicks before the panel handles them.
    var used: (NSEvent.EventType) -> Void = { _ in }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown || event.type == .leftMouseDown { used(event.type) }
        super.sendEvent(event)
    }
    let input = AnswerField(frame: NSRect(x:0,y:0,width:300,height:26))
    private var host: NSHostingView<ReceiverView>!
    private var located = false
    private var savedOrigin: () -> NSPoint? = { nil }
    private var saveOrigin: (NSPoint) -> Void = { _ in }
    init(model: Model) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 404, height: 92),
                   styleMask: [.borderless], backing: .buffered, defer: false)
        title = "SenseDive"
        setAccessibilityLabel("SenseDive")
        level = .floating
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        input.configure()
        input.commit = { [weak self, weak model] raw in
            model?.submit(raw, from: .panel, startedAt: self?.input.submissionStart ?? .now)
        }
        input.editing = { [weak model] value in model?.hasDraft = value }
        input.stopAudio = { [weak model] in model?.stop() }
        focusChanged = { [weak model] value in model?.fieldFocused = value }
        host = NSHostingView(rootView: ReceiverView(model: model, field: input))
        host.sizingOptions = []
        contentView = host
        initialFirstResponder = input
        // Keep the input target at a stable position even when a caption appears.
        host.frame = NSRect(x: 0, y: 0, width: 404, height: Self.height(model))
        setContentSize(host.frame.size)
        savedOrigin = { [weak model] in model?.panelOrigin }
        saveOrigin = { [weak model] in model?.panelOrigin = $0 }
        model.textSizeChanged = { [weak self, weak model] in
            guard let self, let model else { return }
            // The answer field is at the top, so it stays where it is.
            var next = self.frame
            next.size.height = Self.height(model)
            next.origin.y = self.frame.maxY - next.height
            self.setFrame(next, display: true)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSWindow.didMoveNotification, object: self)
    }
    private static func height(_ model: Model) -> Double { 108 + model.captionHeight }
    @objc private func moved() {
        // Before the panel is shown it has no place that anyone chose.
        if located { saveOrigin(frame.origin) }
    }
    /// At least half of the panel can be reached, so a display that is gone does not hide it.
    private func isReachable(at origin: NSPoint) -> Bool {
        let center = NSPoint(x: origin.x + frame.width / 2, y: origin.y + frame.height / 2)
        return NSScreen.screens.contains { $0.visibleFrame.contains(center) }
    }
    func present() {
        if !located, let saved = savedOrigin(), isReachable(at: saved) {
            setFrameOrigin(saved)
            located = true
        }
        if !located || !isReachable(at: frame.origin) {
            if let area = NSScreen.main?.visibleFrame {
                setFrameOrigin(NSPoint(x:area.minX + 28, y:area.minY + 70))
                located = true
            }
        }
        orderFrontRegardless()
    }
    func hide() {
        input.reset()
        orderOut(nil)
    }
}
