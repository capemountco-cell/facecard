import SwiftUI
import CoreImage

enum LegalDoc: String, Identifiable {
    case privacy = "Privacy Policy", terms = "Terms of Use", processing = "Content Processing"
    var id: String { rawValue }
    var body: String {
        switch self {
        case .privacy:
            return """
            Facecard edits photos on your iPhone. Retouch, Makeup, Hair colors, Reshape, Filters, Adjustments, Glow, Backgrounds, Blur and Crop run entirely on your device and your photos never leave it.

            AI tools (Beards, Hairstyles, Smiles, Emotions, Age, Gender, Glasses, Headshots, Remover and Hair) send a downscaled copy of the current photo to Facecard's server, which forwards it to an AI image model to create the edit and returns the result. Facecard's server does not store your photos.

            When you open a photo, a small crop of the main face (max 384 px) is sent to the same server so Facecard can show the matching tool set (for example Beards or Makeup). Turn this off in Settings with "Pick Tools for Each Photo".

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
