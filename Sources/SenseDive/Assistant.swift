import Combine
import Foundation
import SenseDiveCore

/// Sends a question to the Claude API and passes the answer on while it is written.
@MainActor
final class Assistant: ObservableObject {
    static let limits = [1.0, 5, 10, 25]
    /// Later questions can refer to the earlier ones. Only in memory.
    private static let remembered = 6
    @Published var draft = ""
    @Published var model: ClaudeModel { didSet { store?.set(model.rawValue, forKey: "claudeModel") } }
    /// In US dollars for each month. No question is sent once it is reached.
    @Published var limit: Double { didSet { store?.set(limit, forKey: "claudeLimit") } }
    @Published private(set) var spending: Spending {
        didSet { store?.set(try? JSONEncoder().encode(spending), forKey: "claudeSpending") }
    }
    @Published private(set) var hasKey: Bool
    @Published private(set) var question: String?
    @Published private(set) var isAnswering = false
    @Published private(set) var problem: String?
    @Published private(set) var lastAnswer: Date?
    /// A new question was asked, so what is being read now stops.
    var asked: (ContinuousClock.Instant) -> Void = { _ in }
    /// Gets the answer so far, up to its last finished sentence. Returns false if it was refused.
    var show: (String) -> Bool = { _ in false }
    var ended: () -> Void = {}
    /// The window in front, if the user sends it with the question.
    var readWindow: () async -> WindowText? = { nil }
    /// Does a step in that window, if the user agrees.
    var act: (ToolCall) async -> WindowSteps.Result = { _ in .refused }
    private let store: UserDefaults?
    private let client = ClaudeClient()
    private var task: Task<Void, Never>?
    private var turns: [ClaudeTurn] = []
    private var answer = GrowingAnswer()
    /// Of the request that is running. A question with steps needs several.
    private var usage = ClaudeUsage()
    private var written = 0
    /// A step was asked for, and its result is not known yet.
    private var isStepOpen = false
    /// The model of the question that is being answered. The choice can change meanwhile.
    private var usedModel = ClaudeModel.haiku

    init(store: UserDefaults?) {
        self.store = store
        model = store?.string(forKey: "claudeModel").flatMap(ClaudeModel.init) ?? .haiku
        limit = store?.object(forKey: "claudeLimit") as? Double ?? 5
        spending = store?.data(forKey: "claudeSpending").flatMap { try? JSONDecoder().decode(Spending.self, from: $0) } ?? Spending()
        hasKey = store != nil && Keychain.hasKey
    }
    var hasConversation: Bool { !turns.isEmpty }

