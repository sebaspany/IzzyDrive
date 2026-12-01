import Foundation

enum AlertStage: Int, Comparable {
    case none = 0
    case stage1
    case stage2
    case stage3

    static func < (lhs: AlertStage, rhs: AlertStage) -> Bool { lhs.rawValue < rhs.rawValue }
}

struct AlertConfig: Equatable {
    /// Number of recent (smoothed) predictions kept in the rolling buffer.
    var bufferSize = 10
    /// Seconds of continuous drowsy evidence that trigger Stage 1.
    var stage1DrowsySeconds: TimeInterval = 3
    /// Seconds in Stage 1 with a drowsy-dominated buffer before escalating to Stage 2.
    var stage2EscalationSeconds: TimeInterval = 6
    /// Seconds in Stage 2 with a drowsy-dominated buffer before escalating to Stage 3.
    var stage3EscalationSeconds: TimeInterval = 8
    /// Seconds of continuous non-drowsy evidence that dismiss Stage 1 or 2.
    var recoverySeconds: TimeInterval = 3
}

/// Three-stage alert state machine. Input is one drowsiness label per analysed frame, already
/// smoothed over time (see `PredictionSmoother`) and combined with the eye-closure check.
///
/// - Stage 1: drowsy for `stage1DrowsySeconds` without interruption, or at once on a long eye closure.
/// - Stage 2: Stage 1 has lasted `stage2EscalationSeconds` and at least half the buffer is still drowsy.
/// - Stage 3: Stage 2 has lasted `stage3EscalationSeconds` and at least half the buffer is still drowsy.
/// - Stages 1 and 2 dismiss after `recoverySeconds` of non-drowsy input.
/// - Stage 3 never auto-dismisses; only `acknowledge()` clears it.
struct AlertEngine {
    var config: AlertConfig
    private(set) var stage: AlertStage = .none
    private(set) var buffer: [DrowsinessClass] = []
    private(set) var stageEnteredAt: Date?
    /// A missed check-in (`forceStage1`) is unanswered: until `releaseHeldStage1()`, Stage 1 is the
    /// floor. Recovery and `pauseInference()` fall back to Stage 1 instead of clearing.
    private(set) var isStage1Held = false
    /// Start of the current uninterrupted run of drowsy / non-drowsy input.
    private(set) var drowsyRunStart: Date?
    private(set) var recoveredRunStart: Date?
    /// The input alone has qualified for Stage 1 (drowsy run or long eye closure) and hasn't recovered
    /// since. Keeps Stage 1 when a held check-in warning is released.
    private(set) var isStage1Earned = false
    /// Frames stopped; clocks restart when they resume so the gap doesn't count.
    private var restartClockOnNextFrame = false

    init(config: AlertConfig = AlertConfig()) {
        self.config = config
    }

    var isDrowsyDominant: Bool {
        !buffer.isEmpty && buffer.filter { $0 == .drowsy }.count * 2 >= buffer.count
    }

    func drowsyDuration(at now: Date) -> TimeInterval {
        drowsyRunStart.map { now.timeIntervalSince($0) } ?? -1
    }

    private var effectiveBufferSize: Int { max(1, config.bufferSize) }

    /// `eyesClosedLong`: the eyes have been closed for the long-closure threshold. That closure has already
    /// lasted its own duration, so it raises Stage 1 directly instead of starting the drowsy-run timer.
    @discardableResult
    mutating func ingest(_ label: DrowsinessClass, eyesClosedLong: Bool = false, at now: Date = Date()) -> AlertStage {
        if restartClockOnNextFrame {
            restartClockOnNextFrame = false
            if stageEnteredAt != nil { stageEnteredAt = now }
        }
        buffer.append(label)
        if buffer.count > effectiveBufferSize {
            buffer.removeFirst(buffer.count - effectiveBufferSize)
        }
        if label == .drowsy {
            recoveredRunStart = nil
            if drowsyRunStart == nil { drowsyRunStart = now }
        } else {
            drowsyRunStart = nil
            if recoveredRunStart == nil { recoveredRunStart = now }
        }
        if eyesClosedLong || drowsyDuration(at: now) >= max(0, config.stage1DrowsySeconds) {
            isStage1Earned = true
        } else if let recovered = recoveredRunStart,
                  now.timeIntervalSince(recovered) >= max(0, config.recoverySeconds) {
            isStage1Earned = false
        }

        switch stage {
        case .none:
            if isStage1Earned {
                enter(.stage1, at: now)
            }
        case .stage1, .stage2:
            if let recovered = recoveredRunStart,
               now.timeIntervalSince(recovered) >= max(0, config.recoverySeconds) {
                if !isStage1Held {
                    clear()
                } else if stage == .stage2 {
                    enter(.stage1, at: now)
                }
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
        if stage == .none {
            clearRuns()
            enter(.stage1, at: now)
        }
        if stage != .stage3 { isStage1Held = true }
        return stage
    }

    /// The driver answered the check-in: drop the Stage 1 floor. A held Stage 1 clears unless the
    /// input has earned Stage 1 itself and not yet recovered; then it stays as a normal Stage 1 with a
    /// fresh clock. Higher stages are untouched.
    mutating func releaseHeldStage1(at now: Date = Date()) {
        let wasHeld = isStage1Held
        isStage1Held = false
        guard stage == .stage1, wasHeld else { return }
        if isStage1Earned {
            stageEnteredAt = now
        } else {
            clear()
        }
    }

    /// Explicit acknowledgement (tap or wake word). Clears every stage, including Stage 3.
    mutating func acknowledge() {
        clear()
        clearRuns()
    }

    /// Inference paused (speed gate): forget the buffer and drop Stages 1-2. Stage 3 stays until acknowledged.
    /// An unanswered check-in keeps Stage 1; its escalation clock restarts on the next frame.
    mutating func pauseInference() {
        clearRuns()
        guard stage != .stage3 else { return }
        if isStage1Held {
            stage = .stage1
            restartClockOnNextFrame = true
        } else {
            clear()
        }
    }

    /// Frames stopped (camera interrupted, app backgrounded): forget the buffer but keep the current
    /// stage and its alarm. The escalation clock restarts on the next frame.
    mutating func suspendFrames() {
        clearRuns()
        restartClockOnNextFrame = true
    }

    mutating func reset() {
        clear()
        clearRuns()
    }

    private mutating func clearRuns() {
        buffer.removeAll()
        drowsyRunStart = nil
        recoveredRunStart = nil
        isStage1Earned = false
    }

    private mutating func enter(_ newStage: AlertStage, at now: Date) {
        stage = newStage
        stageEnteredAt = now
    }

    private mutating func clear() {
        stage = .none
        stageEnteredAt = nil
        isStage1Held = false
        restartClockOnNextFrame = false
    }
}
