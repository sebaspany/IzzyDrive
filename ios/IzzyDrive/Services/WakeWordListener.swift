import AVFoundation
import Speech

/// Listens for "I'm awake" with on-device speech recognition while Stage 3 is showing.
final class WakeWordListener {
    /// Called on the main queue when the wake word is heard.
    var onWakeWord: (() -> Void)?
    /// Called on the main queue: (isListening, optional status message for the UI).
    var onStatusChange: ((Bool, String?) -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var wantsListening = false
    /// Bumped on every tear-down so callbacks from cancelled tasks are ignored. Main queue only.
    private var generation = 0

    /// Requests speech + microphone permission. Completion runs on the main queue.
    static func requestAuthorization(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                DispatchQueue.main.async { completion(granted) }
            }
        }
    }

    static func containsWakeWord(_ text: String) -> Bool {
        let normalized = text.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "' ")).inverted)
            .joined()
        return ["i'm awake", "im awake", "i am awake"].contains { normalized.contains($0) }
    }

    func start() {
        wantsListening = true
        startRecognition()
    }

    func stop() {
        wantsListening = false
        tearDown()
        notify(false, nil)
    }

    private func startRecognition() {
        guard wantsListening, task == nil else { return }
        guard let recognizer, recognizer.isAvailable else {
            notify(false, "Speech recognition unavailable – tap to acknowledge")
            return
        }
        // Keep audio on-device: skip the wake word rather than send audio to a server.
        guard recognizer.supportsOnDeviceRecognition else {
            notify(false, "On-device speech not supported on this device – tap to acknowledge")
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.contextualStrings = ["I'm awake", "I am awake"]
        self.request = request

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            notify(false, "Microphone unavailable – tap to acknowledge")
            return
        }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            input.removeTap(onBus: 0)
            notify(false, "Microphone unavailable – tap to acknowledge")
            return
        }

        let taskGeneration = generation
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            if let text = result?.bestTranscription.formattedString, Self.containsWakeWord(text) {
                DispatchQueue.main.async {
                    guard let self, self.wantsListening, self.generation == taskGeneration else { return }
                    self.stop()
                    self.onWakeWord?()
                }
                return
            }
            if error != nil || result?.isFinal == true {
                // Recognition tasks end after silence or ~1 minute; restart while still needed.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    guard let self, self.generation == taskGeneration else { return }
                    self.tearDown()
                    self.startRecognition()
                }
            }
        }
        notify(true, "Listening for “I’m awake”")
    }

    private func tearDown() {
        generation += 1
        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
    }

    private func notify(_ listening: Bool, _ message: String?) {
        DispatchQueue.main.async { [weak self] in
            self?.onStatusChange?(listening, message)
        }
    }
}
