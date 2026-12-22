import SwiftUI
import SwiftData

// MARK: - Logic

enum EditsFilter: String, CaseIterable, Identifiable {
    case all = "All", unsaved = "Not saved", saved = "Saved"
    var id: String { rawValue }
}

extension EditProject {
    /// A project counts as an edit once at least one tool has been applied.
    var isEdited: Bool { !appliedTools.isEmpty }
    /// True when the latest version of the edit isn't in the Photos library yet.
    var needsSave: Bool {
        guard let saved = savedToPhotosAt else { return true }
        return updatedAt > saved.addingTimeInterval(1)
    }
    /// Short name for the most recent edit, shown on the tile: the exact shade or look when
    /// there is one ("Lime Green", "Stubble"), otherwise the tool ("Adjustments").
    var editLabel: String { lastOption ?? appliedTools.first ?? "Edited" }
}

/// What the Edits tab shows for a list of projects (newest first).
struct EditsSummary {
    let edits: [EditProject]
    init(_ projects: [EditProject]) { edits = projects.filter(\.isEdited) }

    var unsaved: [EditProject] { edits.filter(\.needsSave) }
    var saved: [EditProject] { edits.filter { !$0.needsSave } }
    /// Filter chips only help once there are enough edits to scroll through.
    var showsFilters: Bool { edits.count >= 4 }
    /// With only a few edits the screen has room, so the tips row sits under the grid.
    var showsTips: Bool { edits.count <= 6 }

    func items(_ filter: EditsFilter) -> [EditProject] {
        switch filter {
        case .all: return edits
        case .unsaved: return unsaved
        case .saved: return saved
        }
    }

    func count(_ filter: EditsFilter) -> Int { items(filter).count }

    static func countText(_ n: Int) -> String { "\(n) edited photo\(n == 1 ? "" : "s")" }
    static func bannerText(_ n: Int) -> String { n == 1 ? "1 edit isn't in Photos yet" : "\(n) edits aren't in Photos yet" }
}

// MARK: - View

