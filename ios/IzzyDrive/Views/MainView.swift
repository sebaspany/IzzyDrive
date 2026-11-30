import SwiftUI

struct MainView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var location: LocationService
    @EnvironmentObject private var battery: BatteryMonitor
    @EnvironmentObject private var monitor: MonitoringController
    @State private var showSettings = false

    var body: some View {
        NavigationView {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 24) {
                        header
                        safetyNote
                        startButton
                            .padding(.vertical, 12)
                        stats
                        warnings
                    }
                    .padding(20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.title3)
                            .foregroundColor(Theme.accent)
                    }
                    .accessibilityLabel("Settings")
                }
            }
        }
        .navigationViewStyle(.stack)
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

    private var header: some View {
        VStack(spacing: 6) {
            Image(systemName: "eye.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundColor(Theme.accent)
            Text("IzzyDrive")
                .font(.system(size: 36, weight: .bold, design: .rounded))
                .foregroundColor(.white)
            Text("On-device driver vigilance monitor")
                .font(.subheadline)
                .foregroundColor(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var safetyNote: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.title3)
                .foregroundColor(Theme.caution)
            VStack(alignment: .leading, spacing: 4) {
                Text("Supplement, not a substitute for rest")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
                Text("If you feel tired, pull over somewhere safe. Mount the phone so the front camera sees your face.")
                    .font(.caption)
                    .foregroundColor(Theme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var startButton: some View {
        Button {
            monitor.start()
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "play.fill")
                    .font(.system(size: 44, weight: .bold))
                Text("Start Monitoring")
                    .font(.title3.weight(.bold))
            }
            .foregroundColor(.black)
            .frame(width: 210, height: 210)
            .background(
                Circle()
                    .fill(Theme.accent)
                    .shadow(color: Theme.accent.opacity(0.45), radius: 24)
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
                title: monitor.lastSessionDuration > 0 ? "Last session" : "Session",
                value: Formatting.duration(monitor.lastSessionDuration),
                symbol: "timer"
            )
            StatTile(
                title: "Battery",
                value: battery.percentText,
                symbol: battery.symbolName,
                tint: battery.isLow ? Theme.danger : .white
            )
        }
    }

    @ViewBuilder
    private var warnings: some View {
        VStack(spacing: 10) {
            if battery.isLow {
                StatusBanner(
                    symbol: "battery.25",
                    title: "Battery at \(battery.percentText)",
                    detail: battery.isCharging ? "Charging" : "Connect a charger before a long drive",
                    tint: Theme.danger
                )
            }
            if location.isDenied {
                StatusBanner(
                    symbol: "location.slash.fill",
                    title: "Location access is off",
                    detail: settings.speedGateEnabled
                        ? "Speed gate can't run. Enable location in Settings or turn the speed gate off."
                        : "Speed readouts are unavailable.",
                    tint: Theme.caution
                )
            }
            Text("Inference pauses below \(Formatting.threshold(settings.speedThresholdMph, metric: settings.useMetricUnits))"
                 + (settings.speedGateEnabled ? "" : " (speed gate off)"))
                .font(.caption)
                .foregroundColor(Theme.secondaryText)
        }
    }
}
