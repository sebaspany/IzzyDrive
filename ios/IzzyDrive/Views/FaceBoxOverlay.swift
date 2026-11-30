import SwiftUI

/// Draws detected faces over the (mirrored, aspect-filled) camera preview.
/// The tracked face is highlighted; other faces are dashed.
struct FaceBoxOverlay: View {
    let analysis: FrameAnalysis

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(Array(analysis.faces.enumerated()), id: \.offset) { _, face in
                    let isTracked = face == analysis.trackedFace
                    let rect = Self.previewRect(for: face, imageSize: analysis.imageSize, viewSize: geometry.size)
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            isTracked ? Theme.accent : Color.white.opacity(0.6),
                            style: StrokeStyle(lineWidth: isTracked ? 3 : 1.5, dash: isTracked ? [] : [6, 5])
                        )
                        .frame(width: rect.width, height: rect.height)
                        .overlay(alignment: .topLeading) {
                            if isTracked && analysis.faces.count > 1 {
                                Text("Tracking")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.accent, in: Capsule())
                                    .offset(y: -22)
                            }
                        }
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Maps a Vision box (normalized, bottom-left origin, un-mirrored upright frame) to the
    /// preview's coordinate space (top-left origin, horizontally mirrored, aspect fill).
    static func previewRect(for box: CGRect, imageSize: CGSize, viewSize: CGSize, mirrored: Bool = true) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let x = mirrored ? 1 - box.maxX : box.minX
        let y = 1 - box.maxY
        let scale = max(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let scaledWidth = imageSize.width * scale
        let scaledHeight = imageSize.height * scale
        let offsetX = (viewSize.width - scaledWidth) / 2
        let offsetY = (viewSize.height - scaledHeight) / 2
        return CGRect(
            x: offsetX + x * scaledWidth,
            y: offsetY + y * scaledHeight,
            width: box.width * scaledWidth,
            height: box.height * scaledHeight
        )
    }
}
