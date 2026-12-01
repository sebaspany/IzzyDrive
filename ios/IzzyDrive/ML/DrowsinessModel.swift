import CoreGraphics
import CoreML
import Foundation
import Vision

// =====================================================================================
// MARK: - CORE ML INTEGRATION
// =====================================================================================
//
// `runDrowsinessModel(image:)` runs the trained classifier on every analysed frame.
//
// Model contract (from training/train.py):
//   - input  "image": 224x224 RGB, pixel values 0...255 (ImageNet normalisation is built in)
//   - output classLabel: "alert" | "low_vigilant" | "drowsy" (+ per-class probabilities)
//
// The "Compile Core ML model" build phase compiles models/IzzyDrive.mlmodel with
// `xcrun coremlcompiler` and bundles IzzyDrive.mlmodelc. Don't also drag the model into the
// Xcode project: the generated `IzzyDrive` class would clash with the app module name, and
// the bundle would contain two copies.
//
// The function is called on the camera's video queue, never on the main thread.
// =====================================================================================

/// Classifies the padded face crop (or the full frame when no face was detected).
/// `image` is already upright and un-mirrored (see CameraManager), so Vision uses `.up`.
func runDrowsinessModel(image: CGImage) -> DrowsinessPrediction {
    switch DrowsinessModel.testMode.value {
    case .off: break
    case .random: return DrowsinessModel.randomPrediction()
    case .alwaysAlert: return DrowsinessPrediction(label: .alert, confidence: 0.95)
    case .alwaysDrowsy: return DrowsinessPrediction(label: .drowsy, confidence: 0.95)
    }

    guard let model = DrowsinessModel.visionModel else {
        // No compiled model in the bundle: keep the pipeline running with the placeholder.
        return DrowsinessModel.randomPrediction()
    }
    let request = VNCoreMLRequest(model: model)
    // data-prep resizes the padded face crop straight to 224x224, so stretch (don't crop) here too.
    request.imageCropAndScaleOption = .scaleFill
    do {
        try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
    } catch {
        return DrowsinessPrediction(label: .alert, confidence: 0)
    }
    let observations = request.results as? [VNClassificationObservation] ?? []
    var probabilities: [DrowsinessClass: Float] = [:]
    for observation in observations {
        if let label = DrowsinessClass(rawValue: observation.identifier) { probabilities[label] = observation.confidence }
    }
    guard let top = observations.first, let label = DrowsinessClass(rawValue: top.identifier) else {
        return DrowsinessPrediction(label: .alert, confidence: 0)
    }
    return DrowsinessPrediction(label: label, probabilities: probabilities)
}

/// Developer override for the model output, so the alert stages can be exercised while parked.
enum ModelTestMode: String, CaseIterable, Identifiable {
    case off
    case random
    case alwaysAlert
    case alwaysDrowsy

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .off: return "Off – use trained model"
        case .random: return "Random"
        case .alwaysAlert: return "Always alert"
        case .alwaysDrowsy: return "Always drowsy"
        }
    }
}

enum DrowsinessModel {
    static let testMode = Locked(ModelTestMode.off)

    static var bundledModelURL: URL? {
        Bundle.main.url(forResource: "IzzyDrive", withExtension: "mlmodelc")
    }

    /// Loaded once, on first use.
    static let visionModel: VNCoreMLModel? = {
        guard let url = bundledModelURL else { return nil }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        guard let model = try? MLModel(contentsOf: url, configuration: configuration) else { return nil }
        return try? VNCoreMLModel(for: model)
    }()

    static var statusText: String {
        guard bundledModelURL != nil else { return "Not bundled – random placeholder" }
        return "IzzyDrive.mlmodel (on-device)"
    }

    static func randomPrediction() -> DrowsinessPrediction {
        DrowsinessPrediction(label: DrowsinessClass.allCases.randomElement() ?? .alert,
                             confidence: Float.random(in: 0.55...0.99))
    }
}
