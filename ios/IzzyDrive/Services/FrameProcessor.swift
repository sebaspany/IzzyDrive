import CoreGraphics
import CoreImage
import QuartzCore
import Vision

/// Result of running one camera frame through face detection + the drowsiness model.
struct FrameAnalysis {
    let prediction: DrowsinessPrediction
    /// All detected faces, Vision-normalized (origin bottom-left) in the upright, un-mirrored frame.
    let faces: [CGRect]
    /// The face that was cropped and classified, if any.
    let trackedFace: CGRect?
    /// Mean eye openness (height / width of the eye outline) of the tracked face; nil when not measurable.
    let eyeOpenness: Float?
    /// Upright frame size in pixels.
    let imageSize: CGSize
    let timestamp: Date

    var usedFaceCrop: Bool { trackedFace != nil }
}

/// Frame pipeline: Vision face detection -> pick the driver's face -> padded crop (or full frame)
/// -> `runDrowsinessModel(image:)`. Runs on the camera's video queue.
final class FrameProcessor {
    struct Config {
        var isEnabled = false
        /// Minimum seconds between processed frames (1 / inference FPS).
        var minInterval: CFTimeInterval = 0.2
        /// Fraction of the face box added on each side of the crop.
        var padding: CGFloat = 0.2
    }

    let config = Locked(Config())
    /// Delivered on the main queue.
    var onAnalysis: ((FrameAnalysis) -> Void)?

    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let trackedFace = Locked<CGRect?>(nil)
    private var lastProcessedAt: CFTimeInterval = 0
    private var isBusy = false

    func resetTracking() {
        trackedFace.value = nil
    }

    /// Called for every camera frame on the video queue; throttles to the configured rate.
    func handle(pixelBuffer: CVPixelBuffer) {
        let config = config.value
        guard config.isEnabled, !isBusy else { return }
        let now = CACurrentMediaTime()
        guard now - lastProcessedAt >= config.minInterval else { return }
        lastProcessedAt = now

        isBusy = true
        defer { isBusy = false }
        guard let analysis = analyze(pixelBuffer: pixelBuffer, padding: config.padding) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onAnalysis?(analysis)
        }
    }

    private func analyze(pixelBuffer: CVPixelBuffer, padding: CGFloat) -> FrameAnalysis? {
        // 1. Face detection. Buffers are already upright (CameraManager rotates to portrait).
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        try? handler.perform([request])
        let observations = request.results ?? []
        let faces = observations.map(\.boundingBox)

        // 2. Lock onto the previously tracked face, else the largest / most centred one.
        let primary = FaceSelection.primaryFace(in: faces, previous: trackedFace.value)
        trackedFace.value = primary

        let image = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = image.extent

        // 3. Eye openness from face landmarks of the tracked face (for the eye-closure check).
        var eyeOpenness: Float?
        if let primary, let observation = observations.first(where: { $0.boundingBox == primary }) {
            let landmarksRequest = VNDetectFaceLandmarksRequest()
            landmarksRequest.inputFaceObservations = [observation]
            try? handler.perform([landmarksRequest])
            if let landmarks = landmarksRequest.results?.first?.landmarks {
                let eyes = [landmarks.leftEye, landmarks.rightEye].compactMap { region in
                    region.flatMap { EyeClosureTracker.openness(of: $0.pointsInImage(imageSize: extent.size)) }
                }
                if !eyes.isEmpty { eyeOpenness = eyes.reduce(0, +) / Float(eyes.count) }
            }
        }

        // 4. Padded face crop (box aligned to data-prep's detector), or the full frame when no face is visible.
        var cropRect = extent
        if let primary,
           let faceRect = FaceSelection.paddedCropRect(for: FaceSelection.trainingAlignedBox(primary),
                                                       imageSize: extent.size, padding: padding) {
            // Vision and Core Image both use a bottom-left origin, so the rect maps directly.
            cropRect = faceRect.offsetBy(dx: extent.minX, dy: extent.minY)
        }
        guard let cgImage = ciContext.createCGImage(image, from: cropRect) else { return nil }

        // 5. Classify.
        let prediction = runDrowsinessModel(image: cgImage)

        return FrameAnalysis(
            prediction: prediction,
            faces: faces,
            trackedFace: cropRect == extent ? nil : primary,
            eyeOpenness: eyeOpenness,
            imageSize: extent.size,
            timestamp: Date()
        )
    }
}
