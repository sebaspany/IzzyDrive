import CoreGraphics
import Foundation

/// Picks the driver's face when Vision returns several.
enum FaceSelection {
    /// Minimum overlap with the previously tracked face to keep tracking it.
    static let stickyIoU: CGFloat = 0.3

    /// `boxes` are Vision-normalized rects (0...1). Keeps the previously tracked face when it is
    /// still visible, otherwise picks the largest face, discounted by distance from the centre.
    static func primaryFace(in boxes: [CGRect], previous: CGRect?) -> CGRect? {
        guard !boxes.isEmpty else { return nil }
        if let previous,
           let sticky = boxes.max(by: { iou($0, previous) < iou($1, previous) }),
           iou(sticky, previous) >= stickyIoU {
            return sticky
        }
        return boxes.max { score($0) < score($1) }
    }

    static func score(_ box: CGRect) -> CGFloat {
        let area = box.width * box.height
        let dx = box.midX - 0.5
        let dy = box.midY - 0.5
        let distance = (dx * dx + dy * dy).squareRoot()
        let maxDistance: CGFloat = 0.7071 // corner of the unit square
        return area * (1 - min(distance / maxDistance, 1) * 0.5)
    }

    static func iou(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else { return 0 }
        let intersectionArea = intersection.width * intersection.height
        let union = a.width * a.height + b.width * b.height - intersectionArea
        return union > 0 ? intersectionArea / union : 0
    }

    /// Median MediaPipe BlazeFace box relative to the Vision box for the same face, measured on 2,562
    /// LFW photos (tools/vision_boxes.swift on macOS vs data-prep's detector): BlazeFace is 4.4% smaller
    /// and its centre sits 1.6% of the box height lower. Median IoU between the two is already 0.80.
    static let trainingBoxScale: CGFloat = 0.956
    static let trainingBoxCenterDown: CGFloat = 0.016

    /// Maps a Vision-normalized face box (bottom-left origin) to the box data-prep would have used.
    static func trainingAlignedBox(_ box: CGRect) -> CGRect {
        let width = box.width * trainingBoxScale
        let height = box.height * trainingBoxScale
        let centerX = box.midX
        let centerY = box.midY - box.height * trainingBoxCenterDown // "down" is -y with a bottom-left origin
        return CGRect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
    }

    /// Pixel rect of a padded face crop, clamped to the image. Matches data-prep's crop:
    /// `padding` of the box size is added on each side.
    static func paddedCropRect(for normalizedBox: CGRect, imageSize: CGSize, padding: CGFloat) -> CGRect? {
        let box = CGRect(
            x: normalizedBox.minX * imageSize.width,
            y: normalizedBox.minY * imageSize.height,
            width: normalizedBox.width * imageSize.width,
            height: normalizedBox.height * imageSize.height
        )
        let padded = box
            .insetBy(dx: -box.width * padding, dy: -box.height * padding)
            .intersection(CGRect(origin: .zero, size: imageSize))
            .integral
        guard !padded.isNull, padded.width >= 1, padded.height >= 1 else { return nil }
        return padded
    }
}
