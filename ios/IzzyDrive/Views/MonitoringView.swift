import SwiftUI

struct MonitoringView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var battery: BatteryMonitor
    @EnvironmentObject private var monitor: MonitoringController
    @State private var showSettings = false
    @State private var tip = SafeDrivingTips.all.randomElement() ?? SafeDrivingTips.all[0]

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        AppHeader(topInset: geometry.safeAreaInsets.top, sceneHeight: 250) { showSettings = true }
                        VStack(spacing: 12) {
                            cameraCard
                            if battery.isLow { BatteryLowBadge() }
                            banners
                            predictionCard
                            PrivacyCard()
                            controls
                            InfoCard(symbol: "lightbulb", title: "Safe Driving Tip", detail: tip,
                                     fill: Theme.mint, border: Theme.mintBorder)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, -72)
                        .padding(.bottom, geometry.safeAreaInsets.bottom + 16)
                    }
                }
                .ignoresSafeArea(edges: [.top, .bottom])

                // Pinned above the scroll view so the prompt is always visible while its deadline runs.
                if monitor.isCheckInPending {
                    VStack {
                        checkInCard
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                AlertOverlayView(
                    stage: monitor.alertStage,
                    wakeWordStatus: monitor.wakeWordStatus,
                    isWakeWordListening: monitor.isWakeWordListening,
                    onAcknowledge: monitor.acknowledgeStage3
                )
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(settings)
                .environmentObject(monitor)
        }
        // Never let the Settings sheet cover an alert.
        .onChange(of: monitor.alertStage) { stage in
            if stage != .none { showSettings = false }
        }
    }

    // MARK: - Camera card: preview, face box, status, timer and speed

    private var cameraCard: some View {
        VStack(spacing: 8) {
            ZStack {
                CameraPreviewView(session: monitor.camera.session)
                if settings.showFaceBoxes, let analysis = monitor.latestAnalysis {
                    FaceBoxOverlay(analysis: analysis)
                }
                VStack {
                    HStack {
                        statusPill
                        Spacer()
                    }
                    Spacer()
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "timer")
                            SessionTimerText()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.black.opacity(0.45)))
                        Spacer()
                        OverlayPill(
                            symbol: "speedometer",
                            text: "\(Formatting.speed(location.speedMetersPerSecond, metric: settings.useMetricUnits)) "
                                + Formatting.speedUnit(metric: settings.useMetricUnits)
                        )
                    }
                }
                .padding(10)
            }
            .frame(height: 270)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack {
                Label(trackingText, systemImage: "person.crop.square")
                Spacer()
                RecentPredictionsStrip(predictions: monitor.recentPredictions)
            }
            .font(.caption.weight(.semibold))
            .foregroundColor(Theme.ink)
            .padding(.horizontal, 6)
            .padding(.bottom, 2)
        }
        .padding(8)
        .card()
    }

    private var statusPill: some View {
        let (text, dot): (String, Color) = {
            switch monitor.gateState {
            case .active: return ("Live Monitoring", Theme.safe)
            case .userPaused: return ("Paused", Theme.caution)
            case .belowThreshold, .waitingForSpeed: return ("Paused – speed", Theme.caution)
            }
        }()
        return HStack(spacing: 6) {
            Circle().fill(dot).frame(width: 10, height: 10)
            Text(text)
        }
        .font(.subheadline.weight(.bold))
        .foregroundColor(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Theme.accentDark.opacity(0.85)))
    }

    private var trackingText: String {
        guard monitor.gateState == .active, let analysis = monitor.latestAnalysis else { return "Waiting for frames" }
        switch analysis.faces.count {
        case 0: return "No face – full frame"
        case 1: return "Face tracked"
        default: return "Tracking 1 of \(analysis.faces.count) faces"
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
                         detail: "Blank frames feed the model. Use a real iPhone for face detection.",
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
        case .userPaused:
            StatusBanner(symbol: "pause.circle.fill", title: "Monitoring paused",
                         detail: "Tap Resume Monitoring to continue drowsiness detection.", tint: Theme.caution)
        case .active:
            EmptyView()
        }

        if monitor.isFaceLost {
            StatusBanner(symbol: "face.dashed", title: "Face not detected",
                         detail: "Using the full frame. Check the phone mount and lighting.", tint: Theme.caution)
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
                    .background(Capsule().fill(Color.white.opacity(0.55)))
            }
            .foregroundColor(Theme.ink)
            .padding(16)
            .card(Theme.accentLight, border: Theme.accent)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Prediction

    private var predictionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if monitor.gateState != .active {
                Label("Inference paused", systemImage: "pause.fill")
                    .font(.title3.weight(.bold))
                    .foregroundColor(Theme.secondaryText)
            } else if let prediction = monitor.smoothedPrediction {
                HStack {
                    Image(systemName: prediction.label.symbolName)
                        .font(.title2.weight(.semibold))
                        .foregroundColor(prediction.label.color)
                    Text(prediction.label.displayName)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.ink)
                    Spacer()
                    Text("\(Int((prediction.confidence * 100).rounded()))%")
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                        .foregroundColor(Theme.ink)
                }
                ConfidenceBar(value: Double(prediction.confidence))
                if settings.eyeClosureCheckEnabled {
                    Label(eyeStatusText, systemImage: monitor.eyesMeasured ? "eye.fill" : "eye.slash")
                        .font(.footnote)
                        .foregroundColor(Theme.secondaryText)
                }
                Label {
                    Text(prediction.label.advice).foregroundColor(Theme.ink)
                } icon: {
                    Image(systemName: prediction.label.adviceSymbol)
                        .foregroundColor(prediction.label == .alert ? Theme.safe : Theme.caution)
                }
                .font(.footnote)
            } else {
                Label("Starting camera…", systemImage: "camera.fill")
                    .font(.title3.weight(.bold))
                    .foregroundColor(Theme.secondaryText)
            }
        }
        .padding(16)
        .card()
    }

    private var eyeStatusText: String {
        guard monitor.eyesMeasured else { return "Eyes not measurable – model only" }
        guard let perclos = monitor.perclos else { return "Learning your normal eye opening…" }
        return "Eyes closed \(Int((perclos * 100).rounded()))% of the last \(settings.perclosWindowSeconds) s"
    }

    // MARK: - Pause / stop

    private var controls: some View {
        HStack(spacing: 12) {
            Button(action: monitor.togglePause) {
                Label(monitor.isUserPaused ? "Resume" : "Pause Monitoring",
                      systemImage: monitor.isUserPaused ? "play.fill" : "pause.fill")
                    .font(.headline)
                    .foregroundColor(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Capsule().fill(Theme.surface))
                    .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.4), lineWidth: 1.5))
            }
            Button(action: monitor.stop) {
                Label("Stop", systemImage: "stop.fill")
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Capsule().fill(Theme.accent))
                    .shadow(color: Theme.accent.opacity(0.35), radius: 8, y: 3)
            }
            .accessibilityLabel("Stop monitoring")
        }
        .buttonStyle(.plain)
    }
}

enum SafeDrivingTips {
    static let all = [
        "If you feel tired, pull over at a safe location, rest, and refresh.",
        "Take a 15-minute break every two hours on long drives.",
        "A short nap and a coffee work better together than either alone.",
        "Yawning, heavy eyelids and drifting lanes are signs to stop now.",
        "Open windows and loud music don't fix drowsiness – rest does.",
    ]
}

private struct ConfidenceBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceRaised)
                Capsule()
                    .fill(Theme.accent)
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
