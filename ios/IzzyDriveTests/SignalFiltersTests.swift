import CoreGraphics
import XCTest
@testable import IzzyDrive

final class SignalFiltersTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    // MARK: PredictionSmoother

    func testSmootherFollowsTrendNotSingleFrame() {
        var smoother = PredictionSmoother(window: 3)
        smoother.add(DrowsinessPrediction(label: .alert, confidence: 0.9), at: t0)
        smoother.add(DrowsinessPrediction(label: .alert, confidence: 0.8), at: t0 + 1)
        let result = smoother.add(DrowsinessPrediction(label: .drowsy, confidence: 0.95), at: t0 + 2)
        XCTAssertEqual(result.label, .alert)
        XCTAssertEqual(result.probabilities.values.reduce(0, +), 1, accuracy: 0.001)
    }

    func testSmootherDropsSamplesOutsideWindow() {
        var smoother = PredictionSmoother(window: 3)
        smoother.add(DrowsinessPrediction(label: .alert, confidence: 0.9), at: t0)
        let result = smoother.add(DrowsinessPrediction(label: .drowsy, confidence: 0.7), at: t0 + 10)
        XCTAssertEqual(result.label, .drowsy)
        XCTAssertEqual(result.confidence, 0.7, accuracy: 0.001)
        smoother.reset()
        XCTAssertNil(smoother.smoothed)
    }

    func testZeroWindowPassesFramesThrough() {
        var smoother = PredictionSmoother(window: 0)
        smoother.add(DrowsinessPrediction(label: .alert, confidence: 0.9), at: t0)
        XCTAssertEqual(smoother.add(DrowsinessPrediction(label: .drowsy, confidence: 0.6), at: t0 + 0.25).label, .drowsy)
    }

    // MARK: EyeClosureTracker

    private func feed(_ tracker: inout EyeClosureTracker, _ openness: Float?, count: Int, from start: Date) -> Date {
        var now = start
        for _ in 0..<count {
            tracker.add(openness, at: now)
            now += 0.25
        }
        return now
    }

    func testPerclosAgainstOwnBaseline() {
        var tracker = EyeClosureTracker()
        var now = feed(&tracker, 0.3, count: 10, from: t0)
        XCTAssertEqual(tracker.baseline ?? 0, 0.3, accuracy: 0.001)
        XCTAssertEqual(tracker.perclos ?? -1, 0, accuracy: 0.001, "open eyes against own baseline")
        now = feed(&tracker, 0.1, count: 10, from: now)
        // 7 samples before the baseline existed are unknown; 3 open, 10 closed.
        XCTAssertEqual(tracker.perclos ?? -1, 10.0 / 13.0, accuracy: 0.001)
        XCTAssertEqual(tracker.closedDuration(at: now - 0.25), 2.25, accuracy: 0.001)
    }

    func testOpeningEyesEndsClosure() {
        var tracker = EyeClosureTracker()
        var now = feed(&tracker, 0.3, count: 10, from: t0)
        now = feed(&tracker, 0.05, count: 4, from: now)
        XCTAssertGreaterThan(tracker.closedDuration(at: now), 0)
        now = feed(&tracker, 0.3, count: 1, from: now)
        XCTAssertEqual(tracker.closedDuration(at: now), 0)
    }

    func testNoBaselineUntilEnoughSamples() {
        var tracker = EyeClosureTracker()
        _ = feed(&tracker, 0.3, count: 7, from: t0)
        XCTAssertNil(tracker.baseline)
        XCTAssertNil(tracker.perclos)
    }

    func testMissingMeasurementsGiveNoPerclos() {
        var tracker = EyeClosureTracker()
        var now = feed(&tracker, 0.3, count: 10, from: t0)
        now = feed(&tracker, nil, count: 20, from: now)
        XCTAssertNil(tracker.perclos, "mostly unmeasurable eyes must not read as open")
        XCTAssertEqual(tracker.closedDuration(at: now), 0)
        tracker.reset()
        XCTAssertNil(tracker.baseline)
    }

    func testOpennessOfEyeOutline() {
        let eye = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 3), CGPoint(x: 0, y: 3)]
        XCTAssertEqual(EyeClosureTracker.openness(of: eye) ?? 0, 0.3, accuracy: 0.001)
        XCTAssertNil(EyeClosureTracker.openness(of: Array(eye.prefix(3))))
    }

    // MARK: DrowsinessEvidence

    func testEyeCheckOffUsesModel() {
        let config = DrowsinessEvidence.Config(eyeCheckEnabled: false)
        XCTAssertEqual(DrowsinessEvidence.label(model: .drowsy, perclos: 0, closedFor: 0, config: config), .drowsy)
        XCTAssertEqual(DrowsinessEvidence.label(model: .alert, perclos: 1, closedFor: 10, config: config), .alert)
    }

    func testEyeCheckConfirmsOrVetoesModel() {
        let config = DrowsinessEvidence.Config(eyeCheckEnabled: true, perclosThreshold: 0.3, longClosureSeconds: 2)
        XCTAssertEqual(DrowsinessEvidence.label(model: .drowsy, perclos: 0.1, closedFor: 0, config: config), .lowVigilant)
        XCTAssertEqual(DrowsinessEvidence.label(model: .drowsy, perclos: 0.4, closedFor: 0, config: config), .drowsy)
        XCTAssertEqual(DrowsinessEvidence.label(model: .drowsy, perclos: nil, closedFor: 0, config: config), .drowsy,
                       "unmeasurable eyes fall back to the model")
        XCTAssertEqual(DrowsinessEvidence.label(model: .alert, perclos: 0.9, closedFor: 0, config: config), .alert)
    }

    func testLongClosureAlertsOnItsOwn() {
        let config = DrowsinessEvidence.Config(eyeCheckEnabled: true, perclosThreshold: 0.3, longClosureSeconds: 2)
        XCTAssertEqual(DrowsinessEvidence.label(model: .alert, perclos: 0, closedFor: 2.5, config: config), .drowsy)
        XCTAssertEqual(DrowsinessEvidence.label(model: .alert, perclos: 0, closedFor: 1, config: config), .alert)
        let off = DrowsinessEvidence.Config(eyeCheckEnabled: true, perclosThreshold: 0.3, longClosureSeconds: 0)
        XCTAssertEqual(DrowsinessEvidence.label(model: .alert, perclos: 0, closedFor: 5, config: off), .alert)
    }
}
