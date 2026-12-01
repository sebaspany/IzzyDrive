import Combine
import UIKit

/// Owns a monitoring session: camera -> frame pipeline -> alert engine, plus the speed gate,
/// face-lost warning, periodic check-ins, alert sounds and wake-word acknowledgement.
/// All state is published on the main thread.
final class MonitoringController: ObservableObject {
    enum GateState: Equatable {
        case active
        case belowThreshold
        case waitingForSpeed
        /// "Pause Monitoring" tapped.
        case userPaused
    }

    private static let lastSessionKey = "lastSessionDuration"

    @Published private(set) var isMonitoring = false
    @Published private(set) var sessionStartedAt: Date?
    @Published private(set) var lastSessionDuration: TimeInterval = UserDefaults.standard.double(forKey: MonitoringController.lastSessionKey)
    @Published private(set) var isUserPaused = false
    @Published private(set) var gateState: GateState = .waitingForSpeed
    @Published private(set) var latestAnalysis: FrameAnalysis?
    @Published private(set) var recentPredictions: [DrowsinessClass] = []
    @Published private(set) var isFaceLost = false
    @Published private(set) var alertStage: AlertStage = .none
    @Published private(set) var isCheckInPending = false
    @Published private(set) var isWakeWordListening = false
    @Published private(set) var wakeWordStatus: String?
    @Published private(set) var cameraStatus: CameraManager.Status = .idle

    let camera = CameraManager()

    private let settings: AppSettings
    private let location: LocationService
    private let processor = FrameProcessor()
    private let sound = AlertSoundPlayer()
    private let wakeWord = WakeWordListener()
    private let haptics = UINotificationFeedbackGenerator()
    private var engine = AlertEngine()
    private var smoother = PredictionSmoother()
    private var eyes = EyeClosureTracker()

    /// Model output averaged over `AppSettings.smoothingSeconds`; drives the on-screen state.
    @Published private(set) var smoothedPrediction: DrowsinessPrediction?
    /// Share of the PERCLOS window with closed eyes (0...1); nil when the eyes can't be measured.
    @Published private(set) var perclos: Float?
    @Published private(set) var eyesMeasured = false
    private var tickCancellable: AnyCancellable?
    private var cancellables = Set<AnyCancellable>()

    private var inferenceActiveSince: Date?
    private var lastFaceSeenAt: Date?
    private var nextCheckInAt: Date?
    private var scheduledCheckInMinutes = 0
    /// Response time spent driving since the check-in appeared (paused time doesn't count).
    private var checkInElapsed: TimeInterval = 0
    private var checkInActiveSince: Date?
    private var checkInEscalated = false

