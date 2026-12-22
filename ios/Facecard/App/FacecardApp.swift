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
    var body: some View { HomeView() }
}
