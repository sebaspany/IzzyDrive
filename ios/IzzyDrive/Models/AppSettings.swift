import Combine
import Foundation

enum CheckInStyle: String, CaseIterable, Identifiable {
    case banner
    case bannerWithSound

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .banner: return "Banner only"
        case .bannerWithSound: return "Banner + soft sound"
        }
    }
}

/// User-configurable thresholds and behaviours, persisted in `UserDefaults`.
final class AppSettings: ObservableObject {
    enum Defaults {
        static let speedGateEnabled = true
        static let speedThresholdMph = 20.0
        static let useMetricUnits = false
        static let alertSoundEnabled = true
        static let alertVolume = 0.9
        static let hapticsEnabled = true
        static let wakeWordEnabled = true
        static let checkInIntervalMinutes = 20
        static let checkInStyle = CheckInStyle.bannerWithSound
        static let checkInResponseSeconds = 30
        static let keepScreenAwake = true
        static let showFaceBoxes = true
        static let inferenceFramesPerSecond = 4
        static let predictionBufferSize = 10
        static let smoothingSeconds = 3.0
        static let stage1DrowsySeconds = 3.0
        static let stage2EscalationSeconds = 6.0
        static let stage3EscalationSeconds = 8.0
        static let recoverySeconds = 3.0
        static let eyeClosureCheckEnabled = true
        static let perclosThresholdPercent = 30
        static let perclosWindowSeconds = 30
        static let eyeClosedRatioPercent = 50
        static let longClosureSeconds = 2.0
        static let faceLostWarningSeconds = 2.5
        static let facePaddingPercent = 20
        static let modelTestMode = ModelTestMode.off
    }

    private enum Key {
        static let speedGateEnabled = "speedGateEnabled"
        static let speedThresholdMph = "speedThresholdMph"
        static let useMetricUnits = "useMetricUnits"
        static let alertSoundEnabled = "alertSoundEnabled"
        static let alertVolume = "alertVolume"
        static let hapticsEnabled = "hapticsEnabled"
        static let wakeWordEnabled = "wakeWordEnabled"
        static let checkInIntervalMinutes = "checkInIntervalMinutes"
        static let checkInStyle = "checkInStyle"
        static let checkInResponseSeconds = "checkInResponseSeconds"
        static let keepScreenAwake = "keepScreenAwake"
        static let showFaceBoxes = "showFaceBoxes"
        static let inferenceFramesPerSecond = "inferenceFramesPerSecond"
        static let predictionBufferSize = "predictionBufferSize"
        static let smoothingSeconds = "smoothingSeconds"
        static let stage1DrowsySeconds = "stage1DrowsySeconds"
        static let stage2EscalationSeconds = "stage2EscalationSeconds"
        static let stage3EscalationSeconds = "stage3EscalationSeconds"
        static let recoverySeconds = "recoverySeconds"
        static let eyeClosureCheckEnabled = "eyeClosureCheckEnabled"
        static let perclosThresholdPercent = "perclosThresholdPercent"
        static let perclosWindowSeconds = "perclosWindowSeconds"
        static let eyeClosedRatioPercent = "eyeClosedRatioPercent"
        static let longClosureSeconds = "longClosureSeconds"
        static let faceLostWarningSeconds = "faceLostWarningSeconds"
        static let facePaddingPercent = "facePaddingPercent"
        static let modelTestMode = "modelTestMode"
    }

    private let defaults: UserDefaults

    // Speed gate
    @Published var speedGateEnabled: Bool { didSet { defaults.set(speedGateEnabled, forKey: Key.speedGateEnabled) } }
    @Published var speedThresholdMph: Double { didSet { defaults.set(speedThresholdMph, forKey: Key.speedThresholdMph) } }
    @Published var useMetricUnits: Bool { didSet { defaults.set(useMetricUnits, forKey: Key.useMetricUnits) } }

