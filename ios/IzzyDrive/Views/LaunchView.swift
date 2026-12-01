import SwiftUI

struct LaunchView: View {
    @State private var animate = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack {
                Spacer()
                FooterScene()
            }
            .ignoresSafeArea(edges: .bottom)
            VStack(spacing: 28) {
                ZStack {
                    ForEach(0..<3) { ring in
                        Circle()
                            .stroke(Theme.accent.opacity(0.55), lineWidth: 2)
                            .frame(width: 130, height: 130)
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
                        .overlay(Circle().strokeBorder(Theme.mintBorder, lineWidth: 2))
                        .frame(width: 130, height: 130)
                    AppLogo(size: 40)
                }
                VStack(spacing: 10) {
                    Text("IzzyDrive")
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.ink)
                    Text("Safe driving companion")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Theme.ink)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Theme.mint))
                }
            }
            .padding(.bottom, 80)
        }
        .onAppear { animate = true }
    }
}
