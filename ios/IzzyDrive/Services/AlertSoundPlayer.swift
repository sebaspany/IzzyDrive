import AVFoundation

struct ToneSegment {
    /// Hz; 0 means silence.
    let frequency: Double
    let duration: TimeInterval
    let amplitude: Float

    static func silence(_ duration: TimeInterval) -> ToneSegment {
        ToneSegment(frequency: 0, duration: duration, amplitude: 0)
    }
}

/// Synthesised alert tones (no audio assets needed). The engine keeps running and outputs
/// silence between alerts, which keeps the background audio session alive while monitoring.
final class AlertSoundPlayer {
    static let stage1Chime = [
        ToneSegment(frequency: 880, duration: 0.15, amplitude: 0.5),
        ToneSegment(frequency: 1320, duration: 0.30, amplitude: 0.5),
    ]
    static let checkInChime = [
        ToneSegment(frequency: 660, duration: 0.18, amplitude: 0.25),
        ToneSegment(frequency: 880, duration: 0.30, amplitude: 0.25),
    ]
    static let stage2Alarm = [
        ToneSegment(frequency: 1000, duration: 0.25, amplitude: 0.9),
        .silence(0.12),
        ToneSegment(frequency: 1000, duration: 0.25, amplitude: 0.9),
        .silence(0.6),
    ]
    /// Gaps leave room for the "I'm awake" wake word to be heard.
    static let stage3Alarm = [
        ToneSegment(frequency: 1400, duration: 0.2, amplitude: 1.0),
        ToneSegment(frequency: 900, duration: 0.2, amplitude: 1.0),
        ToneSegment(frequency: 1400, duration: 0.2, amplitude: 1.0),
        ToneSegment(frequency: 900, duration: 0.2, amplitude: 1.0),
        .silence(0.9),
    ]

    /// When false, nothing is audible (the engine still runs silently).
    var isEnabled = true {
        didSet { if !isEnabled { generator?.stopAll() } }
    }

    var volume: Float = 0.9 {
        didSet { engine.mainMixerNode.outputVolume = volume }
    }

    private let engine = AVAudioEngine()
    private var generator: ToneGenerator?
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                            queue: .main) { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            self?.restartIfNeeded()
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                            queue: .main) { [weak self] _ in
            self?.restartIfNeeded()
        })
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func start() {
        if generator == nil {
            var sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
            if sampleRate <= 0 { sampleRate = 44_100 }
            guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
            let generator = ToneGenerator(sampleRate: sampleRate)
            let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
                generator.render(into: UnsafeMutableAudioBufferListPointer(audioBufferList), frameCount: Int(frameCount))
                return noErr
            }
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = volume
            self.generator = generator
        }
        restartIfNeeded()
    }

    func stop() {
        generator?.stopAll()
        engine.stop()
    }

    func playStage1Chime() { play(Self.stage1Chime) }
    func playCheckInChime() { play(Self.checkInChime) }
    func startStage2Alarm() { loop(Self.stage2Alarm) }
    func startStage3Alarm() { loop(Self.stage3Alarm) }
    func stopAlarm() { generator?.stopAll() }

    private func play(_ segments: [ToneSegment]) {
        guard isEnabled else { return }
        generator?.enqueue(segments)
    }

    private func loop(_ segments: [ToneSegment]) {
        guard isEnabled else { return }
        generator?.stopAll()
        generator?.setLoop(segments)
    }

    private func restartIfNeeded() {
        guard generator != nil, !engine.isRunning else { return }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            print("IzzyDrive: audio engine start failed: \(error)")
        }
    }
}

/// Render-thread sine generator fed with a queue of tone segments.
private final class ToneGenerator {
    private let lock = NSLock()
    private let sampleRate: Double
    private let fadeFrames: Double
    private var queue: [ToneSegment] = []
    private var loop: [ToneSegment] = []
    private var current: ToneSegment?
    private var framesTotal = 0
    private var framesRemaining = 0
    private var phase: Double = 0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        fadeFrames = max(1, sampleRate * 0.005)
    }

    func enqueue(_ segments: [ToneSegment]) {
        lock.lock()
        queue.append(contentsOf: segments)
        lock.unlock()
    }

    func setLoop(_ segments: [ToneSegment]) {
        lock.lock()
        loop = segments
        lock.unlock()
    }

    func stopAll() {
        lock.lock()
        queue.removeAll()
        loop.removeAll()
        current = nil
        framesRemaining = 0
        lock.unlock()
    }

    func render(into buffers: UnsafeMutableAudioBufferListPointer, frameCount: Int) {
        lock.lock()
        defer { lock.unlock() }
        for frame in 0..<frameCount {
            let sample = nextSample()
            for buffer in buffers {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                data[frame] = sample
            }
        }
    }

    private func nextSample() -> Float {
        if framesRemaining <= 0 { advance() }
        guard let segment = current, framesRemaining > 0 else { return 0 }
        let position = framesTotal - framesRemaining
        framesRemaining -= 1
        guard segment.frequency > 0 else { return 0 }
        let envelope = min(1, Double(position) / fadeFrames, Double(framesRemaining) / fadeFrames)
        phase += 2 * Double.pi * segment.frequency / sampleRate
        if phase > 2 * Double.pi { phase -= 2 * Double.pi }
        return Float(sin(phase) * envelope) * segment.amplitude
    }

    private func advance() {
        if queue.isEmpty, !loop.isEmpty { queue = loop }
        guard !queue.isEmpty else {
            current = nil
            framesRemaining = 0
            return
        }
        let segment = queue.removeFirst()
        current = segment
        framesTotal = max(1, Int(segment.duration * sampleRate))
        framesRemaining = framesTotal
    }
}
