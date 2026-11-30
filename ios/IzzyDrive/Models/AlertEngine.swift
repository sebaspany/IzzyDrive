import Foundation

enum AlertStage: Int, Comparable {
    case none = 0
    case stage1
    case stage2
    case stage3

    static func < (lhs: AlertStage, rhs: AlertStage) -> Bool { lhs.rawValue < rhs.rawValue }
}

struct AlertConfig: Equatable {
    /// Number of recent predictions kept in the rolling buffer.
    var bufferSize = 8
    /// Consecutive `drowsy` predictions that trigger Stage 1.
    var stage1DrowsyFrames = 5
    /// Seconds in Stage 1 with a drowsy-dominated buffer before escalating to Stage 2.
    var stage2EscalationSeconds: TimeInterval = 6
    /// Seconds in Stage 2 with a drowsy-dominated buffer before escalating to Stage 3.
    var stage3EscalationSeconds: TimeInterval = 8
    /// Consecutive `alert` / `low_vigilant` predictions that dismiss Stage 1 or 2.
    var recoveryFrames = 6
}

/// Three-stage alert state machine driven by a rolling buffer of predictions.
///
/// - Stage 1: `stage1DrowsyFrames` consecutive drowsy predictions.
/// - Stage 2: Stage 1 has lasted `stage2EscalationSeconds` and at least half the buffer is still drowsy.
/// - Stage 3: Stage 2 has lasted `stage3EscalationSeconds` and at least half the buffer is still drowsy.
/// - Stages 1 and 2 dismiss after `recoveryFrames` consecutive non-drowsy predictions.
/// - Stage 3 never auto-dismisses; only `acknowledge()` clears it.
struct AlertEngine {
    var config: AlertConfig
    private(set) var stage: AlertStage = .none
    private(set) var buffer: [DrowsinessClass] = []
    private(set) var stageEnteredAt: Date?

    init(config: AlertConfig = AlertConfig()) {
        self.config = config
    }

    var trailingDrowsyCount: Int { buffer.reversed().prefix { $0 == .drowsy }.count }
    var trailingRecoveredCount: Int { buffer.reversed().prefix { $0 != .drowsy }.count }
    var isDrowsyDominant: Bool {
        !buffer.isEmpty && buffer.filter { $0 == .drowsy }.count * 2 >= buffer.count
    }

    private var effectiveBufferSize: Int { max(1, config.bufferSize) }
    private var stage1Threshold: Int { min(max(1, config.stage1DrowsyFrames), effectiveBufferSize) }
    private var recoveryThreshold: Int { min(max(1, config.recoveryFrames), effectiveBufferSize) }

    @discardableResult
    mutating func ingest(_ label: DrowsinessClass, at now: Date = Date()) -> AlertStage {
        buffer.append(label)
        if buffer.count > effectiveBufferSize {
            buffer.removeFirst(buffer.count - effectiveBufferSize)
        }

        switch stage {
        case .none:
            if trailingDrowsyCount >= stage1Threshold {
                enter(.stage1, at: now)
            }
        case .stage1, .stage2:
            if trailingRecoveredCount >= recoveryThreshold {
                clear()
            } else if isDrowsyDominant, let enteredAt = stageEnteredAt {
                let escalateAfter = stage == .stage1 ? config.stage2EscalationSeconds : config.stage3EscalationSeconds
                if now.timeIntervalSince(enteredAt) >= escalateAfter {
                    enter(stage == .stage1 ? .stage2 : .stage3, at: now)
                }
            }
        case .stage3:
            break
        }
        return stage
    }

    /// Raise Stage 1 without drowsy predictions (e.g. a missed check-in).
    @discardableResult
    mutating func forceStage1(at now: Date = Date()) -> AlertStage {
        if stage == .none { enter(.stage1, at: now) }
        return stage
    }

    /// Dismiss Stage 1 only (e.g. the driver answered a check-in). Higher stages are untouched.
    mutating func dismissStage1() {
        if stage == .stage1 { clear() }
    }

    /// Explicit acknowledgement (tap or wake word). Clears every stage, including Stage 3.
    mutating func acknowledge() {
        clear()
        buffer.removeAll()
    }

    /// Inference paused (speed gate): forget the buffer and drop Stages 1-2. Stage 3 stays until acknowledged.
    mutating func pauseInference() {
        buffer.removeAll()
        if stage != .stage3 { clear() }
    }

    mutating func reset() {
        clear()
        buffer.removeAll()
    }

    private mutating func enter(_ newStage: AlertStage, at now: Date) {
        stage = newStage
        stageEnteredAt = now
    }

    private mutating func clear() {
        stage = .none
        stageEnteredAt = nil
    }
}
