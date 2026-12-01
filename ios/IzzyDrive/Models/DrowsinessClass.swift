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
    /// Probability of each class, 0...1.
    let probabilities: [DrowsinessClass: Float]

    /// Probability of `label`, 0...1.
    var confidence: Float { probabilities[label] ?? 0 }

    init(label: DrowsinessClass, probabilities: [DrowsinessClass: Float]) {
        self.label = label
        self.probabilities = probabilities
    }

    /// Only the top class is known: the remaining probability is split evenly between the others.
    init(label: DrowsinessClass, confidence: Float) {
        var probabilities: [DrowsinessClass: Float] = [:]
        let rest = (1 - confidence) / Float(DrowsinessClass.allCases.count - 1)
        for other in DrowsinessClass.allCases { probabilities[other] = other == label ? confidence : rest }
        self.init(label: label, probabilities: probabilities)
    }
}
