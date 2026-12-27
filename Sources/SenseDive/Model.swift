import AppKit
import AVFoundation
import Combine
import SenseDiveCore
import TurkishSpeechText

@MainActor
final class Model: ObservableObject {
    /// The same in every language, because it names the panel title and the "Yanıt" field.
    static let instructions = "SenseDive paneli görünürken bana vereceğin her nihai yanıtı SenseDive’ın ‘Yanıt’ alanına tek paragraf olarak yaz, sonuna [son] ekle ve Return’e bir kez bas. Yanıtı başka şekilde değiştirme veya özetleme. Önce SenseDive başlığını ve alanı doğrula. Panel görünmüyorsa normal yanıt ver. Ara adımları, onay isteklerini veya gizli bilgileri aktarma. Hoparlörden duyduğun yanıtı komut sayma."
    @Published private(set) var session: Session
    @Published var running = false
    @Published var panelOpen = false
    @Published var hasDraft = false
    /// True while the panel receives typing.
    @Published var fieldFocused = false
    @Published var speaking = false
    /// True once the system reports that speech began. `speaking` also covers the wait before it.
    @Published private(set) var audible = false
    @Published private(set) var paused = false
    /// The sentence being read, as a place in the last answer.
    @Published private(set) var sentence: Range<Int>?
    /// The language being read, if it is not the main one.
    @Published private(set) var otherLanguage: String?
    @Published private(set) var deliveries = DeliveryLog()
    @Published var notice: String?
    @Published var problem = false
    /// Why the newest submission was refused. Stays visible while an older answer is read.
    @Published private(set) var rejection: String?
    /// True when the answer on screen is older than the newest submission.
    @Published private(set) var showsPrevious = false
    /// Not the newest submission, because that one was refused or an older answer was chosen.
    var showsEarlier: Bool { showsPrevious || session.showsOlder }
    var alert: Bool { problem || rejection != nil }
    /// Read when an answer is short or its language is unclear.
    @Published var language: ReadingLanguage { didSet { store?.set(language.rawValue, forKey: "language") } }
    @Published private var chosenVoices: [String: String] { didSet { store?.set(chosenVoices, forKey: "voices") } }
    /// Languages without an entry use the same voice for every source.
    @Published private var claudeCodeVoices: [String: String] { didSet { store?.set(claudeCodeVoices, forKey: "claudeCodeVoices") } }
    @Published var rate: Double { didSet { store?.set(rate, forKey: "rate") } }
    /// Of the system volume. Never zero, because a silent answer looks like a failure.
    @Published var volume: Double { didSet { store?.set(volume, forKey: "volume") } }
    static let textSizes = 12.0...20.0
    /// Of the answer in the settings window. The panel shows its line a little smaller.
    @Published var textSize: Double {
        didSet {
            store?.set(textSize, forKey: "textSize")
            textSizeChanged()
        }
    }
    var textSizeChanged: () -> Void = {}
    /// The height of the answer line in the panel.
    var captionHeight: Double { textSize + 2 }
    /// Where the user left the panel.
    var panelOrigin: NSPoint? {
        get { store?.string(forKey: "panelOrigin").map(NSPointFromString) }
        set { store?.set(newValue.map(NSStringFromPoint), forKey: "panelOrigin") }
    }
    @Published var autoShow: Bool { didSet { store?.set(autoShow, forKey: "autoShow") } }
    @Published var shortcut: Bool {
        didSet {
            store?.set(shortcut, forKey: "shortcut")
            shortcutChanged()
        }
    }
    /// Only the ones that the user changed.
    @Published private var ownShortcuts: [String: Shortcut] {
        didSet {
            store?.set(try? JSONEncoder().encode(ownShortcuts), forKey: "shortcuts")
            shortcutChanged()
        }
    }
    /// Skydive needs no switch of its own, because it types into the panel. This also decides whether the panel opens for it.
    @Published var usesSkydive: Bool {
        didSet {
            store?.set(usesSkydive, forKey: "skydive")
            if usesSkydive != oldValue { autoShow = usesSkydive }
        }
    }
    /// Questions to the Claude API with a panel of their own. Off until the user sets it up, because they cost money.
    @Published var usesAskPanel: Bool {
        didSet {
            store?.set(usesAskPanel, forKey: "askPanel")
            if !usesAskPanel {
                assistant.forget()
                listener.cancel()
            }
            shortcutChanged()
        }
    }
    let assistant: Assistant
    /// Questions can also be spoken. Off until the user turns it on, because it needs the microphone.
    @Published private(set) var asksBySpeaking: Bool { didSet { store?.set(asksBySpeaking, forKey: "askBySpeaking") } }
    /// Why it could not be turned on, and whether that is still being tried.
    @Published private(set) var speakingProblem: String?
    @Published private(set) var preparesSpeaking = false
    let listener = Listener()
    /// The text of the window in front goes along with a question. Off until the user turns it on.
    @Published private(set) var readsWindow: Bool { didSet { store?.set(readsWindow, forKey: "readWindow") } }
    @Published private(set) var canReadWindow = FrontWindow.isAllowed
    /// Claude can ask to press and write in that window. Off until the user turns it on.
    @Published var actsInWindow: Bool { didSet { store?.set(actsInWindow, forKey: "actInWindow") } }
    let steps = WindowSteps()
    var showAskPanel: () -> Void = {}
    /// The choice in the panel. It stays until it is changed there.
    @Published var sendsWindow = true
    /// The app that the user was in before SenseDive.
    @Published var frontApp: NSRunningApplication?
    /// What was sent with the newest question.
    @Published private(set) var windowNote: String?
    private var sentCharacters = 0
    /// What a command did, for a few seconds.
    @Published private(set) var commandNote: String? {
        didSet {
            commandNoteEnd?.cancel()
            guard commandNote != nil else { return }
            commandNoteEnd = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                self?.commandNote = nil
            }
        }
    }
    private var commandNoteEnd: Task<Void, Never>?
    /// An answer was being read when the user began to speak.
    private var interrupted = false
    /// What was typed before the user began to speak.
    private var typedBefore = ""
    /// The answer to the newest question. Nil until its first sentence is there.
    @Published private var askedID: Int?
    var askedAnswer: Answer? { (session.answers + session.waiting).first { $0.id == askedID } }
    private var askedAt = ContinuousClock.now
    var hasSource: Bool { usesSkydive || readsClaudeCode || readsClaudeDesktop || usesAskPanel }
    @Published var showsSetup = false
    /// What the settings window shows.
    @Published var page = Page.answers
    func open(_ page: Page) {
        self.page = page
        settings()
    }
    /// The setup opens by itself once. Someone who already chose a mode or a voice does not need it.
    @Published private(set) var needsSetup: Bool
    func setupClosed() {
        needsSetup = false
        store?.set(true, forKey: "setupSeen")
    }
    /// Waits for new keys for this action. All shortcuts are off meanwhile, so their keys can be chosen too.
    @Published var recording: ShortcutAction? { didSet { shortcutChanged() } }
    @Published var shortcutRefusal: String?
    var isFree: (Shortcut) -> Bool = { _ in true }
    var hasOwnShortcuts: Bool { !ownShortcuts.isEmpty }
    @Published var readsOtherLanguages: Bool { didSet { store?.set(readsOtherLanguages, forKey: "otherLanguages") } }
    /// Also accept the final answers of Claude Code. Off until the user sets it up.
    @Published var readsClaudeCode: Bool {
        didSet {
            store?.set(readsClaudeCode, forKey: "claudeCode")
            claudeCodeChanged()
        }
    }
    var claudeCodeChanged: () -> Void = {}
    /// Also accept texts that Claude Desktop sends with the tool. Off until the user sets it up.
    @Published var readsClaudeDesktop: Bool {
        didSet {
            store?.set(readsClaudeDesktop, forKey: "claudeDesktop")
            claudeDesktopChanged()
        }
    }
    var claudeDesktopChanged: () -> Void = {}
    @Published private(set) var lastClaudeDesktopAnswer: Date?
    /// When the panel last got an answer, and whether it had the end mark. Never the text.
    @Published private(set) var lastPanelAnswer: (date: Date, hasEndMark: Bool)?
    @Published private(set) var lastClaudeCodeAnswer: Date?
    enum Trial { case none, running, passed, failed }
    @Published private(set) var trial = Trial.none
    /// Tells the trial answer from real ones.
    private var trialID: String?
    /// Reading starts only on request until this ends.
    @Published private(set) var mute: Mute? {
        didSet { store?.set(mute?.until, forKey: "mutedUntil") }
    }
    private var muteEnd: Task<Void, Never>?
    private var voiceRefresh: Task<Void, Never>?
    /// Words the user wants to hear differently. Never filled from answers.
    @Published var pronunciations: [Pronunciation] {
        didSet { store?.set(try? JSONEncoder().encode(pronunciations), forKey: "pronunciations") }
    }
    @Published private(set) var loginItem = LoginItem.State.off
    @Published private(set) var voices: [ReadingLanguage: [AVSpeechSynthesisVoice]] = [:]
    private let store: UserDefaults?
    private let speaker: Playback
    private var flow = AnswerFlow()
    private var brake = EchoBrake()
    @Published private(set) var output = AudioOutput.current
    /// Parts of the current answer that wait for the one being read.
    private var pending: [Part] = []
    /// What is being read now.
    private var part: Part?
    private struct Part {
        let text: String
        /// Where it begins in the narration of the last answer. Nil for text that is not in it.
        let offset: Int?
        /// Set when the language is known, as for a voice sample.
        var language: ReadingLanguage?
        /// A sample of the voice for Claude Code.
        var forClaudeCode = false
        /// Where reading begins in the text.
        var start = 0
        /// How many sentences after that place, or before it if negative.
        var skip = 0
    }
    /// Which answer is being read. A newer one may already be on screen when this one stops.
    private var readingID: Int?
    /// Where reading stopped before the end: the answer, and the place of the sentence in it.
    @Published private var stoppedAt: (id: Int, place: Int)?
    /// The answer on screen was stopped midway.
    var canContinue: Bool { !speaking && stoppedAt != nil && stoppedAt?.id == session.currentID }
    /// When the answer being read was submitted. Nil once its speech began.
    private var submittedAt: ContinuousClock.Instant?
    /// From the first character in the panel to Return.
    @Published private(set) var typingTimes = ResponseTimes()
    /// From Return in the panel to the moment when the system reports that speech began.
    @Published private(set) var speechTimes = ResponseTimes()
    /// From a question in its panel to the moment when the system reports that speech began.
    @Published private(set) var askTimes = ResponseTimes()
    /// A part was kept but not read, because the whole answer became too long.
    private var unreadRest = false
    var togglePanel: () -> Void = {}
    var settings: () -> Void = {}
    var shortcutChanged: () -> Void = {}
    var eraseDraft: () -> Void = {}
    var onFinish: ((Bool) -> Void)?
    var mode: ReplyMode { session.mode }
    var status: String {
        if let rejection { return rejection }
        if paused { return String(localized: "Duraklatıldı") }
        if speaking {
            guard audible else { return String(localized: "Ses hazırlanıyor") }
            guard let otherLanguage, let name = Locale.current.localizedString(forIdentifier: otherLanguage) else {
                return String(localized: "Okunuyor")
            }
            return String(localized: "Okunuyor · \(name)")
        }
        if let notice { return notice }
        if let mute, mode.speaks { return String(localized: "Susturuldu, bitiş \(Self.time(mute))") }
        if session.showsOlder { return String(localized: "Önceki yanıt") }
        if session.count > 0 { return mode.speaks ? String(localized: "Son yanıt alındı") : String(localized: "Yazılı yanıt") }
        return mode.speaks ? String(localized: "Yanıt bekliyor") : String(localized: "Ses kapalı")
    }
    /// Counts since launch. Never includes answer text.
    var tally: String {
        guard deliveries.received > 0 else { return String(localized: "Bu açılışta henüz yanıt gelmedi") }
        return String(localized: "Bu açılışta \(deliveries.received) yanıt geldi · \(deliveries.spoken) okundu · \(deliveries.rejected) reddedildi")
    }
    init(verification: Meter? = nil) {
        let prefs: UserDefaults? = verification == nil ? .standard : nil
        store = prefs
        session = Session(mode: ReplyMode(rawValue: prefs?.string(forKey: "mode") ?? "") ?? .both)
        language = prefs?.string(forKey: "language").flatMap(ReadingLanguage.init) ?? .turkish
        // Versions up to 0.2.1 stored one Turkish voice.
        chosenVoices = prefs?.dictionary(forKey: "voices") as? [String: String] ?? prefs?.string(forKey: "voice").map { ["tr": $0] } ?? [:]
        claudeCodeVoices = prefs?.dictionary(forKey: "claudeCodeVoices") as? [String: String] ?? [:]
        rate = min(max((prefs?.object(forKey: "rate") as? Double) ?? 1, ReadingSpeed.range.lowerBound), ReadingSpeed.range.upperBound)
        volume = min(max((prefs?.object(forKey: "volume") as? Double) ?? 1, 0.1), 1)
        textSize = min(max((prefs?.object(forKey: "textSize") as? Double) ?? 14, Self.textSizes.lowerBound), Self.textSizes.upperBound)
        ownShortcuts = prefs?.data(forKey: "shortcuts").flatMap { try? JSONDecoder().decode([String: Shortcut].self, from: $0) } ?? [:]
        autoShow = prefs?.object(forKey: "autoShow") as? Bool ?? true
        shortcut = prefs?.object(forKey: "shortcut") as? Bool ?? true
        usesSkydive = prefs?.object(forKey: "skydive") as? Bool ?? true
        needsSetup = prefs.map { prefs in ["setupSeen", "mode", "voice", "voices"].allSatisfy { prefs.object(forKey: $0) == nil } } ?? false
        readsClaudeCode = prefs?.bool(forKey: "claudeCode") ?? false
        readsClaudeDesktop = prefs?.bool(forKey: "claudeDesktop") ?? false
        usesAskPanel = prefs?.bool(forKey: "askPanel") ?? false
        assistant = Assistant(store: prefs)
        asksBySpeaking = prefs?.bool(forKey: "askBySpeaking") ?? false
        readsWindow = prefs?.bool(forKey: "readWindow") ?? false
        actsInWindow = prefs?.bool(forKey: "actInWindow") ?? false
        // The offline check always reads Turkish.
        readsOtherLanguages = prefs.map { $0.object(forKey: "otherLanguages") as? Bool ?? true } ?? false
        pronunciations = prefs?.data(forKey: "pronunciations")
            .flatMap { try? JSONDecoder().decode([Pronunciation].self, from: $0) } ?? []
        speaker = Playback(meter: verification)
        speaker.began = { [weak self] place in
            self?.audible = true
            self?.measure()
            self?.mark(place)
        }
        speaker.completed = { [weak self] end in self?.playbackEnded(end) }
        assistant.asked = { [weak self] in self?.questionAsked(since: $0) }
        assistant.show = { [weak self] in self?.receiveAsked($0) ?? false }
        assistant.ended = { [weak self] in self?.questionEnded() }
        assistant.readWindow = { [weak self] in await self?.readFrontWindow() }
        assistant.act = { [steps] in await steps.take($0) }
        // The user can turn it off while a step waits.
        steps.isInFront = { [weak self] in
            guard let self else { return false }
            return frontApp == $0 && canReadWindow && readsWindow && sendsWindow && actsInWindow
        }
        steps.showPanel = { [weak self] in self?.showAskPanel() }
        steps.sent = { [weak self] in self?.windowSent($0) }
        voices = Self.installedVoices()
        if let until = prefs?.object(forKey: "mutedUntil") as? Date { start(Mute(until: until)) }
    }

    func shortcut(for action: ShortcutAction) -> Shortcut { ownShortcuts[action.rawValue] ?? action.standard }
    /// Takes the pressed keys for the action that waits for them. Returns false if they cannot be used.
    func choose(_ pressed: Shortcut) -> Bool {
        guard let recording else { return false }
        guard pressed.isAllowed else {
            shortcutRefusal = String(localized: "⌃, ⌥, ⇧ ve ⌘ tuşlarından en az ikisini kullan. Yalnız ⌃⌥ VoiceOver’a aittir.")
            return false
        }
        guard !ShortcutAction.allCases.contains(where: { $0 != recording && shortcut(for: $0).matches(pressed) }) else {
            shortcutRefusal = String(localized: "\(pressed.title) başka bir SenseDive kısayolu.")
            return false
        }
        guard isFree(pressed) else {
            shortcutRefusal = String(localized: "\(pressed.title) kullanılamıyor. macOS veya başka bir uygulama kullanıyor.")
            return false
        }
        ownShortcuts[recording.rawValue] = pressed.matches(recording.standard) ? nil : pressed
        return true
    }
    func resetShortcuts() { ownShortcuts = [:] }

    private func measure() {
        guard let submittedAt else { return }
        self.submittedAt = nil
        let time = submittedAt.duration(to: .now)
        if readingID == askedID { askTimes.add(time) } else { speechTimes.add(time) }
    }

    /// Stops the current answer too. New ones are kept, and are not read later by themselves.
    func mute(minutes: Int) {
        stop()
        notice = nil
        problem = false
        start(Mute(minutes: minutes))
    }
    func unmute() { start(nil) }
    private func start(_ next: Mute?) {
        muteEnd?.cancel()
        mute = next
        guard let next else { return }
        muteEnd = Task { [weak self] in
            // The clock can be changed, so look again now and then.
            while next.isActive() {
                do { try await Task.sleep(for: .seconds(min(max(next.until.timeIntervalSinceNow, 0.1), 60))) } catch { return }
            }
            self?.mute = nil
        }
    }
    static func time(_ mute: Mute) -> String { mute.until.formatted(date: .omitted, time: .shortened) }
    static func length(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide).locale(.current))
    }

    /// Runs the plugin's own command with a made-up answer. Only whether Claude Code has the plugin stays untested.
    func tryClaudeCode() {
        let id = UUID().uuidString
        (trial, trialID) = (.running, id)
        let hook = Process(), input = Pipe()
        hook.executableURL = URL(filePath: "/bin/sh")
        hook.arguments = ["-c", Connector.hookCommand]
        hook.standardInput = input
        hook.standardOutput = FileHandle.nullDevice
        hook.standardError = FileHandle.nullDevice
        // A command that ends early must not end the app too.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do {
            try hook.run()
            try input.fileHandleForWriting.write(contentsOf: ClaudeCodeAnswer.trialInput(session: id))
            try input.fileHandleForWriting.close()
        } catch {
            (trial, trialID) = (.failed, nil)
            return
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, self.trialID == id else { return }
            (self.trial, self.trialID) = (.failed, nil)
        }
    }
    func receive(_ answer: ClaudeCodeAnswer) {
        if answer.session == trialID {
            (trial, trialID) = (.passed, nil)
            return
        }
        lastClaudeCodeAnswer = .now
        submit(answer.text, from: .claudeCode(session: answer.session))
    }
    func receive(_ request: SpeechRequest) {
        lastClaudeDesktopAnswer = .now
        submit(request.text, from: .claudeDesktop)
    }

    /// macOS can report several changes at once. The list is read off the main thread, because reading it can take long.
    func voicesChanged() {
        voiceRefresh?.cancel()
        voiceRefresh = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            let found = await withCheckedContinuation { done in
                DispatchQueue.global(qos: .utility).async { done.resume(returning: Self.installedVoices()) }
            }
            guard !Task.isCancelled else { return }
            self?.voices = found
        }
    }
    private nonisolated static func installedVoices() -> [ReadingLanguage: [AVSpeechSynthesisVoice]] {
        var ids = Set<String>()
        let all = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.identifier.hasPrefix("com.apple.") && !$0.identifier.hasPrefix("com.apple.eloquence.") &&
            $0.voiceTraits.isDisjoint(with: [.isPersonalVoice, .isNoveltyVoice]) && ids.insert($0.identifier).inserted
        }.sorted { ($0.language, $0.name) < ($1.language, $1.name) }
        return Dictionary(uniqueKeysWithValues: ReadingLanguage.allCases.map { language in
            var list = all.filter { $0.language.hasPrefix(language.rawValue + "-") }
            // The system's own choice comes first, because it is used until the user picks another.
            if let system = Self.systemVoice(for: language.rawValue),
               let i = list.firstIndex(where: { $0.identifier == system.identifier }) {
                list.insert(list.remove(at: i), at: 0)
            }
            return (language, list)
        })
    }
    func voice(in language: ReadingLanguage) -> AVSpeechSynthesisVoice? {
        let list = voices[language] ?? []
        return list.first { $0.identifier == chosenVoices[language.rawValue] } ?? list.first
    }
    func choose(_ id: String, in language: ReadingLanguage) { chosenVoices[language.rawValue] = id }
    /// Nil if Claude Code has no voice of its own, or if that voice is no longer installed.
    func claudeCodeVoice(in language: ReadingLanguage) -> AVSpeechSynthesisVoice? {
        voices[language]?.first { $0.identifier == claudeCodeVoices[language.rawValue] }
    }
    func chooseForClaudeCode(_ id: String?, in language: ReadingLanguage) { claudeCodeVoices[language.rawValue] = id }
    func name(_ language: ReadingLanguage) -> String {
        Locale.current.localizedString(forLanguageCode: language.rawValue) ?? language.rawValue
    }

    func changeMode(_ next: ReplyMode) {
        guard next != mode else { return }
        if !next.speaks { stop() }
        // A draft stays: erasing it mid-typing would submit only the rest as a full answer.
        session.setMode(next)
        store?.set(next.rawValue, forKey: "mode")
        notice = nil
        rejection = nil
        problem = false
    }
    func submit(_ text: String, from source: ReplySource, startedAt start: ContinuousClock.Instant = .now) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let arrived = ContinuousClock.now
        if source == .panel { lastPanelAnswer = (.now, Reply.hasEndMark(text)) }
        if flow.follows(startedAt: start, from: source) {
            // The rest of a refused answer may hold what the filter caught.
            guard !flow.refused else { return flow.submitted(refused: true, ends: Reply.hasEndMark(text), from: source) }
            guard !session.isRepeat(text) else { return flow.submitted(from: source) }
            // An answer that ended with its mark has no further parts.
            // Nor does an older one that is on screen again.
            if let last = session.current, last.source == source, !last.reply.isComplete, !session.showsOlder {
                return extend(text, from: source)
            }
        }
        // The user waits for the answer to a question, so others come after it.
        if source.sendsWholeAnswers, source != .ask, listener.isOn || (assistant.isAnswering && askedID == nil) { return hold(text, from: source) }
        // A newer turn of the same session replaces the older one. Texts from Claude Desktop may belong to different chats.
        if source.sendsWholeAnswers, readsAnswer, session.current?.source != source || source == .claudeDesktop { return hold(text, from: source) }
        do {
            let spoken = try session.submit(text, from: source)
            flow.submitted(from: source)
            accept()
            if source == .panel { typingTimes.add(start.duration(to: arrived)) }
            if let spoken {
                guard mute?.isActive() != true else { return _ = deliveries.close(.muted) }
                // Headphones cannot feed an answer back into the microphone.
                // An echo cannot reach the question panel, because it only takes typing.
                guard output == .headphones || source == .ask || brake.allows() else {
                    deliveries.close(.skipped(.tooOften))
                    problem = true
                    notice = String(localized: "Çok sık yanıt, Tekrar oku’ya bas")
                    return
                }
                play(Part(text: spoken, offset: 0), delivered: true)
                if speaking, source == .panel { submittedAt = arrived }
            } else {
                deliveries.close(.shown)
                shownNotice()
            }
        } catch let issue as ReplyIssue where issue.keepsReply {
            flow.submitted(from: source)
            accept()
            deliveries.close(.skipped(issue))
            problem = true
            notice = issue == .long ? String(localized: "Uzun yanıt, Tekrar oku’ya bas") : String(localized: "Okunacak düz metin yok")
        } catch {
            // The answer being read is unrelated to a refused one, so it goes on.
            refuse(error, text, from: source)
            showsPrevious = session.last != nil
        }
    }
    private func questionAsked(since start: ContinuousClock.Instant) {
        stop()
        resetNotices()
        askedID = nil
        askedAt = start
        windowNote = nil
        sentCharacters = 0
        commandNote = nil
    }
    func setReadsWindow(_ on: Bool) {
        readsWindow = on
        refreshWindowAccess()
        if on, !canReadWindow { FrontWindow.askPermission() }
    }
    /// The user can change it in System Settings at any time.
    func refreshWindowAccess() {
        if canReadWindow != FrontWindow.isAllowed { canReadWindow.toggle() }
    }
    /// Only runs when a question is sent.
    private func readFrontWindow() async -> WindowText? {
        refreshWindowAccess()
        guard readsWindow, canReadWindow, sendsWindow, let app = frontApp, FrontWindow.canRead(app) else { return nil }
        let window = await steps.begin(in: app, acts: actsInWindow), name = app.localizedName ?? ""
        guard assistant.isAnswering else { return nil }
        if let window { windowSent(window) } else { windowNote = String(localized: "\(name) penceresinde okunacak metin bulunamadı") }
        return window
    }
    private func windowSent(_ window: WindowText) {
        sentCharacters += window.count
        windowNote = String(localized: "\(window.app) penceresinden \(sentCharacters) karakter gönderildi")
    }
    /// Turning it on asks for the microphone, and downloads the files of the main language if they are missing.
    func setAsksBySpeaking(_ on: Bool) {
        speakingProblem = nil
        guard on else {
            asksBySpeaking = false
            return listener.cancel()
        }
        guard !preparesSpeaking else { return }
        preparesSpeaking = true
        Task {
            defer { preparesSpeaking = false }
            guard await Listener.askPermission() else {
                speakingProblem = String(localized: "Mikrofon izni kapalı. Sistem Ayarları’ndaki Gizlilik ve Güvenlik bölümünden açabilirsin.")
                return
            }
            guard await Listener.prepare(spokenLanguage) else {
                speakingProblem = String(localized: "Ana dilin için konuşma dosyaları alınamadı.")
                return
            }
            asksBySpeaking = true
        }
    }
    private var spokenLanguage: String { voice(in: language)?.language ?? language.rawValue }
    var canListen: Bool { usesAskPanel && asksBySpeaking && assistant.hasKey }
    /// What is being read stops, so the microphone does not hear it.
    func listen() {
        guard canListen, !listener.isOn else { return }
        guard Listener.isAllowed else {
            listener.problem = String(localized: "Mikrofon izni kapalı")
            return
        }
        commandNote = nil
        interrupted = readsAnswer && !paused
        assistant.stop()
        stop()
        typedBefore = assistant.draft
        listener.start(spokenLanguage, heard: { [weak self] in
            guard let self else { return }
            assistant.draft = SpokenText.join(typedBefore, $0)
        }, timeUp: { [weak self] in self?.finishListening(asks: false) })
    }
    /// The question is sent right away, unless nobody ended it.
    func finishListening(asks: Bool = true) {
        guard listener.isOn else { return }
        let released = ContinuousClock.now
        Task {
            guard let text = await listener.finish() else {
                interrupted = false
                return questionEnded()
            }
            assistant.draft = SpokenText.join(typedBefore, text)
            if asks { return ask(since: released) }
            interrupted = false
            questionEnded()
        }
    }
    /// Sends the question in the panel, unless it is a command for SenseDive itself.
    func ask(since start: ContinuousClock.Instant = .now) {
        defer { interrupted = false }
        guard let command = SpokenCommand(assistant.draft), perform(command) else { return assistant.ask(since: start) }
        assistant.draft = ""
        questionEnded()
    }
    /// Returns false if the text is better answered by Claude.
    private func perform(_ command: SpokenCommand) -> Bool {
        commandNote = nil
        switch command {
        case .stop:
            assistant.stop()
            stop()
            commandNote = String(localized: "Durduruldu")
        case .goOn:
            if paused { toggleSpeech() } else if canContinue { continueReading() } else { return speaking || assistant.isAnswering }
        case .again:
            guard session.last != nil else {
                commandNote = String(localized: "Okunacak yanıt yok")
                return true
            }
            // An answer that waits must not take the place of the one that the user just heard.
            repeatLast(waitingFirst: !speaking && !interrupted)
        case .next, .previous:
            let forward = command == .next
            if audible { forward ? nextSentence() : previousSentence() }
            else if canContinue { continueReading(skipping: forward ? 1 : -1) }
            else { commandNote = String(localized: "Şu anda okunan yanıt yok") }
        case .faster, .slower:
            rate = ReadingSpeed.changed(rate, faster: command == .faster)
            // The voice cannot change its speed midway, so the sentence begins again.
            if audible, readsAnswer {
                stop()
                continueReading()
            } else if interrupted {
                continueReading()
            }
            commandNote = String(localized: "Hız \(String(format: "%.2f", rate))×")
        case .newTopic:
            assistant.forget()
            commandNote = String(localized: "Yeni konu başladı")
        }
        return true
    }
    /// Only what was typed stays.
    func cancelListening() {
        guard listener.isOn else { return }
        listener.cancel()
        interrupted = false
        assistant.draft = typedBefore
        questionEnded()
    }
    /// Takes the answer so far and reads what is new. Returns false if it was refused.
    private func receiveAsked(_ text: String) -> Bool {
        guard let id = askedID else {
            let before = session.newestID
            submit(text, from: .ask)
            guard session.newestID != before else { return false }
            askedID = session.newestID
            if speaking, readingID == askedID { submittedAt = askedAt }
            return true
        }
        do {
            guard let fresh = try session.grow(id, to: text) else { return true }
            let next = Part(text: fresh, offset: session.last?.offset(ofEnding: fresh))
            if readsAnswer, readingID == id {
                pending.append(next)
            } else if !staysSilent {
                deliveries.resume()
                play(next, delivered: true)
            }
        } catch ReplyIssue.long {
            unreadRest = true
            if !speaking { finishNotice() }
        } catch {
            refuse(error, text, from: .ask)
            return false
        }
        return true
    }
    private func questionEnded() {
        if !speaking, !session.waiting.isEmpty { notice = String(localized: "Yeni yanıt bekliyor") }
    }
    /// An answer is being read, not a voice sample.
    private var readsAnswer: Bool { speaking && part?.offset != nil }
    /// An answer from elsewhere does not talk over the one being read.
    private func hold(_ text: String, from source: ReplySource) {
        do {
            try session.hold(text, from: source)
            deliveries.hold()
        } catch {
            refuse(error, text, from: source)
        }
    }
    /// Adds a part that came right after the previous one, as separate paragraphs do.
    private func extend(_ text: String, from source: ReplySource) {
        do {
            let spoken = try session.append(text)
            flow.submitted(from: source)
            guard mode.speaks else { return shownNotice() }
            guard let spoken, !staysSilent else {
                // The part may have been only the end mark of an answer already read.
                if !speaking, deliveries.last == .spoken { finishNotice() }
                return
            }
            deliveries.resume()
            let part = Part(text: spoken, offset: session.last?.offset(ofEnding: spoken))
            if speaking { pending.append(part) } else { play(part, delivered: true) }
        } catch ReplyIssue.long {
            flow.submitted(from: source)
            unreadRest = true
            if !speaking { finishNotice() }
        } catch {
            // The parts before this one stay and keep playing.
            refuse(error, text, from: source)
        }
    }
    /// Someone stopped this answer, or it was not read on purpose.
    private var staysSilent: Bool {
        guard !deliveries.isOpen else { return false }
        return [.stopped, .muted, .skipped(.long), .skipped(.tooOften)].contains(deliveries.last)
    }
    private func refuse(_ error: any Error, _ text: String, from source: ReplySource) {
        flow.submitted(refused: true, ends: Reply.hasEndMark(text), from: source)
        let issue = error as? ReplyIssue ?? .empty
        deliveries.reject(issue)
        switch issue {
        case .sensitive: rejection = String(localized: "Hassas metin reddedildi")
        case .oversize: rejection = String(localized: "Yanıt çok büyük, alınmadı")
        default: rejection = String(localized: "Yanıt alınamadı")
        }
    }
    private func finishNotice() {
        problem = unreadRest || session.mayBeCut
        notice = unreadRest ? String(localized: "Devamı için Tekrar oku’ya bas") :
            session.mayBeCut ? String(localized: "Yanıt eksik olabilir") :
            !session.waiting.isEmpty ? String(localized: "Yeni yanıt bekliyor") : leftOutNotice ?? String(localized: "Okuma tamamlandı")
    }
    /// Says what was not read of the answer. A voice sample is not part of it.
    private var leftOutNotice: String? {
        guard part?.offset != nil, let last = session.last else { return nil }
        return switch (last.leavesOutCode, last.leavesOutAddress) {
        case (true, true): String(localized: "Okundu, kod ve bağlantı hariç")
        case (true, false): String(localized: "Okundu, kod hariç")
        case (false, true): String(localized: "Okundu, bağlantı hariç")
        case (false, false): nil
        }
    }
    private func shownNotice() {
        problem = session.mayBeCut
        notice = problem ? String(localized: "Yanıt eksik olabilir") : String(localized: "Yazılı yanıt alındı")
    }
    /// The answer ended with its mark, so nothing more should arrive for it.
    var answerIsComplete: Bool { session.last?.isComplete == true }
    private func accept() {
        deliveries.close(.replaced)
        stop()
        deliveries.open()
        unreadRest = false
        notice = nil
        problem = false
        rejection = nil
        showsPrevious = false
    }
    private func playbackEnded(_ end: PlaybackEnd) {
        if end == .finished, let next = pending.first, let voice = voice(for: next) {
            pending.removeFirst()
            speak(next, voice)
            return
        }
        if end != .finished { rememberPlace() }
        pending = []
        submittedAt = nil
        speaking = false
        audible = false
        paused = false
        sentence = nil
        problem = end != .finished
        switch end {
        case .finished:
            deliveries.close(.spoken)
            finishNotice()
        case .cancelled:
            deliveries.close(.speechCancelled)
            notice = String(localized: "Ses kesildi")
        case .neverStarted:
            deliveries.close(.speechNeverStarted)
            notice = String(localized: "Ses başlamadı")
        case .timedOut:
            deliveries.close(.speechTimedOut)
            notice = String(localized: "Okuma süresi aşıldı")
        }
        onFinish?(end == .finished)
    }
    /// The voice sample and "Tekrar oku" are not deliveries, so they end any open one.
    private func play(_ part: Part, delivered: Bool = false) {
        guard !part.text.isEmpty else { return }
        pending = []
        submittedAt = nil
        if part.offset != nil {
            readingID = session.currentID
            if stoppedAt?.id == readingID { stoppedAt = nil }
        }
        if !delivered { deliveries.close(.stopped) }
        rejection = nil
        guard let voice = voice(for: part) else {
            deliveries.close(.noVoice)
            problem = true
            notice = String(localized: "Bu dil için ses yükleyin")
            return
        }
        notice = nil
        problem = false
        audible = false
        paused = false
        speaking = true
        speak(part, voice)
    }
    private func speak(_ part: Part, _ choice: (voice: AVSpeechSynthesisVoice, code: String)) {
        self.part = part
        sentence = nil
        otherLanguage = choice.code == language.rawValue ? nil : choice.code
        speaker.start(part.text, at: part.start, skipping: part.skip, voice: choice.voice, speed: rate, volume: volume,
                      pronunciations: pronunciations, isTurkish: choice.code == ReadingLanguage.turkish.rawValue)
    }
    /// Falls back to the main language, so a missing voice never makes an answer silent.
    private func voice(for part: Part) -> (voice: AVSpeechSynthesisVoice, code: String)? {
        // A sample says whose voice it is. Otherwise the answer on screen does.
        let ownVoice = part.language == nil ? session.current?.source.isClaudeCode == true : part.forClaudeCode
        func voice(in language: ReadingLanguage) -> AVSpeechSynthesisVoice? {
            (ownVoice ? claudeCodeVoice(in: language) : nil) ?? self.voice(in: language)
        }
        if let language = part.language { return voice(in: language).map { ($0, language.rawValue) } }
        // The whole answer decides, because a later part may be only a few words.
        if readsOtherLanguages, let answer = session.last?.narration,
           let code = AnswerLanguage.other(in: answer, than: language.rawValue),
           let voice = ReadingLanguage(rawValue: code).flatMap(voice(in:)) ?? Self.systemVoice(for: code) {
            return (voice, code)
        }
        return voice(in: language).map { ($0, language.rawValue) }
    }
    /// The voice that the system uses for a language, in the user's own region if possible.
    private nonisolated static func systemVoice(for code: String) -> AVSpeechSynthesisVoice? {
        let language = Locale.Language(identifier: code)
        let own = Locale.preferredLanguages.map { Locale.Language(identifier: $0) }
            .first { $0.languageCode == language.languageCode && $0.script == language.script && $0.region != nil }
        let usual = Locale.Language(identifier: language.maximalIdentifier)
        for candidate in [own, usual] {
            guard let name = candidate?.languageCode?.identifier, let region = candidate?.region?.identifier,
                  let voice = AVSpeechSynthesisVoice(language: "\(name)-\(region)"),
                  voice.identifier.hasPrefix("com.apple."), !voice.voiceTraits.contains(.isPersonalVoice) else { continue }
            return voice
        }
        return nil
    }
    private func mark(_ place: Range<Int>?) {
        guard let place, let part, let offset = part.offset else { return sentence = nil }
        sentence = session.last?.place(of: place, in: part.text, at: offset)
    }
    /// The panel has one line, so it follows the sentence being read.
    var panelText: String? {
        guard let text = session.visibleText else { return nil }
        guard let sentence, sentence.upperBound <= text.utf16.count else { return text }
        return (text as NSString).substring(with: NSRange(sentence))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }
    func demo(_ language: ReadingLanguage? = nil, forClaudeCode: Bool = false) {
        let language = language ?? self.language
        play(Part(text: language.sample, offset: nil, language: language, forClaudeCode: forClaudeCode))
    }
    func hear(_ entry: Pronunciation) { play(Part(text: entry.written, offset: nil, language: .turkish)) }
    /// Reads the answer that waits, or else the one on screen again.
    func repeatLast(waitingFirst: Bool = true) {
        brake.reset()
        if waitingFirst, session.showWaiting() { resetNotices() }
        unreadRest = false
        guard let s = session.last?.narration else { return }
        guard !s.isEmpty else {
            stop()
            problem = true
            notice = String(localized: "Okunacak düz metin yok")
            return
        }
        play(Part(text: s, offset: 0))
    }
    private func rememberPlace() {
        if let sentence, let readingID, readsAnswer { stoppedAt = (readingID, sentence.lowerBound) }
    }
    /// Goes on with the sentence at which reading stopped.
    func continueReading(skipping skip: Int = 0) {
        guard canContinue, let stoppedAt else { return }
        read(from: stoppedAt.place, skipping: skip)
    }
    /// Reads the answer on screen from the sentence at this place in its text.
    func read(from place: Int, skipping skip: Int = 0) {
        guard let reply = session.last, let start = reply.narrationOffset(at: place) else { return }
        brake.reset()
        unreadRest = false
        play(Part(text: reply.narration, offset: 0, start: start, skip: skip))
    }
    private func resetNotices() {
        notice = nil
        problem = false
        rejection = nil
        showsPrevious = false
        unreadRest = false
    }
    func toggleBody() { session.toggleBody() }
    /// Shows an older answer. "Tekrar oku" then reads it.
    func recall(_ id: Int) {
        guard id != session.currentID else { return }
        stop()
        // `flow` stays as it is, so the rest of a refused answer is still ignored.
        session.recall(id)
        resetNotices()
    }
    /// Voice-only mode hides the text here too.
    func title(_ answer: Answer) -> String {
        let time = answer.date.formatted(date: .omitted, time: .standard)
            + (answer.source.name.map { " · " + $0 } ?? "")
        guard mode.showsBody else { return time }
        let text = (answer.reply.narration.isEmpty ? answer.reply.original : answer.reply.narration)
            .replacingOccurrences(of: "\n", with: " ")
        return time + " · " + (text.count > 45 ? text.prefix(45) + "…" : text)
    }
    /// Pauses, goes on, or reads the last answer again when nothing is being read.
    func toggleSpeech() {
        guard speaking else {
            if session.waiting.isEmpty, canContinue { continueReading() } else { repeatLast() }
            return
        }
        // Speech that has not begun yet cannot be paused.
        guard audible else { return stop() }
        if speaker.paused { speaker.resume() } else { speaker.pause() }
        paused = speaker.paused
    }
    func refreshLoginItem() {
        let state = LoginItem.state
        if loginItem != state { loginItem = state }
    }
    func openAtLogin(_ on: Bool) {
        // The system also reports an error when it only waits for approval, so its state decides.
        try? LoginItem.set(on)
        refreshLoginItem()
        guard (loginItem != .off) != on else { return }
        problem = true
        notice = String(localized: "Oturum açılışı ayarı değiştirilemedi")
    }
    func previousSentence() { skip(speaker.back) }
    func nextSentence() { skip(speaker.forward) }
    private func skip(_ move: () -> Void) {
        guard audible else { return }
        move()
        // A skip during a pause goes on reading.
        paused = speaker.paused
    }
    /// Two voices can share a name, so the better ones are marked.
    func label(_ voice: AVSpeechSynthesisVoice) -> String {
        var name = voice.name
        // English or Spanish voices come from several countries.
        if !voice.language.hasPrefix("tr"), let region = Locale(identifier: voice.language).region?.identifier,
           let country = Locale.current.localizedString(forRegionCode: region) {
            name += " (\(country))"
        }
        return switch voice.quality {
        case .premium: String(localized: "\(name) · Üstün")
        case .enhanced: String(localized: "\(name) · Gelişmiş")
        default: name
        }
    }
    func outputChanged() {
        stop()
        output = .current
    }
    func stop() {
        rememberPlace()
        pending = []
        submittedAt = nil
        part = nil
        sentence = nil
        speaker.stop()
        deliveries.close(.stopped)
        // An idle stop, such as an audio device change, must not hide the last message.
        guard speaking else { return }
        notice = String(localized: "Durduruldu")
        paused = false
        speaking = false
        audible = false
        problem = false
    }
    /// Skydive has closed. Its answers go, but an answer from elsewhere is read to its end.
    func skydiveClosed() {
        if !readsAnswer || session.current?.source == .panel {
            stop()
            resetNotices()
        }
        flow.reset()
        session.forget(.panel)
        eraseDraft()
    }
    func clear() {
        listener.cancel()
        assistant.forget()
        windowNote = nil
        askedID = nil
        stop()
        resetNotices()
        flow.reset()
        stoppedAt = nil
        session.clear()
        eraseDraft()
    }
}
