import AVFoundation
import SenseDiveCore
import TurkishSpeechText
import Foundation

enum PlaybackEnd: Sendable {
    case finished, cancelled, neverStarted, timedOut
}

private final class SpeechEvents: NSObject, AVSpeechSynthesizerDelegate, Sendable {
    let began: @Sendable () -> Void
    let done: @Sendable (PlaybackEnd) -> Void
    /// The answer ends with its last sentence, not with the first one that finishes.
    let last: ObjectIdentifier
    init(last: ObjectIdentifier, began: @escaping @Sendable () -> Void, done: @escaping @Sendable (PlaybackEnd) -> Void) {
        self.last = last
        self.began = began
        self.done = done
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) { began() }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        if ObjectIdentifier(utterance) == last { done(.finished) }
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
    private(set) var paused = false
    private let meter: Meter?
    var began: (() -> Void)?
    var completed: ((PlaybackEnd) -> Void)?

    init(meter: Meter? = nil) { self.meter = meter }

    func start(_ text: String, voice: AVSpeechSynthesisVoice, speed: Double, pronunciations: [Pronunciation]) {
        stop()
        let id = gate.begin()
        let synth = AVSpeechSynthesizer()
        let spoken = SpeechText.spoken(text, pronunciations: pronunciations)
        // The offline check renders one utterance.
        let utterances = (meter == nil ? SpeechText.sentences(spoken) : [spoken]).map { sentence in
            let u = AVSpeechUtterance(string: sentence)
            u.voice = voice
            u.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
            return u
        }
        guard let last = utterances.last else { return }
        let observer = SpeechEvents(
            last: ObjectIdentifier(last),
            began: { [weak self] in
                Task { @MainActor in self?.begin(id) }
            },
            done: { [weak self] end in
                Task { @MainActor in self?.finish(id, end) }
            })
        engine = synth
        events = observer
        synth.delegate = observer
        length = spoken.count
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

    private func begin(_ id: UUID) {
        guard gate.active == id else { return }
        startLimit?.cancel()
        startLimit = nil
        began?()
    }
    private func finish(_ id: UUID, _ end: PlaybackEnd) {
        guard gate.finish(id) else { return }
        stop()
        completed?(end)
    }
    func stop() {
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
