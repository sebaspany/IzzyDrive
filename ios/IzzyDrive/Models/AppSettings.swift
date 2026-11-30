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
        static let inferenceFramesPerSecond = 5
        static let predictionBufferSize = 8
        static let stage1DrowsyFrames = 5
        static let stage2EscalationSeconds = 6.0
        static let stage3EscalationSeconds = 8.0
        static let recoveryFrames = 6
        static let faceLostWarningSeconds = 2.5
        static let facePaddingPercent = 20
        static let placeholderSimulation = PlaceholderSimulation.random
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
        static let stage1DrowsyFrames = "stage1DrowsyFrames"
        static let stage2EscalationSeconds = "stage2EscalationSeconds"
        static let stage3EscalationSeconds = "stage3EscalationSeconds"
        static let recoveryFrames = "recoveryFrames"
        static let faceLostWarningSeconds = "faceLostWarningSeconds"
        static let facePaddingPercent = "facePaddingPercent"
        static let placeholderSimulation = "placeholderSimulation"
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
    @Published var stage1DrowsyFrames: Int { didSet { defaults.set(stage1DrowsyFrames, forKey: Key.stage1DrowsyFrames) } }
    @Published var stage2EscalationSeconds: Double { didSet { defaults.set(stage2EscalationSeconds, forKey: Key.stage2EscalationSeconds) } }
    @Published var stage3EscalationSeconds: Double { didSet { defaults.set(stage3EscalationSeconds, forKey: Key.stage3EscalationSeconds) } }
    @Published var recoveryFrames: Int { didSet { defaults.set(recoveryFrames, forKey: Key.recoveryFrames) } }
    @Published var faceLostWarningSeconds: Double { didSet { defaults.set(faceLostWarningSeconds, forKey: Key.faceLostWarningSeconds) } }
    @Published var facePaddingPercent: Int { didSet { defaults.set(facePaddingPercent, forKey: Key.facePaddingPercent) } }

    // Developer
    @Published var placeholderSimulation: PlaceholderSimulation {
        didSet {
            defaults.set(placeholderSimulation.rawValue, forKey: Key.placeholderSimulation)
            PlaceholderModel.simulation.value = placeholderSimulation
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
        stage1DrowsyFrames = d.object(forKey: Key.stage1DrowsyFrames) as? Int ?? Defaults.stage1DrowsyFrames
        stage2EscalationSeconds = d.object(forKey: Key.stage2EscalationSeconds) as? Double ?? Defaults.stage2EscalationSeconds
        stage3EscalationSeconds = d.object(forKey: Key.stage3EscalationSeconds) as? Double ?? Defaults.stage3EscalationSeconds
        recoveryFrames = d.object(forKey: Key.recoveryFrames) as? Int ?? Defaults.recoveryFrames
        faceLostWarningSeconds = d.object(forKey: Key.faceLostWarningSeconds) as? Double ?? Defaults.faceLostWarningSeconds
        facePaddingPercent = d.object(forKey: Key.facePaddingPercent) as? Int ?? Defaults.facePaddingPercent
        placeholderSimulation = (d.string(forKey: Key.placeholderSimulation)).flatMap(PlaceholderSimulation.init(rawValue:))
            ?? Defaults.placeholderSimulation
        PlaceholderModel.simulation.value = placeholderSimulation
    }

    var alertConfig: AlertConfig {
        AlertConfig(
            bufferSize: predictionBufferSize,
            stage1DrowsyFrames: stage1DrowsyFrames,
            stage2EscalationSeconds: stage2EscalationSeconds,
            stage3EscalationSeconds: stage3EscalationSeconds,
            recoveryFrames: recoveryFrames
        )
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
        stage1DrowsyFrames = Defaults.stage1DrowsyFrames
        stage2EscalationSeconds = Defaults.stage2EscalationSeconds
        stage3EscalationSeconds = Defaults.stage3EscalationSeconds
        recoveryFrames = Defaults.recoveryFrames
        faceLostWarningSeconds = Defaults.faceLostWarningSeconds
        facePaddingPercent = Defaults.facePaddingPercent
        placeholderSimulation = Defaults.placeholderSimulation
    }
}
