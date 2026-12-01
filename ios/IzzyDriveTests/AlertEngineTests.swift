import XCTest
@testable import IzzyDrive

final class AlertEngineTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    private func feed(_ engine: inout AlertEngine, _ label: DrowsinessClass, count: Int, from start: Date, step: TimeInterval = 0.25) -> Date {
        var now = start
        for _ in 0..<count {
            engine.ingest(label, at: now)
            now += step
        }
        return now
    }

    func testStage1AfterSustainedDrowsySeconds() {
        var engine = AlertEngine()
        var now = feed(&engine, .drowsy, count: 12, from: t0)
        XCTAssertEqual(engine.stage, .none, "2.75 s of drowsy is not enough")
        now = feed(&engine, .alert, count: 1, from: now)
        now = feed(&engine, .drowsy, count: 12, from: now)
        XCTAssertEqual(engine.stage, .none, "the drowsy run must be uninterrupted")
        _ = feed(&engine, .drowsy, count: 1, from: now)
        XCTAssertEqual(engine.stage, .stage1)
    }

    func testEscalatesToStage2ThenStage3() {
        var engine = AlertEngine()
        var now = feed(&engine, .drowsy, count: 13, from: t0)
        XCTAssertEqual(engine.stage, .stage1)
        now = feed(&engine, .drowsy, count: 30, from: now)
        XCTAssertEqual(engine.stage, .stage2)
        now = feed(&engine, .drowsy, count: 40, from: now)
        XCTAssertEqual(engine.stage, .stage3)
        XCTAssertGreaterThan(now, t0)
    }

    func testStage1And2AutoDismissOnRecovery() {
        var engine = AlertEngine()
        var now = feed(&engine, .drowsy, count: 40, from: t0)
        XCTAssertEqual(engine.stage, .stage2)
        now = feed(&engine, .lowVigilant, count: 6, from: now)
        now = feed(&engine, .alert, count: 6, from: now)
        XCTAssertEqual(engine.stage, .stage2)
        _ = feed(&engine, .alert, count: 1, from: now)
        XCTAssertEqual(engine.stage, .none)
    }

    func testStage3RequiresAcknowledgement() {
        var engine = AlertEngine()
        var now = feed(&engine, .drowsy, count: 80, from: t0)
        XCTAssertEqual(engine.stage, .stage3)
        now = feed(&engine, .alert, count: 50, from: now)
        XCTAssertEqual(engine.stage, .stage3)
        engine.pauseInference()
        XCTAssertEqual(engine.stage, .stage3)
        engine.acknowledge()
        XCTAssertEqual(engine.stage, .none)
        XCTAssertTrue(engine.buffer.isEmpty)
        _ = feed(&engine, .drowsy, count: 4, from: now)
        XCTAssertEqual(engine.stage, .none)
    }

    func testPauseClearsStage1And2() {
        var engine = AlertEngine()
        _ = feed(&engine, .drowsy, count: 13, from: t0)
        XCTAssertEqual(engine.stage, .stage1)
        engine.pauseInference()
        XCTAssertEqual(engine.stage, .none)
        XCTAssertTrue(engine.buffer.isEmpty)
    }

    func testBufferIsBounded() {
        var engine = AlertEngine(config: AlertConfig(bufferSize: 6, stage1DrowsySeconds: 1, recoverySeconds: 1))
        _ = feed(&engine, .alert, count: 20, from: t0)
        XCTAssertEqual(engine.buffer.count, 6)
    }

    func testMissedCheckInStage1HoldsUntilReleased() {
        var engine = AlertEngine()
        let now = feed(&engine, .alert, count: 8, from: t0)
        engine.forceStage1(at: now)
        XCTAssertEqual(engine.stage, .stage1)
        XCTAssertTrue(engine.buffer.isEmpty)
        _ = feed(&engine, .alert, count: 20, from: now)
        XCTAssertEqual(engine.stage, .stage1, "recovery frames must not clear a missed check-in")
        engine.pauseInference()
        XCTAssertEqual(engine.stage, .stage1)
        engine.releaseHeldStage1()
        XCTAssertEqual(engine.stage, .none)
    }

    func testCheckInReplyKeepsDrowsyStage1() {
        var engine = AlertEngine()
        _ = feed(&engine, .drowsy, count: 13, from: t0)
        XCTAssertEqual(engine.stage, .stage1)
        engine.releaseHeldStage1()
        XCTAssertEqual(engine.stage, .stage1)
        XCTAssertNotNil(engine.stageEnteredAt)
    }

    func testHeldStage1ClockRestartsWhenFramesResume() {
        var engine = AlertEngine()
        engine.forceStage1(at: t0)
        engine.pauseInference()
        let resumed = t0.addingTimeInterval(600)
        engine.ingest(.drowsy, at: resumed)
        XCTAssertEqual(engine.stage, .stage1, "time spent paused must not count toward Stage 2")
        _ = feed(&engine, .drowsy, count: 40, from: resumed)
        XCTAssertEqual(engine.stage, .stage2)
    }

    func testUnansweredCheckInFallsBackToStage1() {
        var engine = AlertEngine()
        engine.forceStage1(at: t0)
        var now = feed(&engine, .drowsy, count: 40, from: t0)
        XCTAssertEqual(engine.stage, .stage2)
        now = feed(&engine, .alert, count: 14, from: now)
        XCTAssertEqual(engine.stage, .stage1)
        _ = feed(&engine, .drowsy, count: 40, from: now)
        XCTAssertEqual(engine.stage, .stage2)
        engine.pauseInference()
        XCTAssertEqual(engine.stage, .stage1)
        engine.releaseHeldStage1()
        XCTAssertEqual(engine.stage, .none)
    }

    func testMissedCheckInDuringDrowsyStage1IsHeld() {
        var engine = AlertEngine()
        let now = feed(&engine, .drowsy, count: 13, from: t0)
        engine.forceStage1(at: now)
        _ = feed(&engine, .alert, count: 14, from: now)
        XCTAssertEqual(engine.stage, .stage1)
    }

    func testSuspendFramesKeepsAlarm() {
        var engine = AlertEngine()
        let now = feed(&engine, .drowsy, count: 40, from: t0)
        XCTAssertEqual(engine.stage, .stage2)
        engine.suspendFrames()
        XCTAssertEqual(engine.stage, .stage2)
        XCTAssertTrue(engine.buffer.isEmpty)
        engine.ingest(.drowsy, at: now.addingTimeInterval(600))
        XCTAssertEqual(engine.stage, .stage2, "time without frames must not count toward Stage 3")
    }

    func testCheckInReplyDuringDrowsyStage1KeepsWarning() {
        var engine = AlertEngine()
        let now = feed(&engine, .drowsy, count: 13, from: t0)
        engine.forceStage1(at: now)
        engine.releaseHeldStage1(at: now)
        XCTAssertEqual(engine.stage, .stage1)
        XCTAssertFalse(engine.isStage1Held)
        _ = feed(&engine, .alert, count: 13, from: now)
        XCTAssertEqual(engine.stage, .none)
    }

    func testCheckInReplyWithoutDrowsyStreakClears() {
        var engine = AlertEngine()
        engine.forceStage1(at: t0)
        var now = t0
        for label in [DrowsinessClass.drowsy, .alert, .drowsy, .drowsy, .alert, .drowsy] {
            engine.ingest(label, at: now)
            now += 0.2
        }
        XCTAssertTrue(engine.isDrowsyDominant)
        engine.releaseHeldStage1(at: now)
        XCTAssertEqual(engine.stage, .none)
    }

    func testIsolatedAlertFrameDoesNotClearStage1() {
        var engine = AlertEngine()
        var now = feed(&engine, .drowsy, count: 13, from: t0)
        now = feed(&engine, .alert, count: 1, from: now)
        now = feed(&engine, .drowsy, count: 2, from: now)
        XCTAssertEqual(engine.stage, .stage1)
        XCTAssertGreaterThan(now, t0)
    }

    func testLongEyeClosureRaisesStage1AtThresholdAndRecoversNormally() {
        var engine = AlertEngine()
        let evidence = DrowsinessEvidence.Config(eyeCheckEnabled: true, perclosThreshold: 0.3, longClosureSeconds: 2)
        // Model says alert throughout; eyes close at t0 and reopen after 3 s.
        func frame(at now: Date, closedFor: TimeInterval) {
            let label = DrowsinessEvidence.label(model: .alert, perclos: 0.1, closedFor: closedFor, config: evidence)
            let long = DrowsinessEvidence.isLongClosure(closedFor: closedFor, config: evidence)
            engine.ingest(label, eyesClosedLong: long, at: now)
        }
        var now = t0
        while now < t0 + 2 {
            frame(at: now, closedFor: now.timeIntervalSince(t0))
            XCTAssertEqual(engine.stage, .none, "closure shorter than the threshold")
            now += 0.25
        }
        frame(at: now, closedFor: 2)
        XCTAssertEqual(engine.stage, .stage1, "Stage 1 as soon as the closure reaches its threshold")
        XCTAssertFalse(engine.isStage1Held, "a long closure is an ordinary Stage 1, not a missed check-in")
        now += 0.25
        while now < t0 + 3 {
            frame(at: now, closedFor: now.timeIntervalSince(t0))
            now += 0.25
        }
        let reopened = now
        while now < reopened + 3 {
            frame(at: now, closedFor: 0)
            XCTAssertEqual(engine.stage, .stage1, "reopening the eyes doesn't drop the warning at once")
            now += 0.25
        }
        frame(at: now, closedFor: 0)
        XCTAssertEqual(engine.stage, .none, "normal recovery after recoverySeconds")
    }

    func testCheckInReplyAfterLongEyeClosureKeepsWarningUntilRecovery() {
        var engine = AlertEngine()
        engine.forceStage1(at: t0)
        var now = t0
        // Eyes closed long enough for Stage 1 on their own, then reopened for 1 s.
        engine.ingest(.drowsy, eyesClosedLong: true, at: now)
        now = feed(&engine, .alert, count: 4, from: now + 0.25)
        engine.releaseHeldStage1(at: now)
        XCTAssertEqual(engine.stage, .stage1, "the closure still warrants Stage 1 after the check-in reply")
        XCTAssertFalse(engine.isStage1Held)
        now = feed(&engine, .alert, count: 8, from: now)
        XCTAssertEqual(engine.stage, .stage1)
        _ = feed(&engine, .alert, count: 1, from: now)
        XCTAssertEqual(engine.stage, .none, "normal recovery after recoverySeconds")
    }
}
