import AVFoundation
import SenseDiveCore
import Speech

/// Turns a spoken question into text on this Mac. The microphone is only open between `start` and `finish` or `cancel`.
@MainActor
final class Listener: ObservableObject {
    enum State { case off, starting, listening, finishing }
    /// A key that got stuck must not keep the microphone open.
    private static let limit = Duration.seconds(60)
    /// People let go of the key while they say the last word.
    private static let tail = Duration.milliseconds(200)
    private static let patience = Duration.seconds(5)
    @Published private(set) var state = State.off
    @Published var problem: String?
    private var run: Run?
    var isOn: Bool { state != .off }

    /// What belongs to one question. An old one can still be closing when the next one starts.
    @MainActor private final class Run {
        var opening: Task<Void, Never>?, results: Task<Void, any Error>?, timer: Task<Void, Never>?
        var microphone: Microphone?
        var analyzer: SpeechAnalyzer?
        var spoken = SpokenText()

        func close() {
            for task in [opening, timer] { task?.cancel() }
            results?.cancel()
            microphone?.stop()
            if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        }
    }
    private enum Trouble: Error { case noMicrophone, noFiles }

    static var isAllowed: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    /// macOS asks the user the first time.
    static func askPermission() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }
    /// Downloads the files of the language from Apple if this Mac does not have them. False if it cannot be recognized.
    static func prepare(_ language: String) async -> Bool { (try? await recognizer(language, download: true)) != nil }

    private static func recognizer(_ language: String, download: Bool) async throws -> DictationTranscriber {
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else { throw Trouble.noFiles }
        let module = DictationTranscriber(locale: locale, contentHints: [.shortForm], transcriptionOptions: [.punctuation],
                                          reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
        if await AssetInventory.status(forModules: [module]) == .installed { return module }
        // An app can only hold a few languages, and one is enough here.
        for other in await AssetInventory.reservedLocales where other != locale { await AssetInventory.release(reservedLocale: other) }
        try await AssetInventory.reserve(locale: locale)
        if download, await AssetInventory.status(forModules: [module]) != .installed {
            try await AssetInventory.assetInstallationRequest(supporting: [module])?.downloadAndInstall()
        }
        guard await AssetInventory.status(forModules: [module]) == .installed else { throw Trouble.noFiles }
        return module
    }

    /// `heard` gets the whole question so far. `timeUp` is called if nobody ends it.
    func start(_ language: String, heard: @escaping (String) -> Void, timeUp: @escaping () -> Void) {
        guard state == .off else { return }
        let run = Run()
        self.run = run
        problem = nil
        state = .starting
        run.opening = Task {
            do {
                let module = try await Self.recognizer(language, download: false)
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else { throw Trouble.noFiles }
                guard self.run === run else { return }
                let (audio, input) = AsyncStream<AnalyzerInput>.makeStream()
                // Opening it can take a moment, above all with wireless headphones.
                let microphone = try await Task.detached { try Microphone(format, into: input) }.value
                guard self.run === run else { return microphone.stop() }
                run.microphone = microphone
                microphone.changed = { [weak self, weak run] in
                    Task { @MainActor in
                        guard let self, let run, self.run === run, self.state != .finishing else { return }
                        self.end(String(localized: "Mikrofon değişti, yeniden dene"))
                    }
                }
                if state == .starting { state = .listening }
                let analyzer = SpeechAnalyzer(modules: [module])
                run.analyzer = analyzer
                run.results = Task {
                    for try await result in module.results {
                        guard self.run === run else { return }
                        run.spoken.add(String(result.text.characters), isFinal: result.isFinal)
                        heard(run.spoken.text)
                    }
                }
                // What was said meanwhile waits in the stream.
                try await analyzer.start(inputSequence: audio)
            } catch {
                guard self.run === run else { return }
                switch error {
                case Trouble.noMicrophone: end(String(localized: "Mikrofon bulunamadı"))
                case Trouble.noFiles: end(String(localized: "Bu dil için konuşma dosyaları yok"))
                default: end(String(localized: "Mikrofon açılamadı"))
                }
            }
        }
        run.timer = Task {
            do { try await Task.sleep(for: Self.limit) } catch { return }
            if self.run === run, state != .finishing { timeUp() }
        }
    }
    /// Closes the microphone and returns the question. Nil if there is none.
    func finish() async -> String? {
        guard let run, state == .starting || state == .listening else { return nil }
        state = .finishing
        // The rest is normally there in a fraction of a second. A microphone that hangs must not keep the panel waiting.
        run.timer?.cancel()
        run.timer = Task {
            do { try await Task.sleep(for: Self.patience) } catch { return }
            if self.run === run { end(String(localized: "Konuşma yazıya dökülemedi")) }
        }
        await run.opening?.value
        guard self.run === run else { return nil }
        try? await Task.sleep(for: Self.tail)
        guard self.run === run, let analyzer = run.analyzer else { return nil }
        run.microphone?.stop()
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
        try? await run.results?.value
        guard self.run === run else { return nil }
        let text = run.spoken.text
        run.analyzer = nil
        end(text.isEmpty ? String(localized: "Bir şey duyulmadı") : nil)
        return text.isEmpty ? nil : text
    }
    func cancel() {
        guard isOn else { return }
        end(nil)
    }
    private func end(_ problem: String?) {
        run?.close()
        run = nil
        state = .off
        self.problem = problem
    }

    /// Sends the sound to the recognizer and keeps none of it.
    private final class Microphone: @unchecked Sendable {
        private let engine = AVAudioEngine()
        private let output: AsyncStream<AnalyzerInput>.Continuation
        private var watch: (any NSObjectProtocol)?
        /// Another microphone was chosen, or this one was unplugged.
        var changed: @Sendable () -> Void = {}

        init(_ format: AVAudioFormat, into output: AsyncStream<AnalyzerInput>.Continuation) throws {
            self.output = output
            let input = engine.inputNode, own = input.outputFormat(forBus: 0)
            guard own.sampleRate > 0, own.channelCount > 0, let converter = AVAudioConverter(from: own, to: format) else { throw Trouble.noMicrophone }
            if own.channelCount > 1 { converter.channelMap = [0] }
            input.installTap(onBus: 0, bufferSize: 4096, format: own) { buffer, _ in
                if let part = Self.convert(buffer, with: converter) { output.yield(AnalyzerInput(buffer: part)) }
            }
            do { try engine.start() } catch {
                input.removeTap(onBus: 0)
                throw error
            }
            watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
                self?.changed()
            }
        }
        /// Hands out its sound once. The converter only asks for it before `convert` returns.
        private final class Source: @unchecked Sendable {
            private var buffer: AVAudioPCMBuffer?
            init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
            func next() -> AVAudioPCMBuffer? {
                defer { buffer = nil }
                return buffer
            }
        }
        private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
            let format = converter.outputFormat
            let size = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 32
            guard let part = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: size) else { return nil }
            let source = Source(buffer)
            converter.convert(to: part, error: nil) { _, status in
                let next = source.next()
                status.pointee = next == nil ? .noDataNow : .haveData
                return next
            }
            return part.frameLength > 0 ? part : nil
        }
        func stop() {
            if let watch { NotificationCenter.default.removeObserver(watch) }
            watch = nil
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            output.finish()
        }
    }
}
