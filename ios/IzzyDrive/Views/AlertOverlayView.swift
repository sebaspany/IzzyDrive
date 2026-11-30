import SwiftUI

/// High-contrast alert visuals for the three stages.
struct AlertOverlayView: View {
    let stage: AlertStage
    let wakeWordStatus: String?
    let isWakeWordListening: Bool
    let onAcknowledge: () -> Void

    var body: some View {
        switch stage {
        case .none:
            EmptyView()
        case .stage1:
            Stage1Overlay()
        case .stage2:
            Stage2Overlay()
        case .stage3:
            Stage3Overlay(
                wakeWordStatus: wakeWordStatus,
                isWakeWordListening: isWakeWordListening,
                onAcknowledge: onAcknowledge
            )
        }
    }
}

/// Stage 1: bright pulsing border + message. Doesn't block the screen.
private struct Stage1Overlay: View {
    @State private var pulse = false

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .strokeBorder(Theme.caution, lineWidth: pulse ? 22 : 8)
                .opacity(pulse ? 1 : 0.55)
                .ignoresSafeArea()
            Text("Stay alert – consider a break")
                .font(.headline.weight(.bold))
                .foregroundColor(.black)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Theme.caution, in: Capsule())
                .padding(.top, 120)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// Stage 2: full-screen red flash.
private struct Stage2Overlay: View {
    @State private var flash = false

    var body: some View {
        ZStack {
            Theme.danger
                .opacity(flash ? 0.85 : 0.3)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 72, weight: .bold))
                Text("WAKE UP")
                    .font(.system(size: 52, weight: .heavy, design: .rounded))
                Text("Pull over when it's safe")
                    .font(.title3.weight(.semibold))
            }
            .foregroundColor(.white)
            .shadow(radius: 8)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.35).repeatForever(autoreverses: true)) { flash = true }
        }
    }
}

/// Stage 3: solid red screen that needs a tap or the wake word. Never auto-dismisses.
private struct Stage3Overlay: View {
    let wakeWordStatus: String?
    let isWakeWordListening: Bool
    let onAcknowledge: () -> Void
    @State private var pulse = false

    var body: some View {
        ZStack {
            Theme.danger.ignoresSafeArea()
            VStack(spacing: 24) {
                Image(systemName: "hand.tap.fill")
                    .font(.system(size: 80, weight: .bold))
                    .scaleEffect(pulse ? 1.12 : 0.95)
                Text("TAP TO\nACKNOWLEDGE")
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                if isWakeWordListening {
                    Label("or say “I’m awake”", systemImage: "mic.fill")
                        .font(.title3.weight(.bold))
                }
                if let wakeWordStatus, !isWakeWordListening {
                    Text(wakeWordStatus)
                        .font(.footnote.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .opacity(0.9)
                }
                Text("You have shown repeated signs of drowsiness.\nFind a safe place to stop and rest.")
                    .font(.callout.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .opacity(0.9)
            }
            .foregroundColor(.white)
            .padding(32)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onAcknowledge)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Acknowledge", onAcknowledge)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}