    // Alerts
    @Published var alertSoundEnabled: Bool { didSet { defaults.set(alertSoundEnabled, forKey: Key.alertSoundEnabled) } }
    @Published var alertVolume: Double { didSet { defaults.set(alertVolume, forKey: Key.alertVolume) } }
    @Published var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: Key.hapticsEnabled) } }
    @Published var wakeWordEnabled: Bool { didSet { defaults.set(wakeWordEnabled, forKey: Key.wakeWordEnabled) } }

    // Check-ins
    /// 0 disables periodic check-ins.
    @Published var checkInIntervalMinutes: Int { didSet { defaults.set(checkInIntervalMinutes, forKey: Key.checkInIntervalMinutes) } }
    @Published var checkInStyle: CheckInStyle { didSet { defaults.set(checkInStyle.rawValue, forKey: Key.checkInStyle) } }
    /// Seconds without a tap before a check-in escalates to Stage 1.
    @Published var checkInResponseSeconds: Int { didSet { defaults.set(checkInResponseSeconds, forKey: Key.checkInResponseSeconds) } }

    // Display
    @Published var keepScreenAwake: Bool { didSet { defaults.set(keepScreenAwake, forKey: Key.keepScreenAwake) } }
    @Published var showFaceBoxes: Bool { didSet { defaults.set(showFaceBoxes, forKey: Key.showFaceBoxes) } }

    // Detection pipeline
    @Published var inferenceFramesPerSecond: Int { didSet { defaults.set(inferenceFramesPerSecond, forKey: Key.inferenceFramesPerSecond) } }
    @Published var predictionBufferSize: Int { didSet { defaults.set(predictionBufferSize, forKey: Key.predictionBufferSize) } }
    @Published var smoothingSeconds: Double { didSet { defaults.set(smoothingSeconds, forKey: Key.smoothingSeconds) } }
    @Published var stage1DrowsySeconds: Double { didSet { defaults.set(stage1DrowsySeconds, forKey: Key.stage1DrowsySeconds) } }
    @Published var stage2EscalationSeconds: Double { didSet { defaults.set(stage2EscalationSeconds, forKey: Key.stage2EscalationSeconds) } }
    @Published var stage3EscalationSeconds: Double { didSet { defaults.set(stage3EscalationSeconds, forKey: Key.stage3EscalationSeconds) } }
    @Published var recoverySeconds: Double { didSet { defaults.set(recoverySeconds, forKey: Key.recoverySeconds) } }

    // Eye-closure check (PERCLOS)
    @Published var eyeClosureCheckEnabled: Bool { didSet { defaults.set(eyeClosureCheckEnabled, forKey: Key.eyeClosureCheckEnabled) } }
    @Published var perclosThresholdPercent: Int { didSet { defaults.set(perclosThresholdPercent, forKey: Key.perclosThresholdPercent) } }
    @Published var perclosWindowSeconds: Int { didSet { defaults.set(perclosWindowSeconds, forKey: Key.perclosWindowSeconds) } }
    @Published var eyeClosedRatioPercent: Int { didSet { defaults.set(eyeClosedRatioPercent, forKey: Key.eyeClosedRatioPercent) } }
    @Published var longClosureSeconds: Double { didSet { defaults.set(longClosureSeconds, forKey: Key.longClosureSeconds) } }
    @Published var faceLostWarningSeconds: Double { didSet { defaults.set(faceLostWarningSeconds, forKey: Key.faceLostWarningSeconds) } }
    @Published var facePaddingPercent: Int { didSet { defaults.set(facePaddingPercent, forKey: Key.facePaddingPercent) } }

    // Developer
    @Published var modelTestMode: ModelTestMode {
        didSet {
            defaults.set(modelTestMode.rawValue, forKey: Key.modelTestMode)
            DrowsinessModel.testMode.value = modelTestMode
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let d = defaults
        speedGateEnabled = d.object(forKey: Key.speedGateEnabled) as? Bool ?? Defaults.speedGateEnabled
        speedThresholdMph = d.object(forKey: Key.speedThresholdMph) as? Double ?? Defaults.speedThresholdMph
        useMetricUnits = d.object(forKey: Key.useMetricUnits) as? Bool ?? Defaults.useMetricUnits
        alertSoundEnabled = d.object(forKey: Key.alertSoundEnabled) as? Bool ?? Defaults.alertSoundEnabled
        alertVolume = d.object(forKey: Key.alertVolume) as? Double ?? Defaults.alertVolume
        hapticsEnabled = d.object(forKey: Key.hapticsEnabled) as? Bool ?? Defaults.hapticsEnabled
        wakeWordEnabled = d.object(forKey: Key.wakeWordEnabled) as? Bool ?? Defaults.wakeWordEnabled
        checkInIntervalMinutes = d.object(forKey: Key.checkInIntervalMinutes) as? Int ?? Defaults.checkInIntervalMinutes
        checkInStyle = (d.string(forKey: Key.checkInStyle)).flatMap(CheckInStyle.init(rawValue:)) ?? Defaults.checkInStyle
        checkInResponseSeconds = d.object(forKey: Key.checkInResponseSeconds) as? Int ?? Defaults.checkInResponseSeconds
        keepScreenAwake = d.object(forKey: Key.keepScreenAwake) as? Bool ?? Defaults.keepScreenAwake
        showFaceBoxes = d.object(forKey: Key.showFaceBoxes) as? Bool ?? Defaults.showFaceBoxes
        inferenceFramesPerSecond = d.object(forKey: Key.inferenceFramesPerSecond) as? Int ?? Defaults.inferenceFramesPerSecond
        predictionBufferSize = d.object(forKey: Key.predictionBufferSize) as? Int ?? Defaults.predictionBufferSize
        smoothingSeconds = d.object(forKey: Key.smoothingSeconds) as? Double ?? Defaults.smoothingSeconds
        stage1DrowsySeconds = d.object(forKey: Key.stage1DrowsySeconds) as? Double ?? Defaults.stage1DrowsySeconds
        stage2EscalationSeconds = d.object(forKey: Key.stage2EscalationSeconds) as? Double ?? Defaults.stage2EscalationSeconds
        stage3EscalationSeconds = d.object(forKey: Key.stage3EscalationSeconds) as? Double ?? Defaults.stage3EscalationSeconds
        recoverySeconds = d.object(forKey: Key.recoverySeconds) as? Double ?? Defaults.recoverySeconds
        eyeClosureCheckEnabled = d.object(forKey: Key.eyeClosureCheckEnabled) as? Bool ?? Defaults.eyeClosureCheckEnabled
        perclosThresholdPercent = d.object(forKey: Key.perclosThresholdPercent) as? Int ?? Defaults.perclosThresholdPercent
        perclosWindowSeconds = d.object(forKey: Key.perclosWindowSeconds) as? Int ?? Defaults.perclosWindowSeconds
        eyeClosedRatioPercent = d.object(forKey: Key.eyeClosedRatioPercent) as? Int ?? Defaults.eyeClosedRatioPercent
        longClosureSeconds = d.object(forKey: Key.longClosureSeconds) as? Double ?? Defaults.longClosureSeconds
        faceLostWarningSeconds = d.object(forKey: Key.faceLostWarningSeconds) as? Double ?? Defaults.faceLostWarningSeconds
        facePaddingPercent = d.object(forKey: Key.facePaddingPercent) as? Int ?? Defaults.facePaddingPercent
        modelTestMode = (d.string(forKey: Key.modelTestMode)).flatMap(ModelTestMode.init(rawValue:))
            ?? Defaults.modelTestMode
        DrowsinessModel.testMode.value = modelTestMode
    }

    var alertConfig: AlertConfig {
        AlertConfig(
            bufferSize: predictionBufferSize,
            stage1DrowsySeconds: stage1DrowsySeconds,
            stage2EscalationSeconds: stage2EscalationSeconds,
            stage3EscalationSeconds: stage3EscalationSeconds,
            recoverySeconds: recoverySeconds
        )
    }

    var eyeClosureConfig: EyeClosureConfig {
        EyeClosureConfig(windowSeconds: TimeInterval(perclosWindowSeconds),
                         closedRatio: Float(eyeClosedRatioPercent) / 100)
    }

    var evidenceConfig: DrowsinessEvidence.Config {
        DrowsinessEvidence.Config(eyeCheckEnabled: eyeClosureCheckEnabled,
                                  perclosThreshold: Float(perclosThresholdPercent) / 100,
                                  longClosureSeconds: longClosureSeconds)
    }

    var facePadding: Double { Double(facePaddingPercent) / 100 }
    var checkInsEnabled: Bool { checkInIntervalMinutes > 0 }

    func resetToDefaults() {
        speedGateEnabled = Defaults.speedGateEnabled
        speedThresholdMph = Defaults.speedThresholdMph
        useMetricUnits = Defaults.useMetricUnits
        alertSoundEnabled = Defaults.alertSoundEnabled
        alertVolume = Defaults.alertVolume
        hapticsEnabled = Defaults.hapticsEnabled
        wakeWordEnabled = Defaults.wakeWordEnabled
        checkInIntervalMinutes = Defaults.checkInIntervalMinutes
        checkInStyle = Defaults.checkInStyle
        checkInResponseSeconds = Defaults.checkInResponseSeconds
        keepScreenAwake = Defaults.keepScreenAwake
        showFaceBoxes = Defaults.showFaceBoxes
        inferenceFramesPerSecond = Defaults.inferenceFramesPerSecond
        predictionBufferSize = Defaults.predictionBufferSize
        smoothingSeconds = Defaults.smoothingSeconds
        stage1DrowsySeconds = Defaults.stage1DrowsySeconds
        stage2EscalationSeconds = Defaults.stage2EscalationSeconds
        stage3EscalationSeconds = Defaults.stage3EscalationSeconds
        recoverySeconds = Defaults.recoverySeconds
        eyeClosureCheckEnabled = Defaults.eyeClosureCheckEnabled
        perclosThresholdPercent = Defaults.perclosThresholdPercent
        perclosWindowSeconds = Defaults.perclosWindowSeconds
        eyeClosedRatioPercent = Defaults.eyeClosedRatioPercent
        longClosureSeconds = Defaults.longClosureSeconds
        faceLostWarningSeconds = Defaults.faceLostWarningSeconds
        facePaddingPercent = Defaults.facePaddingPercent
        modelTestMode = Defaults.modelTestMode
    }
}
