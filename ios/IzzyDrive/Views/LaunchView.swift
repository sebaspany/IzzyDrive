import SwiftUI

struct LaunchView: View {
    @State private var animate = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 32) {
                ZStack {
                    ForEach(0..<3) { ring in
                        Circle()
                            .stroke(Theme.accent.opacity(0.5), lineWidth: 2)
                            .frame(width: 120, height: 120)
                            .scaleEffect(animate ? 1 + CGFloat(ring + 1) * 0.35 : 1)
                            .opacity(animate ? 0 : 0.8)
                            .animation(
                                .easeOut(duration: 1.6)
                                    .repeatForever(autoreverses: false)
                                    .delay(Double(ring) * 0.35),
                                value: animate
                            )
                    }
                    Circle()
                        .fill(Theme.surface)
                        .frame(width: 120, height: 120)
                    Image(systemName: "eye.fill")
                        .font(.system(size: 46, weight: .semibold))
                        .foregroundColor(Theme.accent)
                }
                VStack(spacing: 8) {
                    Text("IzzyDrive")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("Stay alert. Arrive safe.")
                        .font(.subheadline)
                        .foregroundColor(Theme.secondaryText)
                }
            }
        }
        .onAppear { animate = true }
    }
}
