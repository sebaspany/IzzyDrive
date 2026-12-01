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
    /// Every frame in the PERCLOS window; openness is nil when the eyes couldn't be measured.
    private var frames: [(time: Date, openness: Float?)] = []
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

        frames.append((now, openness))
        frames.removeAll { now.timeIntervalSince($0.time) > config.windowSeconds }

        if let openness, isClosed(openness) {
            if closedSince == nil { closedSince = now }
        } else {
            closedSince = nil
        }
    }

    private func isClosed(_ openness: Float) -> Bool {
        guard let baseline, baseline > 0 else { return false }
        return openness < baseline * config.closedRatio
    }

    /// Fraction (0...1) of measured frames in the window with closed eyes, judged against the current
    /// baseline (so frames from before the baseline existed count too). Nil without a baseline or when
    /// fewer than half of the frames could be measured.
    var perclos: Float? {
        guard let baseline, baseline > 0 else { return nil }
        let known = frames.compactMap(\.openness)
        guard known.count >= 4, known.count * 2 >= frames.count else { return nil }
        return Float(known.filter(isClosed).count) / Float(known.count)
    }

    func closedDuration(at now: Date) -> TimeInterval {
        closedSince.map { now.timeIntervalSince($0) } ?? 0
    }

    mutating func reset() {
        history.removeAll()
        frames.removeAll()
        baseline = nil
        closedSince = nil
        lastOpenness = nil
    }

    /// Height / width of an eye outline (Vision landmark points in pixel coordinates), measured along
    /// the eye's own axis (its two farthest-apart points) so head tilt doesn't change it.
    static func openness(of eye: [CGPoint]) -> Float? {
        guard eye.count >= 4 else { return nil }
        var corners = (eye[0], eye[1])
        var widthSquared: CGFloat = 0
        for i in eye.indices {
            for j in eye.indices where j > i {
                let dx = eye[j].x - eye[i].x, dy = eye[j].y - eye[i].y
                if dx * dx + dy * dy > widthSquared {
                    widthSquared = dx * dx + dy * dy
                    corners = (eye[i], eye[j])
                }
            }
        }
        guard widthSquared > 0 else { return nil }
        let width = widthSquared.squareRoot()
        let axis = CGPoint(x: (corners.1.x - corners.0.x) / width, y: (corners.1.y - corners.0.y) / width)
        let offsets = eye.map { ($0.x - corners.0.x) * -axis.y + ($0.y - corners.0.y) * axis.x }
        guard let low = offsets.min(), let high = offsets.max() else { return nil }
        return Float((high - low) / width)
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
        if isLongClosure(closedFor: closedFor, config: config) { return .drowsy }
        guard model == .drowsy else { return model }
        guard let perclos else { return .drowsy }
        return perclos >= config.perclosThreshold ? .drowsy : .lowVigilant
    }

    /// Eyes have stayed closed for `longClosureSeconds`: enough for Stage 1 on its own (see `AlertEngine.ingest`).
    static func isLongClosure(closedFor: TimeInterval, config: Config) -> Bool {
        config.eyeCheckEnabled && config.longClosureSeconds > 0 && closedFor >= config.longClosureSeconds
    }
}
