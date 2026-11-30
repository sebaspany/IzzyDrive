import CoreGraphics
import Foundation

// =====================================================================================
// MARK: - CORE ML INTEGRATION POINT
// =====================================================================================
//
// `runDrowsinessModel(image:)` is the ONLY function that has to change once training
// finishes. Everything else (camera, Vision face crop, rolling buffer, alert stages,
// speed gate) already consumes its output.
//
// Model contract (from training/train.py):
//   - input  "image": 224x224 RGB, pixel values 0...255 (ImageNet normalisation is built in)
//   - output classLabel: "alert" | "low_vigilant" | "drowsy" (+ per-class probabilities)
//
// How to swap in the real model:
//
//   1. Train and export:  python training/train.py
//      This writes models/IzzyDrive.mlpackage (iOS 15+ ML Program). A neural-network
//      models/IzzyDrive.mlmodel works the same way.
//
//   2. Build the app. The "Compile Core ML model" build phase finds models/IzzyDrive.mlmodel
//      (or .mlpackage), compiles it with `xcrun coremlcompiler` and bundles IzzyDrive.mlmodelc.
//      Don't also drag the model into the Xcode project: the generated `IzzyDrive` class would
//      clash with the app module name, and the bundle would contain two copies.
//
//   3. Replace the placeholder below with:
//
//      import CoreML
//      import Vision
//
//      private let drowsinessVisionModel: VNCoreMLModel? = {
//          guard let url = Bundle.main.url(forResource: "IzzyDrive", withExtension: "mlmodelc") else { return nil }
//          let configuration = MLModelConfiguration()
//          configuration.computeUnits = .all
//          guard let model = try? MLModel(contentsOf: url, configuration: configuration) else { return nil }
//          return try? VNCoreMLModel(for: model)
//      }()
//
//      func runDrowsinessModel(image: CGImage) -> DrowsinessPrediction {
//          guard let model = drowsinessVisionModel else {
//              return DrowsinessPrediction(label: .alert, confidence: 0)
//          }
//          let request = VNCoreMLRequest(model: model)
//          // data-prep resizes the padded face crop straight to 224x224, so stretch (don't crop) here too.
//          request.imageCropAndScaleOption = .scaleFill
//          // `image` is already upright and un-mirrored (see CameraManager), so orientation is .up.
//          try? VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
//          guard let top = (request.results as? [VNClassificationObservation])?.first,
//                let label = DrowsinessClass(rawValue: top.identifier) else {
//              return DrowsinessPrediction(label: .alert, confidence: 0)
//          }
//          return DrowsinessPrediction(label: label, confidence: top.confidence)
//      }
//
//   4. Optionally delete `PlaceholderModel` / `PlaceholderSimulation` and the
//      "Placeholder model" section in SettingsView.
//
// The function is called on the camera's video queue, never on the main thread.
// =====================================================================================

/// PLACEHOLDER — returns a random class and confidence until the trained model is dropped in.
/// `image` is the padded face crop, or the full frame when no face was detected.
func runDrowsinessModel(image: CGImage) -> DrowsinessPrediction {
    let label: DrowsinessClass
    switch PlaceholderModel.simulation.value {
    case .random: label = DrowsinessClass.allCases.randomElement() ?? .alert
    case .alwaysAlert: label = .alert
    case .alwaysDrowsy: label = .drowsy
    }
    return DrowsinessPrediction(label: label, confidence: Float.random(in: 0.55...0.99))
}

/// Lets Settings force the placeholder's output so the alert stages can be exercised.
enum PlaceholderSimulation: String, CaseIterable, Identifiable {
    case random
    case alwaysAlert
    case alwaysDrowsy

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .random: return "Random"
        case .alwaysAlert: return "Always alert"
        case .alwaysDrowsy: return "Always drowsy"
        }
    }
}

enum PlaceholderModel {
    static let simulation = Locked(PlaceholderSimulation.random)

    /// True when the build phase bundled a compiled IzzyDrive model (models/IzzyDrive.mlmodel or .mlpackage).
    static var isTrainedModelBundled: Bool {
        Bundle.main.url(forResource: "IzzyDrive", withExtension: "mlmodelc") != nil
    }
}
