import SwiftUI

struct MainView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var battery: BatteryMonitor
    @EnvironmentObject private var monitor: MonitoringController
    @State private var showSettings = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        AppHeader(topInset: geometry.safeAreaInsets.top, sceneHeight: 300) { showSettings = true }
                        VStack(spacing: 12) {
                            SafetyNoteCard()
                            PrivacyCard()
                            if battery.isLow { BatteryLowBadge() }
                            if location.isDenied { locationBanner }
                            startButton
                                .padding(.top, 10)
                            Label("Begin real-time drowsiness detection.", systemImage: "faceid")
                                .font(.subheadline)
                                .foregroundColor(Theme.ink)
                            stats
                            Label(speedGateNote, systemImage: "info.circle")
                                .font(.caption)
                                .foregroundColor(Theme.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, -64)
                        FooterScene()
                            .padding(.top, -20)
                    }
                    .padding(.bottom, geometry.safeAreaInsets.bottom)
                }
                .ignoresSafeArea(edges: [.top, .bottom])
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(settings)
                .environmentObject(monitor)
        }
        .fullScreenCover(isPresented: Binding(
            get: { monitor.isMonitoring },
            set: { if !$0 { monitor.stop() } }
        )) {
            MonitoringView()
                .environmentObject(settings)
                .environmentObject(location)
                .environmentObject(battery)
                .environmentObject(monitor)
        }
        .onAppear { location.start() }
    }

    private var startButton: some View {
        Button {
            monitor.start()
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "play.fill")
                    .font(.system(size: 48, weight: .bold))
                    .foregroundColor(Theme.ink)
                Text("Start Monitoring")
                    .font(.title3.weight(.bold))
                    .foregroundColor(Theme.ink)
            }
            .frame(width: 200, height: 200)
            .background(
                Circle()
                    .fill(RadialGradient(colors: [Theme.accentLight, Theme.accent],
                                         center: .center, startRadius: 10, endRadius: 110))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 6))
                    .shadow(color: Theme.accent.opacity(0.45), radius: 22, y: 6)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Start monitoring")
    }

    private var stats: some View {
        HStack(spacing: 12) {
            StatTile(
                title: "Speed",
                value: Formatting.speed(location.speedMetersPerSecond, metric: settings.useMetricUnits),
                unit: Formatting.speedUnit(metric: settings.useMetricUnits),
                symbol: "speedometer"
            )
            StatTile(
                title: "Last Session",
                value: Formatting.duration(monitor.lastSessionDuration),
                symbol: "timer"
            )
        }
    }

    private var locationBanner: some View {
        StatusBanner(
            symbol: "location.slash.fill",
            title: "Location access is off",
            detail: settings.speedGateEnabled
                ? "Speed gate can't run. Enable location in Settings or turn the speed gate off."
                : "Speed readouts are unavailable.",
            tint: Theme.caution
        )
    }

    private var speedGateNote: String {
        let threshold = Formatting.threshold(settings.speedThresholdMph, metric: settings.useMetricUnits)
        return settings.speedGateEnabled
            ? "Inference pauses below \(threshold)."
            : "Speed gate off – inference runs at any speed."
    }
}
