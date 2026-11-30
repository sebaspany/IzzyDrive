import SwiftUI

/// Compact labelled value tile used on the main and monitoring screens.
struct StatTile: View {
    let title: String
    let value: String
    var unit: String?
    var symbol: String
    var tint: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundColor(Theme.secondaryText)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let unit {
                    Text(unit)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Theme.secondaryText)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Small translucent pill for overlays on top of the camera preview.
struct OverlayPill: View {
    let symbol: String
    let text: String
    var tint: Color = .white

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
            Text(text)
                .monospacedDigit()
        }
        .font(.subheadline.weight(.semibold))
        .foregroundColor(tint)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

/// Full-width status banner (speed gate, face lost, battery, camera).
struct StatusBanner: View {
    let symbol: String
    let title: String
    var detail: String?
    var tint: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.bold))
                if let detail {
                    Text(detail).font(.caption).opacity(0.85)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundColor(.black)
        .padding(12)
        .background(tint.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Session timer that refreshes every second.
struct SessionTimerText: View {
    @EnvironmentObject private var monitor: MonitoringController

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(Formatting.duration(monitor.sessionDuration(at: context.date)))
                .monospacedDigit()
        }
    }
}
