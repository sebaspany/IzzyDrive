import SwiftUI

/// Warm, light "road trip" palette: cream background, white cards, teal accent, dark-brown ink.
/// Alert overlays keep their saturated, high-contrast colours.
enum Theme {
    static let background = Color(red: 0.984, green: 0.953, blue: 0.910)      // #FBF3E8
    static let surface = Color(red: 1.0, green: 0.984, blue: 0.957)           // #FFFBF4
    static let surfaceRaised = Color(red: 0.965, green: 0.925, blue: 0.867)   // #F6ECDD
    static let mint = Color(red: 0.890, green: 0.957, blue: 0.937)            // #E3F4EF
    static let border = Color(red: 0.902, green: 0.851, blue: 0.776)          // #E6D9C6
    static let mintBorder = Color(red: 0.647, green: 0.855, blue: 0.808)      // #A5DACE
    static let ink = Color(red: 0.231, green: 0.165, blue: 0.125)             // #3B2A20
    static let secondaryText = ink.opacity(0.68)
    static let accent = Color(red: 0.247, green: 0.722, blue: 0.651)          // #3FB8A6
    static let accentLight = Color(red: 0.533, green: 0.855, blue: 0.796)     // #88DACB
    static let accentDark = Color(red: 0.137, green: 0.549, blue: 0.494)      // #238C7E
    static let safe = Color(red: 0.282, green: 0.722, blue: 0.369)
    static let caution = Color(red: 0.961, green: 0.651, blue: 0.137)
    static let danger = Color(red: 0.898, green: 0.282, blue: 0.302)
}

extension DrowsinessClass {
    var color: Color {
        switch self {
        case .alert: return Theme.safe
        case .lowVigilant: return Theme.caution
        case .drowsy: return Theme.danger
        }
    }

    var symbolName: String {
        switch self {
        case .alert: return "eye.fill"
        case .lowVigilant: return "eye.trianglebadge.exclamationmark.fill"
        case .drowsy: return "eye.slash.fill"
        }
    }

    /// One-line guidance under the prediction.
    var advice: String {
        switch self {
        case .alert: return "You look alert. Keep your eyes on the road."
        case .lowVigilant: return "Attention is dipping. Plan a break soon."
        case .drowsy: return "Feeling drowsy. Take a break soon at a safe location."
        }
    }

    var adviceSymbol: String {
        switch self {
        case .alert: return "checkmark.circle.fill"
        case .lowVigilant, .drowsy: return "exclamationmark.triangle.fill"
        }
    }
}

extension View {
    /// Rounded card with a hairline border, as used throughout the main and monitoring screens.
    func card(_ fill: Color = Theme.surface, border: Color = Theme.border, radius: CGFloat = 18) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
                .shadow(color: Theme.ink.opacity(0.06), radius: 8, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(border, lineWidth: 1)
        )
    }
}
