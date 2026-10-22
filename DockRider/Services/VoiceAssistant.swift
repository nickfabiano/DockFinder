import AVFoundation
import Speech

/// Speaks announcements over the rider's music and listens for a spoken "yes" or "no".
///
/// Music keeps playing the whole ride. While the app talks or listens it briefly lowers
/// ("ducks") the music, then hands full volume back:
/// - Announcements and questions use the `.playback` category in `.voicePrompt` mode with `.duckOthers`
///   and `.interruptSpokenAudioAndMixWithOthers` (podcasts pause, music ducks), the same
///   setup Apple recommends for navigation prompts.
/// - Once a question has been asked, the session switches to `.playAndRecord` so the mic can hear
///   the answer, still ducking instead of stopping the music. `.allowBluetooth` lets AirPods' mic be used.
/// - When finished, the session deactivates with `.notifyOthersOnDeactivation` so music
///   returns to full volume.
/// The "audio" background mode (project.yml) lets all of this happen with the screen off.
///
/// Everything goes through one queue so nothing talks over anything else, and nobody waits on it:
/// `say` returns right away, and a question's answer arrives when it's ready. Turn instructions go
/// first, cutting off a status line or question, which is then said again.
@MainActor
final class VoiceAssistant: NSObject, AVSpeechSynthesizerDelegate {
    /// Something waiting to be said.
    private struct Item {
        enum Kind {
            case status
            case direction
            case question
        }

        let kind: Kind
        let text: String
        /// Turn instructions go stale: they're skipped after this, or once `isStillValid` says no.
        var expiresAt: Date?
        var isStillValid: (@MainActor () -> Bool)?
        /// Questions: how long to listen, and where the answer goes.
        var listenSeconds: TimeInterval = 0
        var answer: OnceResolver<VoiceAnswer>?
        /// Said again after a turn instruction cut it off, so it's already in the log.
        var isRepeat = false
    }

    /// Why the item being said was stopped early.
    private enum Cut {
        /// A turn instruction had to go first; say the item again after it.
        case direction
        /// Dropped for good: the ride ended, voice was turned off, the rider tapped an answer, or a call came in.
        case cancelled
    }

    /// The utterance being spoken and whoever is waiting for it to finish.
    private struct Speaking {
        let utterance: AVSpeechUtterance
        let done: CheckedContinuation<Void, Never>
    }

    private let synthesizer = AVSpeechSynthesizer()
    private var queue: [Item] = []
    private var isDraining = false
    /// What's being said or listened for right now.
    private var current: Item.Kind?
    private var cut: Cut?
    private var speaking: Speaking?
    private var activeListen: OnceResolver<VoiceAnswer>?

    /// A turn instruction that can't be said within this many seconds is skipped rather than said late.
    static let directionShelfLife: TimeInterval = 5