    /// False if the text cannot be a key.
    func save(key: String) -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count >= 20, key.allSatisfy({ $0.isASCII && !$0.isWhitespace }), Keychain.save(key) else { return false }
        hasKey = true
        problem = nil
        return true
    }
    func deleteKey() {
        stop()
        Keychain.delete()
        hasKey = Keychain.hasKey
    }

    /// `start` is when the user finished the question, for the time until speech.
    func ask(since start: ContinuousClock.Instant = .now) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stop()
        problem = refusal(text)
        guard problem == nil else { return }
        draft = ""
        question = text
        answer = GrowingAnswer()
        usage = ClaudeUsage()
        written = 0
        isStepOpen = false
        usedModel = model
        isAnswering = true
        asked(start)
        task = Task { [weak self] in await self?.follow(text) }
    }
    private func refusal(_ text: String) -> String? {
        if !hasKey { return String(localized: "Önce kurulumda API anahtarını ekle") }
        if spending.total() >= limit { return String(localized: "Bu ayki harcama sınırına ulaşıldı") }
        if text.utf8.count > 32_768 { return String(localized: "Soru çok uzun") }
        return nil
    }
    private func follow(_ question: String) async {
        async let stored = Task.detached { Keychain.read() }.value
        let window = await readWindow(), key = await stored
        guard !Task.isCancelled else { return }
        // Only the question is remembered, so an old window is not sent again.
        var request = ClaudeRequest(model: usedModel, turns: turns + [.user(window?.prompt(for: question) ?? question)],
                                    seesWindow: window != nil, acts: window?.controls.isEmpty == false)
        guard let key else { return close(String(localized: "API anahtarı okunamadı")) }
        var reason = "", steps = 0
        do {
            while true {
                var blocks: [JSONValue] = []
                for try await event in client.events(for: request, key: key) {
                    // `stop` has already settled everything.
                    guard !Task.isCancelled else { return }
                    switch event {
                    case .text(let piece):
                        written += piece.utf8.count
                        if let ready = answer.add(piece), !show(ready) { return close(String(localized: "Hassas metin reddedildi")) }
                    case .usage(let input, let output): usage = ClaudeUsage(input: input ?? usage.input, output: output ?? usage.output)
                    case .stopped(let why): reason = why
                    case .block(let block): blocks.append(block)
                    case .end: break
                    }
                }
                guard !Task.isCancelled else { return }
                guard reason != "refusal" else { throw ClaudeFailure.declined }
                let turn = ClaudeTurn.assistant(blocks), calls = turn.calls
                // Only then is the input of a tool complete.
                guard reason == "tool_use", let call = calls.first else { break }
                charge()
                // What Claude is about to do is heard before the user decides.
                if let part = answer.endPart(), !show(part) { return close(String(localized: "Hassas metin reddedildi")) }
                isStepOpen = true
                guard steps < WindowStep.limit else { return end(String(localized: "Bir soru için adım sınırına ulaşıldı")) }
                guard spending.total() < limit else { return end(String(localized: "Bu ayki harcama sınırına ulaşıldı")) }
                steps += 1
                let result = await act(call)
                guard !Task.isCancelled else { return }
                let done: (text: String, isError: Bool)
                switch result {
                case .refused: return end(String(localized: "Adım yapılmadı"))
                case .went(let text): done = (text, false)
                case .failed(let text): done = (text, true)
                }
                isStepOpen = false
                request = request.adding([turn, .results([(call, done.text, done.isError)] + calls.dropFirst().map {
                    ($0, "Not done. Ask for one step at a time.", true)
                })])
            }
            // The steps can speak for themselves.
            guard !answer.text.isEmpty else { return close(steps > 0 ? nil : String(localized: "Yanıt boş geldi")) }
            guard show(answer.text) else { return close(String(localized: "Hassas metin reddedildi")) }
            remember()
            lastAnswer = .now
            close(reason == "max_tokens" ? String(localized: "Yanıt uzunluk sınırında kesildi") : nil)
        } catch {
            guard !Task.isCancelled else { return }
            close(Self.text(error as? ClaudeFailure ?? .offline))
        }
    }
    private func end(_ problem: String) {
        remember()
        close(problem)
    }
    /// What was already heard can be referred to, also if the user stopped the rest.
    private func remember() {
        guard let question, !answer.text.isEmpty else { return }
        // Otherwise the next answer would take the announced step for a finished one.
        let note = isStepOpen ? "\n\n[It ended here. The last step was probably not done.]" : ""
        turns += [.user(question), .assistant(answer.text.trimmingCharacters(in: .whitespacesAndNewlines) + note)]
        turns.removeFirst(max(turns.count - Self.remembered * 2, 0))
    }
    private func charge() {
        // The final count only comes at the end, so a stopped answer is estimated from its text.
        if usage.input > 0 { spending.add(usedModel.cost(ClaudeUsage(input: usage.input, output: max(usage.output, written / 2)))) }
        usage = ClaudeUsage()
        written = 0
    }
    private func close(_ problem: String?) {
        charge()
        isAnswering = false
        self.problem = problem
        task?.cancel()
        task = nil
        ended()
    }
    func stop() {
        guard isAnswering else { return }
        remember()
        close(nil)
    }
    /// The next question begins a new conversation.
    func forget() {
        stop()
        turns = []
        draft = ""
        question = nil
        problem = nil
        answer = GrowingAnswer()
    }
    /// One question can cost less than a cent.
    static func dollars(_ amount: Double) -> String {
        amount.formatted(.currency(code: "USD").precision(.fractionLength(0...(amount < 1 ? 4 : 2))))
    }

    private static func text(_ failure: ClaudeFailure) -> String {
        switch failure {
        case .badKey: String(localized: "API anahtarı geçersiz")
        case .notAllowed: String(localized: "Bu anahtarın izni yetmiyor")
        case .billing: String(localized: "API hesabında ödeme sorunu var")
        case .spendingCap: String(localized: "API hesabının aylık sınırı doldu")
        case .tooMany: String(localized: "Çok sık soruldu, biraz bekle")
        case .busy: String(localized: "Claude şu an yoğun, yeniden dene")
        case .tooLarge: String(localized: "Soru çok uzun")
        case .offline: String(localized: "Claude’a bağlanılamadı")
        case .interrupted: String(localized: "Bağlantı koptu, yanıt eksik")
        case .declined: String(localized: "Claude bu soruyu yanıtlamadı")
        // The API also answers like this when an account has no credit left.
        case .other(let status): String(localized: "İstek kabul edilmedi (\(status)). API bakiyeni kontrol et")
        }
    }
}
