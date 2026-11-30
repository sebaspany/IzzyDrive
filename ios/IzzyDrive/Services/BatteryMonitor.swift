import Combine
import UIKit

final class BatteryMonitor: ObservableObject {
    static let lowThreshold: Float = 0.20

    /// 0...1, or nil when unknown (e.g. Simulator).
    @Published private(set) var level: Float?
    @Published private(set) var state: UIDevice.BatteryState = .unknown

    private var cancellables = Set<AnyCancellable>()

    var isLow: Bool {
        guard let level else { return false }
        return level <= Self.lowThreshold
    }

    var isCharging: Bool { state == .charging || state == .full }

    var percentText: String {
        guard let level else { return "--" }
        return "\(Int((level * 100).rounded()))%"
    }

    var symbolName: String {
        if isCharging { return "battery.100.bolt" }
        guard let level else { return "battery.0" }
        switch level {
        case ..<0.13: return "battery.0"
        case ..<0.38: return "battery.25"
        case ..<0.63: return "battery.50"
        case ..<0.88: return "battery.75"
        default: return "battery.100"
        }
    }

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        update()
        let center = NotificationCenter.default
        Publishers.Merge(
            center.publisher(for: UIDevice.batteryLevelDidChangeNotification),
            center.publisher(for: UIDevice.batteryStateDidChangeNotification)
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in self?.update() }
        .store(in: &cancellables)
    }

    private func update() {
        let raw = UIDevice.current.batteryLevel
        level = raw < 0 ? nil : raw
        state = UIDevice.current.batteryState
    }
}
