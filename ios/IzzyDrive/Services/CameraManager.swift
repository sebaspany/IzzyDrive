import AVFoundation
import Combine

/// Front-camera capture session. Frames are delivered upright (portrait) and NOT mirrored, so
/// Vision boxes and crops match what the model was trained on. The on-screen preview layer is
/// mirrored separately (selfie view); `FaceBoxOverlay` accounts for that when drawing boxes.
final class CameraManager: NSObject, ObservableObject {
    enum Status: Equatable {
        case idle
        case running
        case unauthorized
        case unavailable
        case interrupted(String)
        /// Simulator only: no camera, blank frames keep the pipeline (and placeholder model) running.
        case simulated
    }

    @Published private(set) var status: Status = .idle

    let session = AVCaptureSession()
    /// Called on the video queue for every captured frame.
    var frameHandler: ((CVPixelBuffer) -> Void)?

    private let sessionQueue = DispatchQueue(label: "izzydrive.camera.session")
    private let videoQueue = DispatchQueue(label: "izzydrive.camera.video", qos: .userInitiated)
    private let videoOutput = AVCaptureVideoDataOutput()
    private var isConfigured = false
    private var wantsRunning = false
    #if targetEnvironment(simulator)
    private var simulatorTimer: DispatchSourceTimer?
    #endif

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(sessionWasInterrupted(_:)),
                           name: .AVCaptureSessionWasInterrupted, object: session)
        center.addObserver(self, selector: #selector(sessionInterruptionEnded(_:)),
                           name: .AVCaptureSessionInterruptionEnded, object: session)
        center.addObserver(self, selector: #selector(sessionRuntimeError(_:)),
                           name: .AVCaptureSessionRuntimeError, object: session)
    }

    func start() {
        wantsRunning = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }
                if granted { self.startSession() } else { self.publish(.unauthorized) }
            }
        default:
            publish(.unauthorized)
        }
    }

    func stop() {
        wantsRunning = false
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning { self.session.stopRunning() }
            #if targetEnvironment(simulator)
            self.simulatorTimer?.cancel()
            self.simulatorTimer = nil
            #endif
            self.publish(.idle)
        }
    }

    private func startSession() {
        sessionQueue.async { [weak self] in
            guard let self, self.wantsRunning else { return }
            if !self.isConfigured {
                guard self.configureSession() else {
                    #if targetEnvironment(simulator)
                    self.startSimulatedFrames()
                    #else
                    self.publish(.unavailable)
                    #endif
                    return
                }
            }
            if !self.session.isRunning { self.session.startRunning() }
            self.publish(self.session.isRunning ? .running : .unavailable)
        }
    }

    /// Runs on `sessionQueue`.
    private func configureSession() -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return false
        }
        session.addInput(input)

        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        guard session.canAddOutput(videoOutput) else { return false }
        session.addOutput(videoOutput)

        if let connection = videoOutput.connection(with: .video) {
            // Rotate the sensor's landscape buffers to portrait so Vision can use `.up`.
            if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
            // Keep model input un-mirrored; only the preview layer shows the selfie (mirrored) view.
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = false
            }
        }
        isConfigured = true
        return true
    }

    #if targetEnvironment(simulator)
    /// Runs on `sessionQueue`. Feeds blank portrait frames at 15 fps so the Simulator can exercise
    /// the speed gate, buffer and alert stages (Vision finds no face, so the full frame is used).
    private func startSimulatedFrames() {
        guard simulatorTimer == nil else { return }
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 480, 640, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        guard let frame = buffer else {
            publish(.unavailable)
            return
        }
        CVPixelBufferLockBaseAddress(frame, [])
        if let base = CVPixelBufferGetBaseAddress(frame) {
            memset(base, 0x40, CVPixelBufferGetDataSize(frame))
        }
        CVPixelBufferUnlockBaseAddress(frame, [])

        let timer = DispatchSource.makeTimerSource(queue: videoQueue)
        timer.schedule(deadline: .now(), repeating: 1.0 / 15)
        timer.setEventHandler { [weak self] in self?.frameHandler?(frame) }
        timer.resume()
        simulatorTimer = timer
        publish(.simulated)
    }
    #endif

    private func publish(_ newStatus: Status) {
        DispatchQueue.main.async { [weak self] in
            self?.status = newStatus
        }
    }

    @objc private func sessionWasInterrupted(_ notification: Notification) {
        var message = "Camera paused"
        if let raw = notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int,
           let reason = AVCaptureSession.InterruptionReason(rawValue: raw) {
            switch reason {
            case .videoDeviceNotAvailableInBackground:
                message = "Camera paused while IzzyDrive is in the background"
            case .videoDeviceInUseByAnotherClient:
                message = "Camera in use by another app"
            case .videoDeviceNotAvailableWithMultipleForegroundApps:
                message = "Camera unavailable in Split View / Slide Over"
            case .videoDeviceNotAvailableDueToSystemPressure:
                message = "Camera paused: device too hot"
            default:
                break
            }
        }
        publish(.interrupted(message))
    }

    @objc private func sessionInterruptionEnded(_ notification: Notification) {
        startSession()
    }

    @objc private func sessionRuntimeError(_ notification: Notification) {
        // Media services reset or similar; try to restart.
        startSession()
    }
}

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frameHandler?(pixelBuffer)
    }
}
