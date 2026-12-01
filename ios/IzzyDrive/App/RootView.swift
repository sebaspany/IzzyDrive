import SwiftUI

/// Shows the branded launch screen briefly, then the main screen.
struct RootView: View {
    @EnvironmentObject private var monitor: MonitoringController
    @State private var isLaunching = true

    var body: some View {
        ZStack {
            if isLaunching {
                LaunchView()
                    .transition(.opacity)
            } else {
                MainView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: isLaunching)
        .task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            isLaunching = false
            #if DEBUG
            // CI screenshots: `-UITestAutoStartMonitoring YES` opens the monitoring screen.
            if UserDefaults.standard.bool(forKey: "UITestAutoStartMonitoring") { monitor.start() }
            #endif
        }
    }
}
