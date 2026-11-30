import SwiftUI

/// Shows the branded launch screen briefly, then the main screen.
struct RootView: View {
    @State private var isLaunching = true

    var body: some View {
        ZStack {
            if isLaunching {
                LaunchView()
                    .transition(.opacity)
            } else {
                MainView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: isLaunching)
        .task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            isLaunching = false
        }
    }
}
