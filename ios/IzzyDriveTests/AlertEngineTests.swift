import XCTest
@testable import IzzyDrive

final class AlertEngineTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    private func feed(_ engine: inout AlertEngine, _ label: DrowsinessClass, count: Int, from start: Date, step: TimeInterval = 0.2) -> Date {
        var now = start
        for _ in 0..<count {
            engine.ingest(label, at: now)
            now += step
        }
        return now
    }

    func testStage1AfterConsecutiveDrowsyFrames() {
        var engine = AlertEngine()
        var now = feed(&engine, .drowsy, count: 4, from: t0)
        XCTAssertEqual(engine.stage, .none)
        now = feed(&engine, .alert, count: 1, from: now)
        now = feed(&engine, .drowsy, count: 4, from: now)
        XCTAssertEqual(engine.stage, .none, "streak must be consecutive")
        _ = feed(&engine, .drowsy, count: 1, from: now)
        XCTAssertEqual(engine.stage, .stage1)
    }

    func testEscalatesToStage2ThenStage3() {
        var engine = AlertEngine()
        var now = feed(&engine, .drowsy, count: 5, from: t0)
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
        now = feed(&engine, .lowVigilant, count: 3, from: now)
        now = feed(&engine, .alert, count: 2, from: now)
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
        _ = feed(&engine, .drowsy, count: 5, from: t0)
        XCTAssertEqual(engine.stage, .stage1)
        engine.pauseInference()
        XCTAssertEqual(engine.stage, .none)
        XCTAssertTrue(engine.buffer.isEmpty)
    }

    func testBufferIsBounded() {
        var engine = AlertEngine(config: AlertConfig(bufferSize: 6, stage1DrowsyFrames: 3, recoveryFrames: 3))
        _ = feed(&engine, .alert, count: 20, from: t0)
        XCTAssertEqual(engine.buffer.count, 6)
    }

    func testForcedStage1FromMissedCheckIn() {
        var engine = AlertEngine()
        engine.forceStage1(at: t0)
        XCTAssertEqual(engine.stage, .stage1)
        _ = feed(&engine, .alert, count: 6, from: t0)
        XCTAssertEqual(engine.stage, .none)
    }
}
