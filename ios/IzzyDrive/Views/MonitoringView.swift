import SwiftUI

struct MonitoringView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var battery: BatteryMonitor
    @EnvironmentObject private var monitor: MonitoringController

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreviewView(session: monitor.camera.session)
                .ignoresSafeArea()
            if settings.showFaceBoxes, let analysis = monitor.latestAnalysis {
                FaceBoxOverlay(analysis: analysis)
                    .ignoresSafeArea()
            }

            VStack(spacing: 12) {
                topBar
                banners
                Spacer()
                if monitor.isCheckInPending { checkInCard }
                predictionCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            AlertOverlayView(
                stage: monitor.alertStage,
                wakeWordStatus: monitor.wakeWordStatus,
                isWakeWordListening: monitor.isWakeWordListening,
                onAcknowledge: monitor.acknowledgeStage3
            )
        }
        .statusBarHidden()
    }

    // MARK: - Top bar: timer, speed, battery, stop

    private var topBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "timer")
                SessionTimerText()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())

            OverlayPill(
                symbol: "speedometer",
                text: "\(Formatting.speed(location.speedMetersPerSecond, metric: settings.useMetricUnits)) "
                    + Formatting.speedUnit(metric: settings.useMetricUnits)
            )
            OverlayPill(
                symbol: battery.symbolName,
                text: battery.percentText,
                tint: battery.isLow ? Theme.danger : .white
            )
            Spacer(minLength: 0)
            Button {
                monitor.stop()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.danger, in: Circle())
            }
            .accessibilityLabel("Stop monitoring")
        }
    }

    // MARK: - Status banners

    @ViewBuilder
    private var banners: some View {
        switch monitor.cameraStatus {
        case .unauthorized:
            StatusBanner(symbol: "camera.fill", title: "Camera access needed",
                         detail: "Enable camera access for IzzyDrive in Settings.", tint: Theme.danger)
        case .unavailable:
            StatusBanner(symbol: "camera.fill", title: "Front camera unavailable",
                         detail: "Run on a physical iPhone; the Simulator has no camera.", tint: Theme.danger)
        case .interrupted(let message):
            StatusBanner(symbol: "pause.circle.fill", title: message,
                         detail: "Speed tracking, check-ins and alert sounds keep running.", tint: Theme.caution)
        case .simulated:
            StatusBanner(symbol: "desktopcomputer", title: "Simulator – no camera",
                         detail: "Blank frames feed the placeholder model. Use a real iPhone for face detection.",
                         tint: Theme.accent)
        case .idle, .running:
            EmptyView()
        }

        switch monitor.gateState {
        case .belowThreshold:
            StatusBanner(
                symbol: "pause.circle.fill",
                title: "Paused – Speed below threshold",
                detail: "Monitoring resumes at \(Formatting.threshold(settings.speedThresholdMph, metric: settings.useMetricUnits))",
                tint: Theme.accent
            )
        case .waitingForSpeed:
            StatusBanner(
                symbol: "location.circle.fill",
                title: "Paused – Waiting for GPS speed",
                detail: location.isDenied ? "Location access is off. Enable it or turn off the speed gate." : nil,
                tint: Theme.accent
            )
        case .active:
            EmptyView()
        }

        if monitor.isFaceLost {
            StatusBanner(symbol: "face.dashed", title: "Face not detected",
                         detail: "Using the full frame. Check the phone mount and lighting.", tint: Theme.caution)
        }
        if battery.isLow {
            StatusBanner(symbol: "battery.25", title: "Battery at \(battery.percentText)",
                         detail: battery.isCharging ? "Charging" : "Connect a charger", tint: Theme.danger)
        }
    }

    // MARK: - Check-in

    private var checkInCard: some View {
        Button(action: monitor.respondToCheckIn) {
            HStack(spacing: 14) {
                Image(systemName: "hand.wave.fill")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Still with me?")
                        .font(.headline.weight(.bold))
                    Text("Tap to confirm you're alert")
                        .font(.caption)
                }
                Spacer()
                Text("I'm here")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.2), in: Capsule())
            }
            .foregroundColor(.black)
            .padding(16)
            .background(Theme.accent)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Prediction

    private var predictionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if monitor.gateState != .active {
                Label("Inference paused", systemImage: "pause.fill")
                    .font(.title2.weight(.bold))
                    .foregroundColor(Theme.secondaryText)
            } else if let analysis = monitor.latestAnalysis {
                let prediction = analysis.prediction
                HStack {
                    Label(prediction.label.displayName, systemImage: prediction.label.symbolName)
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .foregroundColor(prediction.label.color)
                    Spacer()
                    Text("\(Int((prediction.confidence * 100).rounded()))%")
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundColor(.white)
                }
                ConfidenceBar(value: Double(prediction.confidence), tint: prediction.label.color)
                HStack {
                    Label(trackingText(analysis),
                          systemImage: analysis.usedFaceCrop ? "person.crop.square" : "rectangle.dashed")
                    Spacer()
                    RecentPredictionsStrip(predictions: monitor.recentPredictions)
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(Theme.secondaryText)
            } else {
                Label("Starting camera…", systemImage: "camera.fill")
                    .font(.title3.weight(.bold))
                    .foregroundColor(Theme.secondaryText)
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func trackingText(_ analysis: FrameAnalysis) -> String {
        switch analysis.faces.count {
        case 0: return "No face – full frame"
        case 1: return "Face tracked"
        default: return "Tracking 1 of \(analysis.faces.count) faces"
        }
    }
}

private struct ConfidenceBar: View {
    let value: Double
    let tint: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15))
                Capsule()
                    .fill(tint)
                    .frame(width: geometry.size.width * min(max(value, 0), 1))
                    .animation(.easeOut(duration: 0.2), value: value)
            }
        }
        .frame(height: 10)
        .accessibilityLabel("Confidence \(Int(value * 100)) percent")
    }
}

/// One dot per prediction in the rolling buffer, oldest first.
private struct RecentPredictionsStrip: View {
    let predictions: [DrowsinessClass]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(predictions.enumerated()), id: \.offset) { _, label in
                Circle()
                    .fill(label.color)
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityHidden(true)
    }
}
