import AVFoundation
import Speech

@MainActor final class SpeechListener: ObservableObject {
    enum State: Equatable { case idle, listening(heard: String) }
    @Published private(set) var state = State.idle
    @Published var language: VoiceLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "voiceLanguage") }
    }
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var quiet: Task<Void, Never>?
    private var limit: Task<Void, Never>?
    private var heard = ""
    private var onFinish: ((String) -> Void)?
    private var onError: ((String) -> Void)?
    private var session = 0

    init() {
        let saved = UserDefaults.standard.string(forKey: "voiceLanguage").flatMap(VoiceLanguage.init)
        language = saved ?? (Locale.preferredLanguages.first?.hasPrefix("zh") == true ? .mandarin : .english)
    }

    func start(names: [String], onFinish: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
        cancel()
        self.onFinish = onFinish; self.onError = onError
        state = .listening(heard: "")
        session += 1
        let current = session
        SFSpeechRecognizer.requestAuthorization { status in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                Task { @MainActor in
                    guard current == self.session else { return }
                    guard status == .authorized, granted else {
                        self.fail("Allow Speech Recognition and Microphone for Soflick in Settings to use voice commands."); return
                    }
                    self.begin(names: names)
                }
            }
        }
    }

    func finish() { deliver(heard) }
    func cancel() { tearDown(); onFinish = nil; onError = nil }

    private func begin(names: [String]) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language.rawValue)), recognizer.isAvailable else {
            fail("Speech recognition is not available for this language right now."); return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.contextualStrings = names
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            let input = engine.inputNode, format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { fail("The microphone is not available right now."); return }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
            engine.prepare()
            try engine.start()
        } catch {
            fail("The microphone could not be started."); return
        }
        self.request = request
        heard = ""
        let current = session
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString, final = result?.isFinal == true
            Task { @MainActor in
                guard let self, current == self.session, self.state != .idle else { return }
                if let text, text != self.heard { self.heard = text; self.state = .listening(heard: text); self.restartQuiet() }
                if final { self.deliver(self.heard) }
                else if error != nil { self.deliver(self.heard) }
            }
        }
        limit = Task { try? await Task.sleep(nanoseconds: 15_000_000_000); if !Task.isCancelled { finish() } }
    }

    private func restartQuiet() {
        quiet?.cancel()
        quiet = Task { try? await Task.sleep(nanoseconds: 1_500_000_000); if !Task.isCancelled { finish() } }
    }

    private func deliver(_ text: String) {
        guard !text.isEmpty else { fail("Didn’t catch that. Try again."); return }
        let callback = onFinish
        tearDown(); onFinish = nil; onError = nil
        callback?(text)
    }

    private func fail(_ message: String) {
        let callback = onError
        tearDown(); onFinish = nil; onError = nil
        callback?(message)
    }

    private func tearDown() {
        session += 1
        quiet?.cancel(); limit?.cancel(); quiet = nil; limit = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio(); task?.cancel(); request = nil; task = nil
        state = .idle
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
