import Foundation

/// The three classes produced by `training/train.py`. Raw values match the Core ML
/// classifier labels exactly (`ct.ClassifierConfig(["alert", "low_vigilant", "drowsy"])`).
enum DrowsinessClass: String, CaseIterable, Codable {
    case alert
    case lowVigilant = "low_vigilant"
    case drowsy

    var displayName: String {
        switch self {
        case .alert: return "Alert"
        case .lowVigilant: return "Low Vigilant"
        case .drowsy: return "Drowsy"
        }
    }
}

struct DrowsinessPrediction: Equatable {
    let label: DrowsinessClass
    /// Probability of `label`, 0...1.
    let confidence: Float
}
