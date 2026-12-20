import SwiftUI
import SwiftData

@main
struct FacecardApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.light)
                .tint(Theme.accent)
        }
        .modelContainer(for: EditProject.self)
    }
}

struct RootView: View {
    @AppStorage("onboarded") private var onboarded = false
    var body: some View {
        if onboarded {
            HomeView()
        } else {
            OnboardingView { withAnimation(.easeInOut) { onboarded = true } }
        }
    }
}
