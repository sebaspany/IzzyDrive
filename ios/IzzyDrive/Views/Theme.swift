import SwiftUI

enum Theme {
    static let background = Color(red: 0.04, green: 0.06, blue: 0.10)
    static let surface = Color(red: 0.10, green: 0.13, blue: 0.19)
    static let surfaceRaised = Color(red: 0.14, green: 0.18, blue: 0.26)
    static let accent = Color(red: 0.20, green: 0.85, blue: 0.75)
    static let safe = Color(red: 0.25, green: 0.85, blue: 0.45)
    static let caution = Color(red: 1.00, green: 0.72, blue: 0.15)
    static let danger = Color(red: 0.96, green: 0.20, blue: 0.22)
    static let secondaryText = Color.white.opacity(0.65)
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
}