    var isMuted = false {
        didSet {
            // Stop talking or listening now. Anything queued is only logged, and questions get `.unavailable`.
            if isMuted { cutCurrent(.cancelled) }
        }
    }
    /// Called with every sentence spoken, for the on-screen log.
    var onSpoken: ((String) -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = true
        // With the app's own audio session, coping with a phone call or Siri cutting in is up to us.
        NotificationCenter.default.addObserver(self, selector: #selector(audioSessionInterrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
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

    /// Say a status update after anything already queued. Returns right away. With `isStillValid`,
    /// it's skipped (or not said again after a cut) once that says no.
    func say(_ text: String, isStillValid: (@MainActor () -> Bool)? = nil) {
        enqueue(Item(kind: .status, text: text, isStillValid: isStillValid))
    }

    /// Say a turn instruction ahead of everything else, cutting off a status line or question (said again
    /// afterwards). Skipped if it can't start within `directionShelfLife` seconds or `isStillValid` turns
    /// false first, e.g. because the route was replaced.
    func sayDirection(_ text: String, isStillValid: @escaping @MainActor () -> Bool) {
        enqueue(Item(kind: .direction, text: text,
                     expiresAt: Date().addingTimeInterval(Self.directionShelfLife), isStillValid: isStillValid))
    }

    /// Ask a yes/no question and listen for the answer. `.unavailable` means the rider couldn't answer
    /// by voice: voice is off, the mic or speech recognition couldn't be used, or the question was dropped.
    func ask(_ question: String, listenFor seconds: TimeInterval) async -> VoiceAnswer {
        let answer = OnceResolver<VoiceAnswer>()
        enqueue(Item(kind: .question, text: question, listenSeconds: seconds, answer: answer))
        return await answer.value()
    }

    /// Drop the question being asked or waiting its turn, e.g. because the rider tapped an answer.
    /// The mic doesn't open for it.
    func cancelQuestion() {
        for item in queue where item.kind == .question {
            item.answer?.resolve(.unavailable)
        }
        queue.removeAll { $0.kind == .question }
        if current == .question { cutCurrent(.cancelled) }
    }

    /// Stop talking and listening and drop everything queued, e.g. because the ride ended.
    func stopAll() {
        for item in queue {
            item.answer?.resolve(.unavailable)
        }
        queue.removeAll()
        cutCurrent(.cancelled)
    }

    private func enqueue(_ item: Item) {
        if item.kind == .direction {
            insertAfterDirections(item)
            if let current, current != .direction { cutCurrent(.direction) }
        } else {
            queue.append(item)
        }
        guard !isDraining else { return }
        isDraining = true
        Task { await self.drain() }
    }

    private func insertAfterDirections(_ item: Item) {
        queue.insert(item, at: queue.firstIndex { $0.kind != .direction } ?? queue.endIndex)
    }

    /// Says what's queued, one item at a time, until nothing is left.
    private func drain() async {
        while let item = nextItem() {
            if !item.isRepeat { onSpoken?(item.text) }
            current = item.kind
            cut = nil
            let answer = await perform(item)
            current = nil
            switch cut {
            case .direction?:
                var again = item
                again.isRepeat = true
                insertAfterDirections(again)
            case .cancelled?:
                item.answer?.resolve(.unavailable)
            case nil:
                item.answer?.resolve(answer)
            }
            cut = nil
        }
        deactivate()
        isDraining = false
    }

    /// The next item worth saying. Turn instructions that waited too long or lost their route are dropped.
    private func nextItem() -> Item? {
        while !queue.isEmpty {
            let item = queue.removeFirst()
            if let expiresAt = item.expiresAt, expiresAt < Date() { continue }
            if let isStillValid = item.isStillValid, !isStillValid() { continue }
            return item
        }
        return nil
    }

    /// Says one item and, for a question, listens for the answer.
    private func perform(_ item: Item) async -> VoiceAnswer {
        guard !isMuted else { return .unavailable }
        // A question is spoken like any announcement. Switching to the mic first can fail with the
        // screen locked, and the question would go unheard.
        activate(listening: false)
        await speak(item.text)
        guard item.kind == .question else { return .noResponse }
        guard cut == nil, !isMuted, let recognizer = availableRecognizer() else { return .unavailable }
        // iOS can refuse the mic from the background. The rider still heard the question and has the buttons.
        guard activate(listening: true) else { return .unavailable }
        return await listen(with: recognizer, for: item.listenSeconds)
    }

    /// Ends what's being said or listened for right now. `reason` decides whether it's said again.
    private func cutCurrent(_ reason: Cut) {
        guard current != nil else { return }
        if cut == nil || reason == .cancelled { cut = reason }
        activeListen?.resolve(.noResponse)
        synthesizer.stopSpeaking(at: .immediate)
        finishSpeech()
    }

    private func speak(_ text: String) async {
        let utterance = AVSpeechUtterance(string: text)
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        utterance.voice = AVSpeechSynthesisVoice(language: language.hasPrefix("en") ? language : "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        utterance.prefersAssistiveTechnologySettings = true
        // A call or Siri can stop speech without a callback, so never wait much longer than it takes to say.
        let limit = 4 + Double(text.count) * 0.12
        await withCheckedContinuation { continuation in
            finishSpeech() // nothing should be waiting, but never leave a waiter behind
            speaking = Speaking(utterance: utterance, done: continuation)
            synthesizer.speak(utterance)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(limit * 1_000_000_000))
                guard let self, self.speaking?.utterance === utterance else { return }
                self.synthesizer.stopSpeaking(at: .immediate)
                self.finishSpeech()
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let finished = UtteranceRef(utterance)
        Task { @MainActor in self.finishSpeech(finished.utterance) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let cancelled = UtteranceRef(utterance)
        Task { @MainActor in self.finishSpeech(cancelled.utterance) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {
        // The app never pauses speech, so the system did. Stop rather than wait for a resume that may not come.
        let paused = UtteranceRef(utterance)
        Task { @MainActor in
            guard self.speaking?.utterance === paused.utterance else { return }
            self.synthesizer.stopSpeaking(at: .immediate)
            self.finishSpeech()
        }
    }

    /// Resumes whoever waits on `utterance`, or on whatever is being spoken when nil. Safe to call twice.
    private func finishSpeech(_ utterance: AVSpeechUtterance? = nil) {
        guard let speaking, utterance == nil || speaking.utterance === utterance else { return }
        self.speaking = nil
        speaking.done.resume()
    }

    @objc private nonisolated func audioSessionInterrupted(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
        // A call or Siri took the audio. Drop what's being said; a question falls back to the buttons.
        Task { @MainActor in self.cutCurrent(.cancelled) }
    }

    // MARK: Audio session

    /// Returns false when iOS refuses, e.g. the mic from the background.
    @discardableResult
    private func activate(listening: Bool) -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            if listening {
                // Pause podcasts as well as ducking music, so less of it reaches the mic.
                try session.setCategory(.playAndRecord, mode: .default,
                                        options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers,
                                                  .allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker])
            } else {
                try session.setCategory(.playback, mode: .voicePrompt,
                                        options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            }
            try session.setActive(true)
            return true
        } catch {
            // Speaking still works without our preferred settings; it just may not duck.
            return false
        }
    }

    private func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Listening

    /// A recognizer to listen with, if the rider allowed speech recognition and the mic.
    private func availableRecognizer() -> SFSpeechRecognizer? {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              AVAudioApplication.shared.recordPermission == .granted,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            return nil
        }
        return recognizer
    }

    private func listen(with recognizer: SFSpeechRecognizer, for seconds: TimeInterval) async -> VoiceAnswer {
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
        // Only a short reply that stops changing counts, so ducked music or a podcast is unlikely to answer.
        let heard = HeardReply()
        let settle = ReplyDetector.settleSeconds + 0.1
        let task = recognizer.recognitionTask(with: request) { result, error in
            if let result {
                let text = result.bestTranscription.formattedString
                if result.isFinal {
                    resolver.resolve(VoiceAnswerParser.parse(text) ?? .noResponse)
                    return
                }
                heard.update(text)
                DispatchQueue.main.asyncAfter(deadline: .now() + settle) {
                    if let answer = heard.settledAnswer() { resolver.resolve(answer) }
                }
            } else if error != nil {
                resolver.resolve(.noResponse)
            }
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            // The rider may be mid-word as time runs out; give the reply a moment to settle.
            if heard.isSettling() {
                try? await Task.sleep(nanoseconds: UInt64(settle * 1_000_000_000))
            }
            resolver.resolve(heard.settledAnswer() ?? .noResponse)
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

/// Carries a delegate callback's utterance to the main actor, where it's matched by identity.
private struct UtteranceRef: @unchecked Sendable {
    let utterance: AVSpeechUtterance

    init(_ utterance: AVSpeechUtterance) {
        self.utterance = utterance
    }
}

/// `ReplyDetector` behind a lock, fed from the speech recognizer's thread.
private final class HeardReply: @unchecked Sendable {
    private let lock = NSLock()
    private var detector = ReplyDetector()

    func update(_ transcript: String) {
        lock.lock()
        defer { lock.unlock() }
        detector.heard(transcript, at: Date())
    }

    func settledAnswer() -> VoiceAnswer? {
        lock.lock()
        defer { lock.unlock() }
        return detector.answer(at: Date())
    }

    func isSettling() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return detector.isSettling(at: Date())
    }
}

/// A one-shot, thread-safe result: the first `resolve` wins, later ones are ignored.
final class OnceResolver<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Value?
    private var waiters: [CheckedContinuation<Value, Never>] = []

    var isResolved: Bool {
        lock.lock()
        defer { lock.unlock() }
        return result != nil
    }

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