struct EditsTab: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \EditProject.updatedAt, order: .reverse) private var projects: [EditProject]
    let open: (EditProject) -> Void
    let openMany: ([EditProject]) -> Void
    let showSettings: () -> Void
    @Binding var selecting: Bool

    @State private var filter: EditsFilter = .all
    @State private var selected: Set<UUID> = []
    @State private var busy: String?
    @State private var toast: String?
    @State private var errorText: String?
    @State private var confirmDelete = false
    @State private var shareURLs: [URL] = []
    @State private var showShare = false
    @State private var tipsOpen = false
    @State private var tip: Tip?

    private var summary: EditsSummary { EditsSummary(projects) }
    private var visible: [EditProject] { summary.showsFilters ? summary.items(filter) : summary.edits }
    private var selection: [EditProject] { visible.filter { selected.contains($0.id) } }

    var body: some View {
        let s = summary
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(s)
                if !selecting, !s.unsaved.isEmpty { saveBanner(s).padding(.top, 14) }
                if !selecting, s.showsFilters { chips(s).padding(.top, 14) }
                grid.padding(.top, 12)
                if s.edits.isEmpty { emptyState }
                if !selecting, s.showsTips { tipsCard.padding(.top, 20).padding(.horizontal, 20) }
                if !selecting, s.showsTips, !s.edits.isEmpty {
                    Text("The grid grows as you edit more photos.")
                        .font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                        .padding(.horizontal, 24).padding(.top, 12)
                }
            }
            .padding(.bottom, selecting ? 110 : 20)
        }
        .overlay(alignment: .bottom) { if selecting { actionBar.padding(.horizontal, 12).padding(.bottom, 8).transition(.move(edge: .bottom).combined(with: .opacity)) } }
        .overlay { if let busy { ProgressView(busy).controlSize(.large).padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18)) } }
        .overlay(alignment: .top) { if let toast { Toast(text: toast).padding(.top, 8).transition(.opacity) } }
        .onChange(of: selecting) { _, on in if !on { selected = [] } }
        .onChange(of: s.edits.count) { _, n in if n == 0 { selecting = false } }
        .confirmationDialog(deleteTitle, isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { deleteSelected() }
        } message: { Text("Copies already saved to your Photos library are kept.") }
        .sheet(isPresented: $showShare) { ActivityView(items: shareURLs).ignoresSafeArea() }
        .sheet(item: $tip) { t in
            NavigationStack {
                ScrollView { Text(t.body).font(.system(size: 17)).padding(20).frame(maxWidth: .infinity, alignment: .leading) }
                    .navigationTitle(t.title).navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium])
        }
        .alert("Couldn't finish", isPresented: .constant(errorText != nil), actions: { Button("OK") { errorText = nil } }, message: { Text(errorText ?? "") })
    }

    // MARK: Header

    @ViewBuilder private func header(_ s: EditsSummary) -> some View {
        if selecting {
            HStack {
                pill("Cancel") { withAnimation(.snappy) { selecting = false } }
                Spacer()
                Text(selected.isEmpty ? "Select photos" : "\(selected.count) selected").font(.system(size: 17, weight: .semibold))
                Spacer()
                pill(selected.count == visible.count ? "Deselect" : "Select all", color: Theme.accent) {
                    selected = selected.count == visible.count ? [] : Set(visible.map(\.id))
                }
            }
            .frame(height: 44)
            .padding(.horizontal, 20).padding(.top, 8)
            let unsavedPicked = selection.filter(\.needsSave).count
            Text(unsavedPicked > 0 ? "Tap photos to pick them. \(unsavedPicked) of these \(unsavedPicked == 1 ? "isn't" : "aren't") saved yet." : "Tap photos to pick them.")
                .font(.system(size: 15)).foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 20).padding(.top, 10)
        } else {
            HStack(spacing: 8) {
                Text("Edits").font(.system(size: 30, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if !s.edits.isEmpty { pill("Select") { withAnimation(.snappy) { selecting = true } } }
                CircleIconButton(symbol: "gearshape", weight: .regular, action: showSettings).accessibilityLabel("Settings")
            }
            .frame(height: 44)
            .padding(.horizontal, 20).padding(.top, 8)
            Text(EditsSummary.countText(s.edits.count))
                .font(.system(size: 15)).foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 20).padding(.top, 2)
        }
    }

    private func pill(_ title: String, color: Color = .black, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(color)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(Capsule().fill(.white))
                .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func saveBanner(_ s: EditsSummary) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.to.line").font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color(red: 0.76, green: 0.37, blue: 0))
                .frame(width: 32, height: 32).background(Circle().fill(Color(red: 1, green: 0.945, blue: 0.878)))
                .accessibilityHidden(true)
            Text(EditsSummary.bannerText(s.unsaved.count)).font(.system(size: 15)).foregroundStyle(.black)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { Task { await save(s.unsaved) } } label: {
                Text(s.unsaved.count == 1 ? "Save" : "Save all").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(minHeight: 44).background(Capsule().fill(.black))
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 16).fill(.white))
        .padding(.horizontal, 20)
    }

    private func chips(_ s: EditsSummary) -> some View {
        HStack(spacing: 8) {
            ForEach(EditsFilter.allCases) { f in
                Button { withAnimation(.snappy) { filter = f } } label: {
                    Text("\(f.rawValue) \(s.count(f))")
                        .font(.system(size: 14, weight: filter == f ? .semibold : .medium))
                        .foregroundStyle(filter == f ? .white : .black)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .background(Capsule().fill(filter == f ? Color.black : .white))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .accessibilityAddTraits(filter == f ? .isSelected : [])
            }
        }
        .padding(.horizontal, 20)
    }

    // MARK: Grid

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
            ForEach(visible) { p in
                let isOn = selected.contains(p.id)
                Button {
                    if selecting {
                        if isOn { selected.remove(p.id) } else { selected.insert(p.id) }
                    } else {
                        open(p)
                    }
                } label: {
                    EditTile(project: p, selecting: selecting, selected: isOn)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(p.editLabel), \(p.needsSave ? "not saved" : "saved")")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No edits yet").font(.system(size: 17, weight: .semibold))
            Text("Pick a photo from the Photos tab. Everything you edit shows up here, ready to save or share.")
                .font(.system(size: 15)).foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 20).padding(.top, 8)
    }

    // MARK: Tips

    private var tipsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { tipsOpen.toggle() } } label: {
                HStack(spacing: 12) {
                    Image(systemName: "lightbulb").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(red: 0.36, green: 0.29, blue: 0.92))
                        .frame(width: 32, height: 32).background(Circle().fill(Color(red: 0.93, green: 0.94, blue: 1)))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(Tip.all.count) quick tips").font(.system(size: 15, weight: .semibold)).foregroundStyle(.black)
                        Text("Strength, compare, heal, stacking").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(.gray)
                        .rotationEffect(.degrees(tipsOpen ? 180 : 0))
                }
                .padding(.horizontal, 14).frame(minHeight: 60).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(tipsOpen ? "Hides the tips" : "Shows the tips")
            if tipsOpen {
                ForEach(Tip.all) { t in
                    Button { tip = t } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.black)
                            Text(t.summary).font(.system(size: 14)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.leading, 58).padding(.trailing, 16).padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.bottom, 4)
            }
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(.white))
    }

    // MARK: Batch actions

    private var actionBar: some View {
        let n = selection.count
        return HStack(spacing: 4) {
            action(n > 0 ? "Save \(n)" : "Save", symbol: "arrow.down.to.line") { Task { await save(selection) } }
            action("Share", symbol: "square.and.arrow.up") { share(selection) }
            action("Edit again", symbol: "pencil") { let picked = selection; selecting = false; openMany(picked) }
            action("Delete", symbol: "trash", color: Color(red: 0.77, green: 0.13, blue: 0.10)) { confirmDelete = true }
        }
        .disabled(n == 0)
        .opacity(n == 0 ? 0.5 : 1)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 24).fill(.white).shadow(color: .black.opacity(0.12), radius: 12, y: 4))
    }

    private func action(_ title: String, symbol: String, color: Color = .black, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 20))
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var deleteTitle: String { selection.count == 1 ? "Delete this edit?" : "Delete \(selection.count) edits?" }

    private func save(_ items: [EditProject]) async {
        guard !items.isEmpty else { return }
        var done = 0
        for (i, p) in items.enumerated() {
            busy = items.count == 1 ? "Saving…" : "Saving \(i + 1) of \(items.count)…"
            guard let img = ImageStore.shared.load(p.currentFile) else { continue }
            do {
                try await PhotoLibrary.saveToPhotos(img)
                p.savedToPhotosAt = .now
                done += 1
            } catch {
                errorText = error.localizedDescription
                break
            }
        }
        try? context.save()
        busy = nil
        if done > 0 {
            selecting = false
            show(done == 1 ? "Saved to Photos" : "Saved \(done) photos")
        }
    }

    private func share(_ items: [EditProject]) {
        shareURLs = items.map { ImageStore.shared.url(for: $0.currentFile) }.filter { FileManager.default.fileExists(atPath: $0.path) }
        if !shareURLs.isEmpty { showShare = true }
    }

    private func deleteSelected() {
        let items = selection
        for p in items {
            ImageStore.shared.delete(p.allFiles)
            context.delete(p)
        }
        try? context.save()
        selecting = false
        show(items.count == 1 ? "Edit deleted" : "\(items.count) edits deleted")
    }

    private func show(_ text: String) {
        withAnimation { toast = text }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { if toast == text { toast = nil } }
        }
    }
}

struct EditTile: View {
    let project: EditProject
    var selecting = false
    var selected = false
    @State private var image: UIImage?

    var body: some View {
        Color.white
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) } }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                Text(project.editLabel).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.62)))
                    .padding(6)
            }
            .overlay(alignment: .topTrailing) {
                if selecting {
                    ZStack {
                        Circle().fill(selected ? Theme.accent : .black.opacity(0.25))
                        Circle().stroke(.white, lineWidth: 2)
                        if selected { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) }
                    }
                    .frame(width: 24, height: 24).padding(6)
                } else if project.needsSave {
                    Text("Not saved").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(red: 0.66, green: 0.31, blue: 0))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 8).fill(.white))
                        .padding(6)
                }
            }
            .overlay { if selected { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.accent, lineWidth: 3) } }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .task(id: project.updatedAt) { image = ImageStore.shared.load(project.thumbnailFile) }
    }
}

/// System share sheet for files.
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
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
            body: "Every time you tap Apply, the edit is added to your photo. Open another tool to keep editing. Undo and redo at the top of the editor step through your changes, and your project is saved automatically to the Edits tab."),
    ]
}
