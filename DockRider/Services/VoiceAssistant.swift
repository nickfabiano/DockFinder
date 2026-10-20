import AVFoundation
import Speech

/// Speaks announcements over the rider's music and listens for a spoken "yes" or "no".
///
/// Music keeps playing the whole ride. While the app talks or listens it briefly lowers
/// ("ducks") the music, then hands full volume back:
/// - Announcements use the `.playback` category in `.voicePrompt` mode with `.duckOthers`
///   and `.interruptSpokenAudioAndMixWithOthers` (podcasts pause, music ducks), the same
///   setup Apple recommends for navigation prompts.
/// - Questions switch to `.playAndRecord` so the mic can hear the answer, still ducking
///   instead of stopping the music. `.allowBluetooth` lets AirPods' mic be used.
/// - When finished, the session deactivates with `.notifyOthersOnDeactivation` so music
///   returns to full volume.
/// The "audio" background mode (project.yml) lets all of this happen with the screen off.
@MainActor
final class VoiceAssistant: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var speechWaiters: [ObjectIdentifier: CheckedContinuation<Void, Never>] = [:]
    /// Serializes announcements so they never talk over each other.
    private var queueTail: Task<Void, Never>?
    private var activeListen: OnceResolver<VoiceAnswer>?

    var isMuted = false
    /// Called with every sentence spoken, for the on-screen log.
    var onSpoken: ((String) -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = true
    }

    // MARK: Permissions

    func requestPermissions() async -> Bool {
        let speech: Bool = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        return speech && mic
    }

    // MARK: Speaking

    /// Speak a status update. Returns once it's been said (or skipped when muted).
    func say(_ text: String) async {
        await enqueue { [weak self] () -> Void in
            guard let self else { return }
            self.onSpoken?(text)
            guard !self.isMuted else { return }
            self.activate(listening: false)
            await self.speak(text)
            self.deactivate()
        }
    }

    /// Ask a yes/no question and listen for the answer.
    func ask(_ question: String, listenFor seconds: TimeInterval) async -> VoiceAnswer {
        await enqueue { [weak self] () -> VoiceAnswer in
            guard let self else { return .unavailable }
            self.onSpoken?(question)
            guard !self.isMuted else { return .unavailable }
            self.activate(listening: true)
            await self.speak(question)
            let answer = await self.listen(for: seconds)
            self.deactivate()
            return answer
        }
    }

    /// Stop listening early, e.g. because the rider tapped a button instead.
    func cancelListening() {
        activeListen?.resolve(.noResponse)
    }

    func stopAll() {
        cancelListening()
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func enqueue<T>(_ work: @escaping @MainActor () async -> T) async -> T {
        let previous = queueTail
        let task = Task { @MainActor () -> T in
            await previous?.value
            return await work()
        }
        queueTail = Task { @MainActor in _ = await task.value }
        return await task.value
    }

    private func speak(_ text: String) async {
        let utterance = AVSpeechUtterance(string: text)
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        utterance.voice = AVSpeechSynthesisVoice(language: language.hasPrefix("en") ? language : "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        utterance.prefersAssistiveTechnologySettings = true
        await withCheckedContinuation { continuation in
            speechWaiters[ObjectIdentifier(utterance)] = continuation
            synthesizer.speak(utterance)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finishSpeech(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finishSpeech(id) }
    }

    private func finishSpeech(_ id: ObjectIdentifier) {
        speechWaiters.removeValue(forKey: id)?.resume()
    }

    // MARK: Audio session

    private func activate(listening: Bool) {
        let session = AVAudioSession.sharedInstance()
        do {
            if listening {
                try session.setCategory(.playAndRecord, mode: .default,
                                        options: [.duckOthers, .allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker])
            } else {
                try session.setCategory(.playback, mode: .voicePrompt,
                                        options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            }
            try session.setActive(true)
        } catch {
            // Speaking still works without our preferred settings; it just may not duck.
        }
    }

    private func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Listening

    private func listen(for seconds: TimeInterval) async -> VoiceAnswer {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              AVAudioApplication.shared.recordPermission == .granted,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            return .unavailable
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.contextualStrings = ["yes", "no", "switch", "keep"]
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true // works without signal, keeps audio on the phone
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return .unavailable }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            // iOS can refuse to start the mic from the background; the caller falls back
            // to the notification buttons and the default choice.
            input.removeTap(onBus: 0)
            return .unavailable
        }

        let resolver = OnceResolver<VoiceAnswer>()
        activeListen = resolver
        let task = recognizer.recognitionTask(with: request) { result, error in
            if let text = result?.bestTranscription.formattedString, let answer = VoiceAnswerParser.parse(text) {
                resolver.resolve(answer)
            } else if error != nil || result?.isFinal == true {
                resolver.resolve(.noResponse)
            }
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            resolver.resolve(.noResponse)
        }

        let answer = await resolver.value()
        activeListen = nil
        engine.stop()
        input.removeTap(onBus: 0)
        request.endAudio()
        task.cancel()
        return answer
    }
}

/// A one-shot, thread-safe result: the first `resolve` wins, later ones are ignored.
final class OnceResolver<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Value?
    private var waiters: [CheckedContinuation<Value, Never>] = []

    func resolve(_ value: Value) {
        lock.lock()
        guard result == nil else { lock.unlock(); return }
        result = value
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        pending.forEach { $0.resume(returning: value) }
    }

    func value() async -> Value {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let result {
                lock.unlock()
                continuation.resume(returning: result)
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }
}