    init(settings: AppSettings, location: LocationService) {
        self.settings = settings
        self.location = location

        camera.frameHandler = { [processor] pixelBuffer in
            processor.handle(pixelBuffer: pixelBuffer)
        }
        processor.onAnalysis = { [weak self] analysis in
            self?.handle(analysis)
        }
        wakeWord.onWakeWord = { [weak self] in
            self?.acknowledgeStage3()
        }
        wakeWord.onStatusChange = { [weak self] listening, message in
            self?.isWakeWordListening = listening
            self?.wakeWordStatus = message
        }
        camera.$status
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in self?.cameraStatusChanged(status) }
            .store(in: &cancellables)
    }

    // MARK: - Session

    func sessionDuration(at now: Date = Date()) -> TimeInterval {
        guard let sessionStartedAt else { return lastSessionDuration }
        return now.timeIntervalSince(sessionStartedAt)
    }

    func start() {
        guard !isMonitoring else { return }
        let now = Date()
        engine = AlertEngine(config: settings.alertConfig)
        resetSignals()
        isMonitoring = true
        sessionStartedAt = now
        gateState = .waitingForSpeed
        isUserPaused = false
        latestAnalysis = nil
        recentPredictions = []
        isFaceLost = false
        alertStage = .none
        isCheckInPending = false
        checkInElapsed = 0
        checkInActiveSince = nil
        checkInEscalated = false
        inferenceActiveSince = nil
        lastFaceSeenAt = nil
        scheduleNextCheckIn(from: now)

        AudioSessionManager.activate()
        sound.start()
        applySoundSettings()
        location.start()
        location.setBackgroundUpdates(true)
        if settings.wakeWordEnabled {
            // Ask up front so the permission prompt never appears on top of a Stage 3 alert.
            WakeWordListener.requestAuthorization { _ in }
        }
        processor.resetTracking()
        updateProcessorConfig()
        camera.start()
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake
        haptics.prepare()

        tickCancellable = Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] now in self?.tick(now) }
        tick(now)
    }

    func stop() {
        guard isMonitoring else { return }
        lastSessionDuration = sessionDuration()
        UserDefaults.standard.set(lastSessionDuration, forKey: Self.lastSessionKey)
        isUserPaused = false
        tickCancellable = nil
        isMonitoring = false
        updateProcessorConfig()
        camera.stop()
        wakeWord.stop()
        sound.stop()
        location.setBackgroundUpdates(false)
        AudioSessionManager.deactivate()
        UIApplication.shared.isIdleTimerDisabled = false

        engine.reset()
        resetSignals()
        alertStage = .none
        sessionStartedAt = nil
        latestAnalysis = nil
        recentPredictions = []
        isFaceLost = false
        isCheckInPending = false
    }

    // MARK: - User actions

    /// Stage 3 acknowledgement (tap on the red screen or the "I'm awake" wake word).
    func acknowledgeStage3() {
        guard alertStage == .stage3 else { return }
        engine.acknowledge()
        smoother.reset()
        recentPredictions = engine.buffer
        applyStage(.none)
        if isCheckInPending { respondToCheckIn() }
    }

    /// "Pause / Resume Monitoring": pauses inference like the speed gate. Timer, speed and a
    /// Stage 3 alert keep running.
    func togglePause() {
        guard isMonitoring else { return }
        isUserPaused.toggle()
        evaluateSpeedGate(Date())
        updateProcessorConfig()
    }

    /// "Still with me?" banner tapped.
    func respondToCheckIn() {
        isCheckInPending = false
        checkInElapsed = 0
        checkInActiveSince = nil
        checkInEscalated = false
        let previous = engine.stage
        engine.releaseHeldStage1()
        if engine.stage != previous { applyStage(engine.stage) }
        scheduleNextCheckIn(from: Date())
    }

    // MARK: - Frame results

    private func cameraStatusChanged(_ status: CameraManager.Status) {
        cameraStatus = status
        guard isMonitoring, status != .running, status != .simulated else { return }
        // No frames (interrupted / backgrounded): keep any active alarm, but drop the stale buffer so
        // the gap doesn't count toward escalation or recovery.
        engine.suspendFrames()
        resetSignals()
        recentPredictions = []
        latestAnalysis = nil
        processor.resetTracking()
    }

    private func handle(_ analysis: FrameAnalysis) {
        // Drop frames still in flight after the camera stopped.
        guard isMonitoring, gateState == .active,
              cameraStatus == .running || cameraStatus == .simulated else { return }
        latestAnalysis = analysis
        if !analysis.faces.isEmpty {
            lastFaceSeenAt = analysis.timestamp
            if isFaceLost { isFaceLost = false }
        }
        let now = analysis.timestamp
        smoother.window = settings.smoothingSeconds
        eyes.config = settings.eyeClosureConfig
        let smoothed = smoother.add(analysis.prediction, at: now)
        eyes.add(analysis.eyeOpenness, at: now)
        smoothedPrediction = smoothed
        perclos = eyes.perclos
        eyesMeasured = analysis.eyeOpenness != nil
        let closedFor = eyes.closedDuration(at: now)
        let evidence = settings.evidenceConfig
        let label = DrowsinessEvidence.label(
            model: smoothed.label,
            perclos: eyes.perclos,
            closedFor: closedFor,
            config: evidence
        )
        let eyesClosedLong = DrowsinessEvidence.isLongClosure(closedFor: closedFor, config: evidence)
        let previous = engine.stage
        let stage = engine.ingest(label, eyesClosedLong: eyesClosedLong, at: now)
        recentPredictions = engine.buffer
        if stage != previous { applyStage(stage) }
    }

    private func resetSignals() {
        smoother.reset()
        eyes.reset()
        smoothedPrediction = nil
        perclos = nil
        eyesMeasured = false
    }

    // MARK: - Periodic evaluation

    private func tick(_ now: Date) {
        guard isMonitoring else { return }
        engine.config = settings.alertConfig
        applySoundSettings()
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake
        evaluateSpeedGate(now)
        updateProcessorConfig()
        updateFaceLost(now)
        updateCheckIn(now)
    }

    private func evaluateSpeedGate(_ now: Date) {
        let newState: GateState
        if isUserPaused {
            newState = .userPaused
        } else if !settings.speedGateEnabled {
            newState = .active
        } else if let speed = location.speedMetersPerSecond {
            newState = speed * Formatting.metersPerSecondToMph >= settings.speedThresholdMph ? .active : .belowThreshold
        } else {
            newState = .waitingForSpeed
        }
        guard newState != gateState else { return }
        gateState = newState

        if newState == .active {
            inferenceActiveSince = now
            lastFaceSeenAt = nil
            processor.resetTracking()
            // The response window of a pending check-in only runs while driving.
            if isCheckInPending, !checkInEscalated { checkInActiveSince = now }
        } else {
            // Paused: drop the buffer and Stages 1-2. Stage 3 stays until acknowledged.
            inferenceActiveSince = nil
            if let since = checkInActiveSince {
                checkInElapsed += now.timeIntervalSince(since)
                checkInActiveSince = nil
            }
            engine.pauseInference()
            resetSignals()
            recentPredictions = []
            latestAnalysis = nil
            isFaceLost = false
            if engine.stage != alertStage { applyStage(engine.stage) }
        }
    }

    private func updateProcessorConfig() {
        let enabled = isMonitoring && gateState == .active
        let fps = Double(max(1, settings.inferenceFramesPerSecond))
        let padding = CGFloat(settings.facePadding)
        processor.config.mutate {
            $0.isEnabled = enabled
            $0.minInterval = 1 / fps
            $0.padding = padding
        }
    }

    private func updateFaceLost(_ now: Date) {
        guard gateState == .active, cameraStatus == .running || cameraStatus == .simulated, let activeSince = inferenceActiveSince else {
            if isFaceLost { isFaceLost = false }
            return
        }
        let reference = max(lastFaceSeenAt ?? activeSince, activeSince)
        let lost = now.timeIntervalSince(reference) > settings.faceLostWarningSeconds
        if lost != isFaceLost { isFaceLost = lost }
    }

    private func scheduleNextCheckIn(from now: Date) {
        scheduledCheckInMinutes = settings.checkInIntervalMinutes
        nextCheckInAt = settings.checkInsEnabled
            ? now.addingTimeInterval(TimeInterval(settings.checkInIntervalMinutes) * 60)
            : nil
    }

    private func updateCheckIn(_ now: Date) {
        if isCheckInPending, !settings.checkInsEnabled {
            // Check-ins turned off while one was pending: cancel it (and any Stage 1 it raised).
            respondToCheckIn()
            return
        }
        if isCheckInPending {
            if !checkInEscalated, let since = checkInActiveSince,
               checkInElapsed + now.timeIntervalSince(since) >= TimeInterval(settings.checkInResponseSeconds) {
                // No response: escalate to Stage 1. The banner stays until tapped.
                checkInEscalated = true
                let previous = engine.stage
                if engine.forceStage1(at: now) != previous { applyStage(engine.stage) }
            }
            return
        }
        if settings.checkInIntervalMinutes != scheduledCheckInMinutes {
            scheduleNextCheckIn(from: now)
        }
        // Check-ins wait while inference is paused (e.g. stopped at a light).
        guard let due = nextCheckInAt, now >= due, gateState == .active else { return }
        isCheckInPending = true
        checkInElapsed = 0
        checkInActiveSince = now
        checkInEscalated = false
        if settings.checkInStyle == .bannerWithSound { sound.playCheckInChime() }
        if settings.hapticsEnabled { haptics.notificationOccurred(.warning) }
    }

    // MARK: - Alert side effects

    private func applySoundSettings() {
        let wasEnabled = sound.isEnabled
        sound.isEnabled = settings.alertSoundEnabled
        sound.volume = Float(settings.alertVolume)
        if !wasEnabled, sound.isEnabled {
            // Re-arm a repeating alarm that was silenced while sound was off.
            if alertStage == .stage2 { sound.startStage2Alarm() }
            if alertStage == .stage3 { sound.startStage3Alarm() }
        }
    }

    private func applyStage(_ stage: AlertStage) {
        alertStage = stage
        switch stage {
        case .none:
            sound.stopAlarm()
            wakeWord.stop()
        case .stage1:
            sound.stopAlarm()
            sound.playStage1Chime()
            if settings.hapticsEnabled { haptics.notificationOccurred(.warning) }
        case .stage2:
            sound.startStage2Alarm()
            if settings.hapticsEnabled { haptics.notificationOccurred(.error) }
        case .stage3:
            sound.startStage3Alarm()
            if settings.hapticsEnabled { haptics.notificationOccurred(.error) }
            startWakeWordIfNeeded()
        }
    }

    private func startWakeWordIfNeeded() {
        guard settings.wakeWordEnabled else {
            wakeWordStatus = nil
            return
        }
        WakeWordListener.requestAuthorization { [weak self] granted in
            guard let self, self.alertStage == .stage3 else { return }
            if granted {
                self.wakeWord.start()
            } else {
                self.wakeWordStatus = "Wake word needs microphone + speech permission – tap to acknowledge"
            }
        }
    }
}
