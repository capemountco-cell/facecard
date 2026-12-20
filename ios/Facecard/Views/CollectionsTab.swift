import SwiftUI
import SwiftData

struct CollectionsTab: View {
    @Query(sort: \EditProject.updatedAt, order: .reverse) private var projects: [EditProject]
    let open: (EditProject) -> Void
    @State private var showSaved = false
    @State private var tip: Tip?

    private var saved: [EditProject] { projects.filter(\.isSaved) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Last Edited").font(.system(size: 17, weight: .semibold)).padding(.horizontal, 20).padding(.top, 4)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        if projects.isEmpty {
                            ForEach(0..<4) { i in
                                RoundedRectangle(cornerRadius: 12).fill(.white)
                                    .frame(width: 104, height: 104)
                                    .overlay { if i == 0 { Image(systemName: "clock.arrow.circlepath").font(.system(size: 34)).foregroundStyle(.gray.opacity(0.5)) } }
                            }
                        } else {
                            ForEach(projects.prefix(20)) { p in
                                Button { open(p) } label: { ProjectThumb(project: p, size: 104) }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Edited photo from \(p.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                }
                if projects.isEmpty {
                    Text("Last edited photos will appear here").font(.system(size: 13)).foregroundStyle(Theme.secondaryText).padding(.horizontal, 20)
                }
                Divider().padding(.horizontal, 20).padding(.vertical, 12)

                Button { showSaved = true } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 22)).foregroundStyle(.gray)
                            .frame(width: 56, height: 56).background(RoundedRectangle(cornerRadius: 12).fill(.white))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Saved Photos").font(.system(size: 17, weight: .semibold)).foregroundStyle(.black)
                            Text(saved.isEmpty ? "No saved photos yet" : "\(saved.count) saved photo\(saved.count == 1 ? "" : "s")")
                                .font(.system(size: 14)).foregroundStyle(Theme.secondaryText)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.gray)
                    }
                    .padding(.horizontal, 20)
                    .frame(minHeight: 60)
                }
                .buttonStyle(.plain)
                Divider().padding(.horizontal, 20).padding(.vertical, 12)

                HStack(spacing: 4) {
                    Text("Tips & Tricks").font(.system(size: 22, weight: .bold))
                    Image(systemName: "chevron.right").font(.system(size: 18, weight: .bold))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 6)
                ForEach(Tip.all) { t in
                    Button { tip = t } label: { TipRow(tip: t) }.buttonStyle(.plain)
                }
            }
            .padding(.bottom, 16)
        }
        .sheet(isPresented: $showSaved) { SavedPhotosView(projects: saved, open: { p in showSaved = false; open(p) }) }
        .sheet(item: $tip) { t in
            NavigationStack {
                ScrollView { Text(t.body).font(.system(size: 17)).padding(20).frame(maxWidth: .infinity, alignment: .leading) }
                    .navigationTitle(t.title).navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium])
        }
    }
}

struct ProjectThumb: View {
    let project: EditProject
    var size: CGFloat
    @State private var image: UIImage?
    var body: some View {
        RoundedRectangle(cornerRadius: 12).fill(.white)
            .frame(width: size, height: size)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .task(id: project.updatedAt) { image = ImageStore.shared.load(project.thumbnailFile) }
    }
}

struct SavedPhotosView: View {
    let projects: [EditProject]
    let open: (EditProject) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Group {
                if projects.isEmpty {
                    ContentUnavailableView("No Saved Photos", systemImage: "square.and.arrow.down",
                                           description: Text("Tap Save in the editor to add an edit to your Photos library."))
                } else {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(projects) { p in
                                Button { open(p) } label: {
                                    GeometryReader { g in ProjectThumb(project: p, size: g.size.width) }.aspectRatio(1, contentMode: .fit)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .background(Theme.background)
            .navigationTitle("Saved Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct Tip: Identifiable {
    let id: String
    let title: String
    let summary: String
    let symbol: String
    let body: String

    static let all: [Tip] = [
        Tip(id: "strength", title: "Pick the Strength", summary: "Most tools have an A–E picker. A is subtle, E is the strongest version of the effect.",
            symbol: "dial.medium",
            body: "Open a tool such as Retouch, Makeup or Hair colors and choose an option. Use the A–E picker above the options to set the strength: A is the most subtle and E the strongest. Thumbnails update to match."),
        Tip(id: "compare", title: "Compare Before & After", summary: "Press and hold the photo, or the split button, to see what you started with.",
            symbol: "rectangle.split.2x1",
            body: "In the editor, press and hold anywhere on the photo to see the original. Inside a tool, hold the split button in the bottom-right corner of the photo to compare with the version before that tool."),
        Tip(id: "heal", title: "Heal Trouble Spots", summary: "Open Retouch, choose Heal and tap blemishes to remove them.",
            symbol: "bandage",
            body: "Open Retouch and choose Heal, then tap each blemish on the photo. Each tap blends the spot with the surrounding skin. Use the eraser to clear the spots and start again, then tap Apply."),
        Tip(id: "stack", title: "Stack Multiple Edits", summary: "Apply one tool, then open another. Undo and redo any step from the top bar.",
            symbol: "square.stack.3d.up",
            body: "Every time you tap Apply, the edit is added to your photo. Open another tool to keep editing. Undo and redo at the top of the editor step through your changes, and your project is saved automatically to Last Edited."),
    ]
}

struct TipRow: View {
    let tip: Tip
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: tip.symbol)
                .font(.system(size: 26))
                .foregroundStyle(Theme.brand)
                .frame(width: 64, height: 80)
                .background(RoundedRectangle(cornerRadius: 12).fill(.white))
            VStack(alignment: .leading, spacing: 4) {
                Text(tip.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(.black)
                Text(tip.summary).font(.system(size: 13)).foregroundStyle(Theme.secondaryText).lineLimit(3)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.gray)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
