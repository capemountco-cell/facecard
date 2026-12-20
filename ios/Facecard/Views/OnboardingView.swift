import SwiftUI
import CoreImage

/// First-run screen: full-bleed portrait with a live before/after sweep produced by the real retouch engine.
struct OnboardingView: View {
    var onStart: () -> Void
    @State private var after: UIImage?
    @State private var split: CGFloat = 0.5
    @State private var showDoc: LegalDoc?
    private let hero = UIImage(named: "OnboardingHero") ?? UIImage()

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                comparison(size: geo.size)
                    .ignoresSafeArea()
                LinearGradient(colors: [.white.opacity(0), .white.opacity(0.85), .white], startPoint: .top, endPoint: .bottom)
                    .frame(height: geo.size.height * 0.42)
                    .allowsHitTesting(false)
                    .ignoresSafeArea(edges: .bottom)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Facecard").font(.system(size: 24, weight: .bold))
                    Text("Highlight Your Natural Beauty").font(.system(size: 16)).foregroundStyle(.black.opacity(0.8))
                    Button("Let's Start", action: onStart)
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.top, 14)
                    legal.padding(.top, 8)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .overlay(alignment: .top) { BrandPill().padding(.top, 4) }
        }
        .background(Color.white)
        .task { await renderAfter() }
        .sheet(item: $showDoc) { LegalView(doc: $0) }
    }

    @ViewBuilder private func comparison(size: CGSize) -> some View {
        ZStack(alignment: .leading) {
            Image(uiImage: hero).resizable().scaledToFill()
                .frame(width: size.width, height: size.height + 100).clipped()
            if let after {
                Image(uiImage: after).resizable().scaledToFill()
                    .frame(width: size.width, height: size.height + 100).clipped()
                    .mask(alignment: .leading) { Rectangle().frame(width: size.width * split) }
                Rectangle().fill(.white).frame(width: 1.5, height: size.height + 100)
                    .offset(x: size.width * split)
                    .shadow(color: .black.opacity(0.2), radius: 2)
            }
        }
        .frame(width: size.width, height: size.height + 100)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { split = min(1, max(0, $0.location.x / size.width)) })
        .accessibilityLabel("Before and after preview")
    }

    private var legal: some View {
        HStack(spacing: 0) {
            Text("By continuing, you agree to our ").foregroundStyle(Theme.secondaryText)
            Button("Privacy Policy") { showDoc = .privacy }.underline()
            Text(" and ").foregroundStyle(Theme.secondaryText)
            Button("Terms") { showDoc = .terms }.underline()
        }
        .font(.system(size: 12))
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    private func renderAfter() async {
        guard let cg = hero.cgImage else { return }
        let analysis = await FaceAnalyzer.analyze(cg)
        let input = EditInput(image: CIImage(cgImage: cg), face: analysis.face, personMask: analysis.personMask)
        let img: UIImage? = await Task.detached {
            var out = EffectEngine.apply(.retouch(.auto), level: 1, to: input)
            out = EffectEngine.apply(.makeup(.natural), level: 0.6, to: EditInput(image: out, face: analysis.face))
            out = EffectEngine.apply(.glow(.glow), level: 0.4, to: EditInput(image: out))
            return Renderer.shared.uiImage(out)
        }.value
        after = img
        withAnimation(.easeInOut(duration: 1.6).repeatCount(1)) { split = 0.62 }
    }
}

enum LegalDoc: String, Identifiable {
    case privacy = "Privacy Policy", terms = "Terms of Use", processing = "Content Processing"
    var id: String { rawValue }
    var body: String {
        switch self {
        case .privacy:
            return """
            Facecard edits photos on your iPhone. Retouch, Makeup, Hair colors, Reshape, Filters, Adjustments, Glow, Backgrounds, Blur and Crop run entirely on your device and your photos never leave it.

            AI tools (Beards, Hairstyles, Smiles, Emotions, Age, Gender, Glasses, Headshots, Remover and Hair) send a downscaled copy of the current photo to Facecard's server, which forwards it to an AI image model to create the edit and returns the result. Facecard's server does not store your photos.

            Your projects are stored privately in the app's storage. Delete a project from the editor's menu, or clear all projects in Settings. We don't use analytics or advertising trackers.
            """
        case .terms:
            return """
            Only edit photos you own or have permission to edit, and don't use Facecard to create content that deceives, harasses or impersonates others.

            AI results are generated automatically and may contain mistakes. Facecard is provided as is, without warranties.
            """
        case .processing:
            return """
            AI tools process your photo in the cloud. When you tap an AI option, a copy of the photo (max 1024 px) is sent securely to Facecard's server and an AI image model, used only to produce your edit, and not kept afterwards.

            By tapping Agree you confirm you have permission to edit the people shown in the photo. On-device tools never upload anything.
            """
        }
    }
}

struct LegalView: View {
    let doc: LegalDoc
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                Text(doc.body).font(.system(size: 16)).padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(doc.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
