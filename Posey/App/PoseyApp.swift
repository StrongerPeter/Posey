import SwiftUI
import PoseyCore
import PoseyDesign

@main
struct PoseyApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    var body: some View {
        ZStack {
            PoseyTheme.ground.ignoresSafeArea()
            Text("Posey")
                .font(PoseyTheme.displayFont(size: 56))
                .foregroundStyle(PoseyTheme.ink)
        }
    }
}
