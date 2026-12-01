import CoreGraphics
import XCTest
@testable import IzzyDrive

final class FaceSelectionTests: XCTestCase {
    func testPicksLargestMostCenteredFace() {
        let small = CGRect(x: 0.05, y: 0.05, width: 0.1, height: 0.1)
        let big = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
        XCTAssertEqual(FaceSelection.primaryFace(in: [small, big], previous: nil), big)
    }

    func testStaysLockedOnPreviousFace() {
        let previous = CGRect(x: 0.05, y: 0.4, width: 0.2, height: 0.2)
        let moved = CGRect(x: 0.07, y: 0.41, width: 0.2, height: 0.2)
        let centered = CGRect(x: 0.35, y: 0.35, width: 0.3, height: 0.3)
        XCTAssertEqual(FaceSelection.primaryFace(in: [centered, moved], previous: previous), moved)
    }

    func testNoFaces() {
        XCTAssertNil(FaceSelection.primaryFace(in: [], previous: nil))
    }

    func testPaddedCropKeepsBottomLeftOriginAndIsClamped() {
        let box = CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.25)
        let crop = FaceSelection.paddedCropRect(for: box, imageSize: CGSize(width: 1000, height: 2000), padding: 0.2)
        XCTAssertNotNil(crop)
        guard let crop else { return }
        XCTAssertEqual(crop.minX, 150, accuracy: 0.5)
        XCTAssertEqual(crop.width, 700, accuracy: 0.5)
        XCTAssertEqual(crop.minY, 900, accuracy: 0.5)
        XCTAssertEqual(crop.height, 700, accuracy: 0.5)

        let edge = CGRect(x: 0.9, y: 0.9, width: 0.2, height: 0.2)
        let clamped = FaceSelection.paddedCropRect(for: edge, imageSize: CGSize(width: 100, height: 100), padding: 0.2)
        XCTAssertNotNil(clamped)
        XCTAssertLessThanOrEqual(clamped?.maxX ?? .infinity, 100)
        XCTAssertGreaterThanOrEqual(clamped?.minY ?? -1, 0)
    }

    func testLabelsMatchTrainingClasses() {
        XCTAssertEqual(DrowsinessClass.allCases.map(\.rawValue), ["alert", "low_vigilant", "drowsy"])
    }

    func testTrainingAlignedBoxShrinksAndShiftsDown() {
        let box = FaceSelection.trainingAlignedBox(CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4))
        XCTAssertEqual(box.width, 0.4 * 0.956, accuracy: 0.0001)
        XCTAssertEqual(box.midX, 0.4, accuracy: 0.0001)
        XCTAssertEqual(box.midY, 0.4 - 0.4 * 0.016, accuracy: 0.0001)
    }
}
