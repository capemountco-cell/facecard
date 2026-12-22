import SwiftUI

enum Theme {
    static let accent = Color(red: 0.20, green: 0.47, blue: 0.96)          // FaceApp-style system blue
    static let background = Color(red: 0.949, green: 0.949, blue: 0.957)   // light grouped gray
    static let tray = Color(red: 0.925, green: 0.925, blue: 0.933)
    static let card = Color.white
    static let secondaryText = Color(red: 0.43, green: 0.43, blue: 0.46)
    static let hairline = Color.black.opacity(0.08)
    static let brand = LinearGradient(colors: [Color(red: 0.48, green: 0.55, blue: 1.0), Color(red: 0.90, green: 0.43, blue: 0.86)],
                                      startPoint: .leading, endPoint: .trailing)
    static let brandSoft = LinearGradient(colors: [Color(red: 0.89, green: 0.91, blue: 1.0), Color(red: 0.98, green: 0.89, blue: 0.97)],
                                          startPoint: .leading, endPoint: .trailing)
}

/// "Facecard" gradient wordmark pill, like the header pill in the reference.
struct BrandPill: View {
    var body: some View {
        Text("Facecard")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(Theme.brand)
            .padding(.horizontal, 18).padding(.vertical, 6)
            .background(Capsule().fill(Theme.brandSoft))
    }
}

/// 44pt circular chrome button used across the app.
struct CircleIconButton: View {
    let symbol: String
    var size: CGFloat = 44
    var weight: Font.Weight = .semibold
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: weight))
                .foregroundStyle(.black)
                .frame(width: size, height: size)
                .background(Circle().fill(.white))
                .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.06), radius: 4, y: 1)
        }
        .buttonStyle(.plain)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Capsule().fill(Theme.accent.opacity(configuration.isPressed ? 0.8 : 1)))
            .contentShape(Capsule())
    }
}

struct Toast: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(Capsule().fill(.black.opacity(0.8)))
    }
}

/// Shrinks a control slightly while it's pressed, springing back on release.
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
