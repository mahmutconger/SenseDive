import AppKit
import AVFoundation
import SwiftUI
import SenseDiveCore
import Combine
import CoreAudio

@MainActor
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let check = CommandLine.arguments.contains("--verify")
    private var m: Model!
    private var receiver: ReceiverPanel!
    private var askPanel: AskPanel!
    private var window: NSWindow!
    private var item: NSStatusItem?
    private var poll: Timer?
    private var running: Set<pid_t> = []
    /// The app that was in front before SenseDive. Only used to return to it.
    private var previous: NSRunningApplication? { didSet { m?.frontApp = previous } }
    private var handBack: Task<Void, Never>?
    private var hotKey: HotKey?
    private var askKey: HotKey?
    /// Runs while it is not clear yet whether the shortcut is held down.
    private var askHold: Task<Void, Never>?
    /// The panel was in use when its shortcut was pressed, so a short press closes it.
    private var closesAskPanel = false
    /// Only registered while an answer is read, so other apps keep these keys otherwise.
    private var skipKeys: [HotKey] = []
    private var skipWatch: AnyCancellable?
    /// The open connections, by the path of their socket.
    private var inboxes: [String: LocalInbox] = [:]
    /// Why nobody can listen now. Agents go on working then, but nothing may be read aloud.
    private var away: Set<String> = []
    /// The panel was open when the whole app was hidden, so it returns with the app.
    private var panelHiddenWithApp = false
    private var outputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private var outputWatch: AudioObjectPropertyListenerBlock?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let atLogin = LoginItem.startedThisLaunch
        let meter = check ? Meter() : nil
        let model = Model(verification: meter)
        m = model
        receiver = ReceiverPanel(model: model)
        model.eraseDraft = { [weak self] in self?.receiver.input.reset() }
        model.settings = { [weak self] in self?.showSettings() }
        model.togglePanel = { [weak self] in self?.togglePanel() }
        if let meter { verify(meter); return }
        askPanel = AskPanel(model: model) { [weak self] in self?.closeAskPanel() }
        model.showAskPanel = { [weak self] in self?.askPanel.reveal() }
        // The panel exists now, so the app can take its Dock icon and menus.
        NSApp.setActivationPolicy(.regular)
        let content = NSHostingView(rootView: Console(m:model))
        // The split view resets the window's own minimum, so it has to come from the frame in Console.
        content.sizingOptions = .minSize
        window = NSWindow(contentRect: NSRect(origin:.zero, size:Console.size),
                          styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                          backing:.buffered,defer:false)
        window.title = String(localized: "SenseDive • Ayarlar")
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentView = content
        window.center()
        menus()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didWakeNotification] {
            nc.addObserver(self, selector:#selector(updateSky),name:name,object:nil)
        }
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { previous = front }
        nc.addObserver(self, selector:#selector(appActivated),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        receiver.input.submitted = { [weak self] in self?.scheduleHandBack() }
        receiver.used = { [weak self] type in
            guard let self, self.handBack != nil else { return }
            // A click means someone is using the panel. A key may be a second Return.
            if type == .keyDown { self.scheduleHandBack() } else { self.cancelHandBack() }
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            nc.addObserver(self, selector:#selector(clear), name:name, object:nil)
        }
        NotificationCenter.default.addObserver(self, selector:#selector(appHidden),name:NSApplication.didHideNotification,object:nil)
        NotificationCenter.default.addObserver(self, selector:#selector(appShown),name:NSApplication.didUnhideNotification,object:nil)
        DistributedNotificationCenter.default().addObserver(self, selector:#selector(clear),name: Notification.Name("com.apple.screenIsLocked"),object:nil)
        watchPresence()
        model.claudeCodeChanged = { [weak self] in self?.updateInboxes() }
        model.claudeDesktopChanged = { [weak self] in self?.updateInboxes() }
        updateInboxes()
        // A voice downloaded in System Settings appears without a restart.
        // macOS posts this while it still holds the voice list. With a queue it would wait for the main
        // thread, and the main thread may be waiting for that list.
        NotificationCenter.default.addObserver(forName:AVSpeechSynthesizer.availableVoicesDidChangeNotification,object:nil,queue:nil) { [weak self] _ in
            Task { @MainActor in self?.m.voicesChanged() }
        }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.m.outputChanged() }
        }
        outputWatch = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &outputAddress, .main, block)
        hotKey = HotKey(1, model.shortcut(for: .pause)) { [weak self] in self?.m.toggleSpeech() }
        askKey = HotKey(4, model.shortcut(for: .ask), released: { [weak self] in self?.askKeyReleased() }) { [weak self] in self?.askKeyPressed() }
        skipKeys = [
            HotKey(2, model.shortcut(for: .previous)) { [weak self] in self?.m.previousSentence() },
            HotKey(3, model.shortcut(for: .next)) { [weak self] in self?.m.nextSentence() }]
        skipWatch = model.$audible.removeDuplicates().sink { [weak self] in self?.updateSkipKeys(reading: $0) }
        model.isFree = HotKey.isFree
        model.shortcutChanged = { [weak self] in self?.updateShortcut() }
        updateShortcut()
        model.refreshLoginItem()
        updateSky()
        // A helper may have launched the app before NSWorkspace sent notifications.
        poll = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateSky()
                self?.m.refreshWindowAccess()
            }
        }
        poll?.tolerance = 0.5
        // At login the app waits in the menu bar. The panel comes when Skydive opens.
        guard !atLogin else { return }
        showSettings()
        if model.autoShow { present() }
    }
    /// The login setting may have changed in System Settings meanwhile.
    func applicationDidBecomeActive(_ notification: Notification) {
        guard !check else { return }
        m?.refreshLoginItem()
        m?.refreshWindowAccess()
    }

    /// Accepts answers only while the screen is on, unlocked and shows this account.
    private func watchPresence() {
        let screen = CGSessionCopyCurrentDictionary() as? [String: Any]
        if screen?["CGSSessionScreenIsLocked"] as? Bool == true { away.insert("lock") }
        let workspace = NSWorkspace.shared.notificationCenter, system = DistributedNotificationCenter.default()
        let changes: [(NotificationCenter, Notification.Name, String, Bool)] = [
            (system, Notification.Name("com.apple.screenIsLocked"), "lock", true),
            (system, Notification.Name("com.apple.screenIsUnlocked"), "lock", false),
            (workspace, NSWorkspace.screensDidSleepNotification, "display", true),
            (workspace, NSWorkspace.screensDidWakeNotification, "display", false),
            (workspace, NSWorkspace.sessionDidResignActiveNotification, "account", true),
            (workspace, NSWorkspace.sessionDidBecomeActiveNotification, "account", false)]
        for (center, name, reason, leaves) in changes {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if leaves { self.away.insert(reason) } else { self.away.remove(reason) }
                    self.updateInboxes()
                }
            }
        }
    }
    /// The files are only needed by a connection, so nothing is written before one is chosen.
    private func updateConnector() {
        guard m.readsClaudeCode || m.readsClaudeDesktop, let app = Bundle.main.executablePath else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        do { try Connector.install(executable: app, version: version) } catch {
            m.problem = true
            m.notice = String(localized: "Bağlantı dosyaları yazılamadı")
        }
    }
    private func updateInboxes() {
        updateConnector()
        listen(at: ClaudeCodeAnswer.inboxPath, on: m.readsClaudeCode,
               failure: String(localized: "Claude Code bağlantısı açılamadı")) { (m, answer: ClaudeCodeAnswer) in m.receive(answer) }
        listen(at: SpeechTool.inboxPath, on: m.readsClaudeDesktop,
               failure: String(localized: "Claude Desktop bağlantısı açılamadı")) { (m, request: SpeechRequest) in m.receive(request) }
    }
    private func listen<Message: Decodable & Sendable>(at path: String, on: Bool, failure: String,
                                                       receive: @escaping @MainActor (Model, Message) -> Void) {
        guard on, away.isEmpty else {
            inboxes.removeValue(forKey: path)?.close()
            return
        }
        guard inboxes[path] == nil else { return }
        inboxes[path] = LocalInbox(path: path) { [weak self] data in
            guard let message = try? JSONDecoder().decode(Message.self, from: data) else { return }
            Task { @MainActor in
                // The screen may have been locked since the message was sent.
                guard let self, self.inboxes[path] != nil else { return }
                receive(self.m, message)
            }
        }
        guard inboxes[path] == nil else { return }
        m.problem = true
        m.notice = failure
    }

    @objc private func updateSky() {
        let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier:"com.openai.sky.dive")
                       .filter { !$0.isTerminated }.map(\.processIdentifier))
        guard running != pids else { return }
        let old = running
        running = pids
        m.running = !pids.isEmpty
        if !old.isEmpty, old.isDisjoint(with:pids) {
            m.skydiveClosed()
            if m.autoShow { closePanel() }
        }
        if !pids.isEmpty, old.isDisjoint(with:pids), m.autoShow { present() }
    }

    @objc private func appActivated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app != .current else { return }
        previous = app
        cancelHandBack()
    }
    private func cancelHandBack() {
        handBack?.cancel()
        handBack = nil
    }
    /// Returns to the previous app after a pause. A second Return sent right after
    /// the answer must reach the empty field, not whatever that app has open.
    private func scheduleHandBack() {
        cancelHandBack()
        handBack = Task { [weak self] in
            // Without the end mark another part may follow, so wait longer than that pause.
            let pause = self?.m.answerIsComplete == true ? .seconds(2) : AnswerFlow.window + .seconds(1)
            do { try await Task.sleep(for: pause) } catch { return }
            self?.returnToPrevious()
        }
    }
    private func returnToPrevious() {
        handBack = nil
        guard NSApp.isActive, receiver.isKeyWindow, receiver.input.string.isEmpty,
              let previous, !previous.isTerminated else { return }
        NSApp.yieldActivation(to: previous)
        previous.activate(from: .current, options: [])
    }

    @objc private func appHidden() {
        panelHiddenWithApp = m.panelOpen
        m.panelOpen = false
    }
    @objc private func appShown() {
        if panelHiddenWithApp { m.panelOpen = true }
        panelHiddenWithApp = false
    }
    private func present() {
        // A window of a hidden app stays invisible even when it is ordered front.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        receiver.present()
        m.panelOpen = true
    }
    private func hide() {
        m.stop()
        closePanel()
    }
    private func closePanel() {
        receiver.hide()
        m.panelOpen = false
        panelHiddenWithApp = false
    }
    @objc func togglePanel() { m.panelOpen ? hide() : present() }
    @objc private func ask() { m.usesAskPanel ? askPanel.present() : m.open(.assistant) }
    @objc func toggleAskPanel() { askPanel.isKeyWindow ? closeAskPanel() : askPanel.present() }
    private func closeAskPanel() {
        m.cancelListening()
        // A step cannot wait for an answer that nobody can give.
        if m.steps.request != nil { m.assistant.stop() }
        askPanel.orderOut(nil)
    }
    /// A short press opens or closes the panel. Holding the keys down listens until they are let go.
    private func askKeyPressed() {
        guard m.canListen else { return toggleAskPanel() }
        closesAskPanel = askPanel.isKeyWindow
        askPanel.present()
        askHold = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            self?.askHold = nil
            self?.m.listen()
        }
    }
    private func askKeyReleased() {
        guard let askHold else { return m.finishListening() }
        askHold.cancel()
        self.askHold = nil
        if closesAskPanel { closeAskPanel() }
    }
    @objc func stop() { m.stop() }
    @objc func toggleSpeech() { m.toggleSpeech() }
    @objc private func continueReading() { m.continueReading() }
    @objc func previousSentence() { m.previousSentence() }
    @objc func nextSentence() { m.nextSentence() }
    private func updateSkipKeys(reading: Bool) {
        for key in skipKeys {
            if reading && m.shortcut && m.recording == nil { key.register() } else { key.unregister() }
        }
    }
    private func updateShortcut() {
        hotKey?.change(to: m.shortcut(for: .pause))
        for (key, action) in zip(skipKeys, [ShortcutAction.previous, .next]) { key.change(to: m.shortcut(for: action)) }
        askKey?.change(to: m.shortcut(for: .ask))
        if !m.usesAskPanel || m.recording != nil {
            askKey?.unregister()
        } else if askKey?.register() == false {
            m.problem = true
            m.notice = String(localized: "Soru kısayolu kullanılamıyor")
        }
        if !m.usesAskPanel { closeAskPanel() }
        defer { updateSkipKeys(reading: m.audible) }
        guard m.shortcut, m.recording == nil else { hotKey?.unregister(); return }
        // The switch must not promise a shortcut that the system refused.
        if hotKey?.register() != true { m.shortcut = false }
    }
    @objc func clear() { m.clear() }
    @objc private func mute(_ item: NSMenuItem) { m.mute(minutes: item.tag) }
    @objc private func unmute() { m.unmute() }
    @objc func toggleClaudeCode() { m.readsClaudeCode.toggle() }
    @objc func showSettings() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows:Bool) -> Bool {
        guard window != nil else { return true }
        // An agent may open the app before it types, so the answer field comes first.
        // A hidden panel stays hidden: someone may have closed it for private work.
        guard m.panelOpen else { showSettings(); return true }
        present()
        receiver.input.focus()
        return false
    }
    func applicationWillTerminate(_ notification:Notification) {
        poll?.invalidate()
        inboxes.values.forEach { $0.close() }
        m?.clear()
        if let outputWatch {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &outputAddress, .main, outputWatch)
        }
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func action(_ title:String, _ selector:Selector) {
            let i = menu.addItem(withTitle:title,action:selector,keyEquivalent:"")
            i.target = self
        }
        action(String(localized: "SenseDive ayarları…"),#selector(showSettings))
        action(m.panelOpen ? String(localized: "Paneli gizle"):String(localized: "Paneli aç"),#selector(togglePanel))
        if m.usesAskPanel { action(String(localized: "Claude’a sor…"),#selector(toggleAskPanel)) }
        if m.audible {
            action(m.paused ? String(localized: "Devam et") : String(localized: "Duraklat"),#selector(toggleSpeech))
            action(String(localized: "Önceki cümle"),#selector(previousSentence))
            action(String(localized: "Sonraki cümle"),#selector(nextSentence))
        }
        if m.canContinue { action(String(localized: "Kaldığı cümleden devam et"),#selector(continueReading)) }
        action(String(localized: "Sesi durdur"),#selector(stop))
        if let mute = m.mute {
            action(String(localized: "Susturmayı kaldır (bitiş \(Model.time(mute)))"),#selector(unmute))
        } else {
            let choices = NSMenu()
            for minutes in Mute.choices {
                let choice = choices.addItem(withTitle:Model.length(minutes),action:#selector(mute(_:)),keyEquivalent:"")
                choice.target = self
                choice.tag = minutes
            }
            menu.addItem(withTitle:String(localized: "Sustur"),action:nil,keyEquivalent:"").submenu = choices
        }
        action(String(localized: "Yanıtları temizle"),#selector(clear))
        action(String(localized: "Claude Code yanıtlarını da oku"),#selector(toggleClaudeCode))
        menu.items.last?.state = m.readsClaudeCode ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle:String(localized: "SenseDive’dan çık"), action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
    }
    private func menus() {
        let bar = NSMenu()
        let appMenu = NSMenu()
        bar.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = appMenu
        appMenu.addItem(withTitle:String(localized: "SenseDive ayarları"),action:#selector(showSettings),keyEquivalent:",").target = self
        appMenu.addItem(withTitle:String(localized: "Paneli göster / gizle"),action:#selector(togglePanel),keyEquivalent:"p").target = self
        appMenu.addItem(withTitle:String(localized: "Claude’a sor…"),action:#selector(ask),keyEquivalent:"").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:String(localized: "SenseDive’ı gizle"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        appMenu.addItem(withTitle:String(localized: "SenseDive’dan çık"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit = NSMenu(title:String(localized: "Düzen"))
        bar.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = edit
        for (title, action, key) in [
            (String(localized: "Kes"),#selector(NSText.cut(_:)),"x"), (String(localized: "Kopyala"),#selector(NSText.copy(_:)),"c"),
            (String(localized: "Yapıştır"),#selector(NSText.paste(_:)),"v"), (String(localized: "Tümünü seç"),#selector(NSText.selectAll(_:)),"a")] {
            edit.addItem(withTitle:title, action:action,keyEquivalent:key)
        }
        let windows = NSMenu(title:String(localized: "Pencere"))
        bar.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = windows
        windows.addItem(withTitle:String(localized: "Pencereyi kapat"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu = bar
        let tray = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        tray.button?.image = NSImage(systemSymbolName:"waveform",accessibilityDescription:"SenseDive")
        tray.button?.toolTip = "SenseDive"
        let menu = NSMenu()
        menu.delegate = self
        tray.menu = menu
        item = tray
    }

    private func verify(_ meter:Meter) {
        let field = receiver.input
        let sample = "Türkçe yanıt geldi. İki artı iki dört eder."
        field.string = sample
        guard m.session.count == 0, !m.speaking else { exit(1) }
        // A Return sent through accessibility submits. Line breaks inside an answer do not.
        let end = NSRange(location: (sample as NSString).length, length: 0)
        guard field.shouldChangeText(in: end, replacementString: "a\nb") else { exit(1) }
        let deliver = field.commit
        var received: [String] = []
        field.commit = { received.append($0) }
        field.setSelectedRange(end)
        field.setAccessibilitySelectedText("\n")
        // Runs after the submission that the line above queued.
        DispatchQueue.main.async { [weak self] in
            guard received == [sample], field.string.isEmpty else {
                print("FAIL accessibility Return")
                exit(5)
            }
            field.commit = deliver
            field.string = sample
            self?.verifySpeech(meter, field, sample)
        }
    }
    private func verifySpeech(_ meter: Meter, _ field: AnswerField, _ sample: String) {
        m.onFinish = { [weak self] ok in
            guard let self, ok, meter.result(), self.m.session.count == 1,
                  self.m.session.visibleText == sample, field.string.isEmpty else { exit(2) }
            print("PASS Return / accessibility Return / field reset / duplicate / local PCM / didFinish")
            exit(0)
        }
        field.insertNewline(nil)
        field.insertNewline(nil)
        guard m.speaking, m.session.count == 1 else { print(m.status); exit(3) }
        DispatchQueue.global().asyncAfter(deadline:.now() + 20) { exit(4) }
    }
}
// Claude Code runs this for each finished turn. It must be quick, silent and never fail,
// because an error could keep the turn going.
if CommandLine.arguments.contains(ClaudeCodeAnswer.argument) {
    if let input = try? FileHandle.standardInput.readToEnd(), let answer = ClaudeCodeAnswer(hookInput: input),
       let message = try? JSONEncoder().encode(answer) {
        LocalInbox.send(message, to: ClaudeCodeAnswer.inboxPath)
    }
    exit(0)
}
// Claude Desktop starts this and talks to it until it closes the input. Nothing else may be printed.
if CommandLine.arguments.contains(SpeechTool.argument) {
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    var tool = SpeechTool(version: version) { LocalInbox.send($0, to: SpeechTool.inboxPath) }
    while let line = readLine() {
        guard !line.isEmpty, let answer = tool.answer(to: line) else { continue }
        do { try FileHandle.standardOutput.write(contentsOf: answer + Data("\n".utf8)) } catch { break }
    }
    exit(0)
}
let app = NSApplication.shared
let delegate = App()
// macOS shows a window over another app in full screen only if the window was
// created while its app was an accessory. The app becomes regular after that.
app.setActivationPolicy(delegate.check ? .prohibited : .accessory)
app.delegate = delegate
app.run()
