import SwiftUI

// MARK: - Branding

/// Car with "zzz" under a teal arc.
struct AppLogo: View {
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0.56, to: 0.94)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: size * 0.09, lineCap: .round))
                .frame(width: size * 1.9, height: size * 1.9)
                .offset(y: size * 0.35)
            Image(systemName: "car.fill")
                .font(.system(size: size, weight: .semibold))
                .foregroundColor(Theme.ink)
                .offset(y: size * 0.2)
            HStack(alignment: .bottom, spacing: 1) {
                Text("z").font(.system(size: size * 0.32, weight: .heavy, design: .rounded))
                Text("z").font(.system(size: size * 0.40, weight: .heavy, design: .rounded)).offset(y: -size * 0.12)
                Text("Z").font(.system(size: size * 0.46, weight: .heavy, design: .rounded)).offset(y: -size * 0.26)
            }
            .foregroundColor(Theme.ink)
            .offset(x: size * 0.85, y: -size * 0.42)
        }
        .frame(width: size * 2.4, height: size * 1.5)
        .accessibilityHidden(true)
    }
}

/// Illustrated header: driver's-eye road scene, logo, title, tagline and the settings button.
struct AppHeader: View {
    let topInset: CGFloat
    /// Height of the scene below the status bar.
    var sceneHeight: CGFloat = 300
    var onSettings: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Image("HeaderScene")
                .resizable()
                .scaledToFill()
                .frame(minWidth: 0, maxWidth: .infinity)
                .frame(height: sceneHeight + topInset, alignment: .top)
                .clipped()
                .overlay(
                    LinearGradient(
                        colors: [Theme.background.opacity(0), Theme.background],
                        startPoint: UnitPoint(x: 0.5, y: 0.8),
                        endPoint: .bottom
                    )
                )
                // Soft cream wash behind the title block so the text stays readable over the scene.
                .overlay(
                    LinearGradient(
                        colors: [Theme.background.opacity(0.6), Theme.background.opacity(0.55), Theme.background.opacity(0)],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.82)
                    )
                )
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                AppLogo()
                Text("IzzyDrive")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.ink)
                Text("Safe driving companion")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Theme.ink)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Theme.mint))
                    .overlay(Capsule().strokeBorder(Theme.mintBorder, lineWidth: 1))
                Text("Real-time, on-device alert to help you stay awake and drive safely.")
                    .font(.footnote.weight(.medium))
                    .foregroundColor(Theme.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
            .padding(.top, topInset + 4)

            HStack {
                Spacer()
                Button(action: onSettings) {
                    Image(systemName: "gearshape.fill")
                        .font(.title3)
                        .foregroundColor(Theme.ink)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.surface.opacity(0.85)))
                        .shadow(color: Theme.ink.opacity(0.12), radius: 4, y: 2)
                }
                .accessibilityLabel("Settings")
            }
            .padding(.top, topInset + 4)
            .padding(.trailing, 16)
        }
        .frame(height: sceneHeight + topInset)
    }
}

/// Winding-road illustration that closes the main screen.
struct FooterScene: View {
    var body: some View {
        Image("FooterRoad")
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}

// MARK: - Cards

/// Icon, teal divider and text, on a mint or cream card.
struct InfoCard: View {
    let symbol: String
    let title: String
    var detail: String?
    var fill: Color = Theme.surface
    var border: Color = Theme.border

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .semibold))
                .foregroundColor(Theme.accentDark)
                .frame(width: 36)
            Rectangle()
                .fill(Theme.accent.opacity(0.6))
                .frame(width: 2, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(Theme.ink)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundColor(Theme.secondaryText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .card(fill, border: border)
    }
}

struct SafetyNoteCard: View {
    var body: some View {
        InfoCard(
            symbol: "bed.double.fill",
            title: "Supplement, not a substitute for rest.",
            detail: "If you feel tired, pull over somewhere safe. Mount the phone so the front camera sees your face.",
            fill: Theme.mint,
            border: Theme.mintBorder
        )
    }
}

struct PrivacyCard: View {
    var body: some View {
        InfoCard(symbol: "lock.shield.fill", title: "Your image is analyzed internally and never leaves the phone.")
    }
}

/// Shown only when the battery is at or below 20%.
struct BatteryLowBadge: View {
    @EnvironmentObject private var battery: BatteryMonitor

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: battery.isCharging ? "battery.25.bolt" : "battery.25")
                .font(.title2)
                .foregroundColor(Theme.danger)
            VStack(alignment: .leading, spacing: 1) {
                Text("Battery \(battery.percentText)")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(Theme.ink)
                Text(battery.isCharging ? "Charging" : "Connect a charger")
                    .font(.caption)
                    .foregroundColor(Theme.secondaryText)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Capsule().fill(Theme.danger.opacity(0.12)))
        .overlay(Capsule().strokeBorder(Theme.danger.opacity(0.5), lineWidth: 1))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Compact labelled value tile used on the main screen.
struct StatTile: View {
    let title: String
    let value: String
    var unit: String?
    var symbol: String

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundColor(Theme.accentDark)
                Text(title)
                    .foregroundColor(Theme.ink)
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let unit {
                    Text(unit)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Theme.secondaryText)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .card()
    }
}

// MARK: - Camera overlays and banners

/// Small dark pill for overlays on top of the camera preview.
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
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.black.opacity(0.45)))
    }
}

/// Full-width status banner (speed gate, face lost, camera).
struct StatusBanner: View {
    let symbol: String
    let title: String
    var detail: String?
    var tint: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundColor(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.bold))
                if let detail {
                    Text(detail).font(.caption).foregroundColor(Theme.secondaryText)
                }
            }
            .foregroundColor(Theme.ink)
            Spacer(minLength: 0)
        }
        .padding(12)
        .card(tint.opacity(0.12), border: tint.opacity(0.55), radius: 14)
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
