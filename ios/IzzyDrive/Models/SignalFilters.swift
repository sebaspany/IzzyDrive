import CoreGraphics
import Foundation

/// Averages the model's class probabilities over the last `window` seconds, so the displayed state
/// and the alert input follow the trend instead of single frames.
struct PredictionSmoother {
    var window: TimeInterval
    private var samples: [(time: Date, probabilities: [DrowsinessClass: Float])] = []

    init(window: TimeInterval = 3) {
        self.window = window
    }

    @discardableResult
    mutating func add(_ prediction: DrowsinessPrediction, at now: Date) -> DrowsinessPrediction {
        samples.append((now, prediction.probabilities))
        samples.removeAll { now.timeIntervalSince($0.time) > max(0, window) }
        return smoothed ?? prediction
    }

    var smoothed: DrowsinessPrediction? {
        guard !samples.isEmpty else { return nil }
        var mean: [DrowsinessClass: Float] = [:]
        for label in DrowsinessClass.allCases {
            mean[label] = samples.reduce(0) { $0 + ($1.probabilities[label] ?? 0) } / Float(samples.count)
        }
        let top = DrowsinessClass.allCases.max { (mean[$0] ?? 0) < (mean[$1] ?? 0) } ?? .alert
        return DrowsinessPrediction(label: top, probabilities: mean)
    }

    mutating func reset() {
        samples.removeAll()
    }
}

struct EyeClosureConfig: Equatable {
    /// PERCLOS window: share of time the eyes were closed over the last `windowSeconds`.
    var windowSeconds: TimeInterval = 30
    /// An eye counts as closed when its openness is below this fraction of the driver's open-eye baseline.
    var closedRatio: Float = 0.5
    /// The open-eye baseline is the 90th percentile of openness over this many seconds.
    var baselineSeconds: TimeInterval = 60
    var minBaselineSamples = 8
}

/// Tracks eye openness from Vision face landmarks and derives PERCLOS and the current closure length.
/// Openness is relative to the driver's own open-eye baseline, so it works with any eye shape.
struct EyeClosureTracker {
    var config: EyeClosureConfig
    private var history: [(time: Date, openness: Float)] = []
    private var states: [(time: Date, closed: Bool?)] = []
    private(set) var baseline: Float?
    private(set) var closedSince: Date?
    private(set) var lastOpenness: Float?

    init(config: EyeClosureConfig = EyeClosureConfig()) {
        self.config = config
    }

    /// `openness` is nil when no eyes could be measured (no face, sunglasses, looking away).
    mutating func add(_ openness: Float?, at now: Date) {
        lastOpenness = openness
        if let openness {
            history.append((now, openness))
        }
        history.removeAll { now.timeIntervalSince($0.time) > config.baselineSeconds }
        if history.count >= config.minBaselineSamples {
            let sorted = history.map(\.openness).sorted()
            baseline = sorted[min(sorted.count - 1, Int(Float(sorted.count - 1) * 0.9))]
        } else {
            baseline = nil
        }

        var closed: Bool?
        if let openness, let baseline, baseline > 0 {
            closed = openness < baseline * config.closedRatio
        }
        states.append((now, closed))
        states.removeAll { now.timeIntervalSince($0.time) > config.windowSeconds }

        if closed == true {
            if closedSince == nil { closedSince = now }
        } else {
            closedSince = nil
        }
    }

    /// Fraction (0...1) of measured samples in the window with closed eyes, or nil when fewer than
    /// half of the samples could be measured.
    var perclos: Float? {
        let known = states.compactMap(\.closed)
        guard known.count >= 4, known.count * 2 >= states.count else { return nil }
        return Float(known.filter { $0 }.count) / Float(known.count)
    }

    func closedDuration(at now: Date) -> TimeInterval {
        closedSince.map { now.timeIntervalSince($0) } ?? 0
    }

    mutating func reset() {
        history.removeAll()
        states.removeAll()
        baseline = nil
        closedSince = nil
        lastOpenness = nil
    }

    /// Height / width of an eye outline (Vision landmark points in pixel coordinates).
    static func openness(of eye: [CGPoint]) -> Float? {
        guard eye.count >= 4,
              let minX = eye.map(\.x).min(), let maxX = eye.map(\.x).max(),
              let minY = eye.map(\.y).min(), let maxY = eye.map(\.y).max(),
              maxX - minX > 0 else { return nil }
        return Float((maxY - minY) / (maxX - minX))
    }
}

/// Combines the smoothed model output with the eye-closure check into the label fed to `AlertEngine`.
enum DrowsinessEvidence {
    struct Config: Equatable {
        var eyeCheckEnabled = true
        /// PERCLOS (0...1) at or above which drowsy model output is confirmed.
        var perclosThreshold: Float = 0.3
        /// Eyes closed this long count as drowsy on their own (0 = off).
        var longClosureSeconds: TimeInterval = 2
    }

    /// - Eye check off: the smoothed model label.
    /// - Eye check on: drowsy only when the model says drowsy and PERCLOS confirms it, or the eyes have
    ///   been closed for `longClosureSeconds`. Model-drowsy without eye confirmation becomes
    ///   `lowVigilant`. When the eyes can't be measured (PERCLOS nil) the model label is used alone.
    static func label(model: DrowsinessClass, perclos: Float?, closedFor: TimeInterval, config: Config) -> DrowsinessClass {
        guard config.eyeCheckEnabled else { return model }
        if config.longClosureSeconds > 0, closedFor >= config.longClosureSeconds { return .drowsy }
        guard model == .drowsy else { return model }
        guard let perclos else { return .drowsy }
        return perclos >= config.perclosThreshold ? .drowsy : .lowVigilant
    }
}
