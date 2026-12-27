import AVFoundation
import SenseDiveCore
import TurkishSpeechText
import Foundation

enum PlaybackEnd: Sendable {
    case finished, cancelled, neverStarted, timedOut
}

private final class SpeechEvents: NSObject, AVSpeechSynthesizerDelegate, Sendable {
    /// Gets the place of the utterance that began.
    let began: @Sendable (Int) -> Void
    let done: @Sendable (PlaybackEnd) -> Void
    let order: [ObjectIdentifier]
    init(order: [ObjectIdentifier], began: @escaping @Sendable (Int) -> Void, done: @escaping @Sendable (PlaybackEnd) -> Void) {
        self.order = order
        self.began = began
        self.done = done
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        if let place = order.firstIndex(of: ObjectIdentifier(utterance)) { began(place) }
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        // The answer ends with its last sentence, not with the first one that finishes.
        if ObjectIdentifier(utterance) == order.last { done(.finished) }
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { done(.cancelled) }
}

@MainActor
final class Playback {
    private var gate = PlaybackGate()
    private var engine: AVSpeechSynthesizer?
    private var events: SpeechEvents?
    private var timeout: Task<Void, Never>?
    private var startLimit: Task<Void, Never>?
    private var awake: (any NSObjectProtocol)?
    private var length = 0
    private var sentences: [SpokenSentence] = []
    private var position = ReadingPosition(count: 0)
    private var voice: AVSpeechSynthesisVoice?
    private var speed = 1.0
    private var volume = 1.0
    private(set) var paused = false
    private let meter: Meter?
    /// Gets the place of the sentence in the text that was given to `start`.
    var began: ((Range<Int>?) -> Void)?
    var completed: ((PlaybackEnd) -> Void)?

    init(meter: Meter? = nil) { self.meter = meter }

    /// Begins with the sentence at the given place in the text, or with one that many sentences away from it.
    func start(_ text: String, at place: Int = 0, skipping skip: Int = 0, voice: AVSpeechSynthesisVoice, speed: Double, volume: Double,
               pronunciations: [Pronunciation], isTurkish: Bool) {
        stop()
        sentences = SpeechText.spokenSentences(text, pronunciations: pronunciations, isTurkish: isTurkish)
        // The offline check renders one utterance.
        if meter != nil { sentences = [SpokenSentence(text: sentences.map(\.text).joined(), source: nil)] }
        position = ReadingPosition(count: sentences.count)
        self.voice = voice
        self.speed = speed
        self.volume = volume
        let first = max((sentences.firstIndex { ($0.source?.upperBound ?? 0) > place } ?? 0) + skip, 0)
        // After the last sentence the answer is over.
        if skip > 0, first >= sentences.count { completed?(.finished) } else { read(from: first) }
    }
    /// The synthesizer cannot go back, so every skip starts a new one at the chosen sentence.
    private func read(from first: Int) {
        halt()
        position.move(to: first)
        let id = gate.begin()
        let synth = AVSpeechSynthesizer()
        let rest = sentences[first...]
        let utterances = rest.map { sentence in
            let u = AVSpeechUtterance(string: sentence.text)
            u.voice = voice
            u.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
            u.volume = Float(volume)
            return u
        }
        let observer = SpeechEvents(
            order: utterances.map { ObjectIdentifier($0) },
            began: { [weak self] place in
                Task { @MainActor in self?.begin(id, first + place) }
            },
            done: { [weak self] end in
                Task { @MainActor in self?.finish(id, end) }
            })
        engine = synth
        events = observer
        synth.delegate = observer
        length = rest.reduce(0) { $0 + $1.text.count }
        limitTime(id)
        // Offline rendering may not report a start, so only real playback has this limit.
        if meter == nil {
            keepAwake()
            startLimit = Task { [weak self] in
                do {
                    try await Task.sleep(for: .seconds(10))
                    self?.finish(id, .neverStarted)
                } catch {}
            }
        }
        // The offline verification path generates real samples but never plays them.
        for u in utterances {
            if let meter { synth.write(u) { meter.observe($0) } }
            else { synth.speak(u) }
        }
    }

    private func limitTime(_ id: UUID) {
        timeout = Task { [weak self, length] in
            do {
                try await Task.sleep(for: .seconds(15 + Double(length) * 0.65))
                self?.finish(id, .timedOut)
            } catch {}
        }
    }
    private func keepAwake() {
        // An idle display would turn off mid-answer, and that clears the answer.
        awake = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Reading an answer aloud")
    }
    private func allowSleep() {
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
    }
    /// Stops at the end of the current word. The display may sleep meanwhile.
    func pause() {
        guard gate.active != nil, !paused, engine?.pauseSpeaking(at: .word) == true else { return }
        paused = true
        timeout?.cancel()
        timeout = nil
        allowSleep()
    }
    func resume() {
        guard let id = gate.active, paused, engine?.continueSpeaking() == true else { return }
        paused = false
        limitTime(id)
        keepAwake()
    }

    /// Repeats the current sentence, or goes to the one before it right after a sentence began.
    func back() {
        guard gate.active != nil else { return }
        read(from: position.back())
    }
    /// After the last sentence the answer is over.
    func forward() {
        guard let id = gate.active else { return }
        if let next = position.next { read(from: next) } else { finish(id, .finished) }
    }

    private func begin(_ id: UUID, _ index: Int) {
        guard gate.active == id else { return }
        position.move(to: index)
        startLimit?.cancel()
        startLimit = nil
        began?(sentences[index].source)
    }
    private func finish(_ id: UUID, _ end: PlaybackEnd) {
        guard gate.finish(id) else { return }
        stop()
        completed?(end)
    }
    func stop() {
        halt()
        sentences = []
    }
    private func halt() {
        gate.stop()
        timeout?.cancel()
        timeout = nil
        startLimit?.cancel()
        startLimit = nil
        allowSleep()
        paused = false
        engine?.delegate = nil
        engine?.stopSpeaking(at: .immediate)
        events = nil
        engine = nil
    }
}

// Only used by --verify. The callback can run away from the main thread.
final class Meter: @unchecked Sendable {
    private let lock = NSLock()
    private var frames = 0
    private var peak: Float = 0
    private var rate: Double = 0
    func observe(_ b: AVAudioBuffer) {
        guard let p = b as? AVAudioPCMBuffer else { return }
        lock.lock()
        defer { lock.unlock() }
        frames += Int(p.frameLength)
        rate = p.format.sampleRate
        for i in 0..<Int(p.frameLength) {
            if let f = p.floatChannelData?[0] { peak = max(peak, abs(f[i * p.stride])) }
            else if let s = p.int16ChannelData?[0] { peak = max(peak, abs(Float(s[i * p.stride])) / 32768) }
        }
    }
    func result() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        print("frames=\(frames) Hz=\(rate) peak=\(peak)")
        return frames > 0 && peak > 0.001 && rate > 0
    }
}
