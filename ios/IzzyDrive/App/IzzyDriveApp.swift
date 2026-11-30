import SwiftUI

@main
struct IzzyDriveApp: App {
    @StateObject private var settings: AppSettings
    @StateObject private var location: LocationService
    @StateObject private var battery: BatteryMonitor
    @StateObject private var monitor: MonitoringController

    init() {
        let settings = AppSettings()
        let location = LocationService()
        _settings = StateObject(wrappedValue: settings)
        _location = StateObject(wrappedValue: location)
        _battery = StateObject(wrappedValue: BatteryMonitor())
        _monitor = StateObject(wrappedValue: MonitoringController(settings: settings, location: location))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(location)
                .environmentObject(battery)
                .environmentObject(monitor)
                .preferredColorScheme(.light)
        }
    }
}
