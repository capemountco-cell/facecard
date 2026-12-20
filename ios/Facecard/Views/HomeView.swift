import SwiftUI
import SwiftData
import PhotosUI
import Photos

enum HomeTab: String, CaseIterable { case photos = "Photos", collections = "Collections" }

/// Identifies the editor session presented full-screen.
struct EditorSession: Identifiable {
    let id = UUID()
    let model: EditorModel
}

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @State private var library = PhotoLibrary()
    @State private var tab: HomeTab = .photos
    @State private var session: EditorSession?
    @State private var showSettings = false
    @State private var showCamera = false
    @State private var showAlbums = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch tab {
                case .photos: PhotosTab(library: library, showAlbums: $showAlbums, open: openAsset)
                case .collections: CollectionsTab(open: openProject)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            bottomBar
        }
        .background(Theme.background.ignoresSafeArea())
        .overlay { if loading { ProgressView().controlSize(.large).padding(28).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18)) } }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showAlbums) { AlbumsSheet(library: library) }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { img in if let img { Task { await startProject(with: img) } } }.ignoresSafeArea()
        }
        .fullScreenCover(item: $session) { EditorView(model: $0.model) }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                loading = true
                defer { loading = false; pickerItem = nil }
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    await startProject(with: img)
                } else {
                    error = "Couldn't open that photo."
                }
            }
        }
        .alert("Something went wrong", isPresented: .constant(error != nil), actions: { Button("OK") { error = nil } }, message: { Text(error ?? "") })
        .task { if library.hasAccess { library.reload() } }
    }

    private var header: some View {
        HStack {
            Spacer()
            CircleIconButton(symbol: "gearshape", weight: .regular) { showSettings = true }
                .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            CircleIconButton(symbol: "camera", size: 52, weight: .regular) { showCamera = true }
                .accessibilityLabel("Take photo")
            HStack(spacing: 0) {
                ForEach(HomeTab.allCases, id: \.self) { t in
                    Button { withAnimation(.snappy) { tab = t } } label: {
                        Text(t.rawValue)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Capsule().fill(tab == t ? Theme.background : .clear))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(Capsule().fill(.white))
            .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.06), radius: 4, y: 1)
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 21))
                    .symbolRenderingMode(.multicolor)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(.white))
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.06), radius: 4, y: 1)
            }
            .accessibilityLabel("Choose from Photos")
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(Theme.background)
    }

    private func openAsset(_ asset: PHAsset) {
        Task {
            loading = true
            defer { loading = false }
            guard let img = await library.fullImage(for: asset) else { error = "Couldn't load this photo."; return }
            await startProject(with: img)
        }
    }

    private func startProject(with raw: UIImage) async {
        let img = raw.normalized(maxEdge: 2048)
        let project = EditProject()
        do {
            try ImageStore.shared.save(img, name: project.originalFile)
            try ImageStore.shared.save(img, name: project.currentFile)
            try ImageStore.shared.save(ImageStore.thumbnail(of: img), name: project.thumbnailFile, quality: 0.85)
        } catch {
            self.error = "Couldn't create a project: \(error.localizedDescription)"
            return
        }
        context.insert(project)
        try? context.save()
        session = EditorSession(model: EditorModel(project: project, original: img, current: img))
    }

    private func openProject(_ project: EditProject) {
        guard let original = ImageStore.shared.load(project.originalFile) else {
            error = "This project's photo is missing."; return
        }
        let current = ImageStore.shared.load(project.currentFile) ?? original
        session = EditorSession(model: EditorModel(project: project, original: original.normalized(), current: current.normalized()))
    }
}

// MARK: - Photos tab

struct PhotosTab: View {
    let library: PhotoLibrary
    @Binding var showAlbums: Bool
    let open: (PHAsset) -> Void
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        if library.hasAccess {
            VStack(spacing: 0) {
                HStack {
                    Button { showAlbums = true } label: {
                        HStack(spacing: 6) {
                            Text(library.selectedAlbum?.title ?? library.filter.rawValue).font(.system(size: 28, weight: .bold))
                            Image(systemName: "chevron.down").font(.system(size: 15, weight: .bold))
                        }
                        .foregroundStyle(.black)
                        .frame(minHeight: 44)
                    }
                    .accessibilityLabel("Choose album")
                    Spacer()
                    if library.isScanning { ProgressView().controlSize(.small).accessibilityLabel("Finding faces") }
                    if library.status == .limited {
                        Button("Manage") { presentLimitedPicker() }.font(.system(size: 15, weight: .medium))
                    }
                }
                .padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PhotoFilter.allCases) { f in
                            let on = library.filter == f
                            Button {
                                library.filter = f
                            } label: {
                                Text(f.rawValue)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(on ? .white : .black)
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 44)
                                    .background(Capsule().fill(on ? Color.black : Color.white).frame(height: 36))
                                    .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.5).frame(height: 36))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 6)
                if library.assets.isEmpty {
                    ContentUnavailableView(library.isScanning ? "Finding \(library.filter.rawValue)…" : "No \(library.filter.rawValue)",
                                           systemImage: library.filter == .groups ? "person.3" : (library.filter == .couples ? "person.2" : "person.crop.square"),
                                           description: Text(library.isScanning ? "Facecard is looking for faces in your recent photos." : "Try another filter, take a photo, or pick one from your library."))
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(library.assets, id: \.localIdentifier) { asset in
                                AssetCell(asset: asset, library: library)
                                    .onTapGesture { open(asset) }
                            }
                        }
                    }
                }
            }
        } else {
            AddPhotosCard(denied: library.status == .denied || library.status == .restricted) {
                Task { await library.requestAccess() }
            }
            .padding(.horizontal, 16)
        }
    }

    private func presentLimitedPicker() {
        guard let root = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
        var top = root
        while let p = top.presentedViewController { top = p }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top) { _ in Task { @MainActor in library.reload() } }
    }
}

struct AssetCell: View {
    let asset: PHAsset
    let library: PhotoLibrary
    @State private var image: UIImage?
    var body: some View {
        Color.white.opacity(0.6)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: asset.localIdentifier) { image = await library.thumbnail(for: asset, side: 300) }
            .accessibilityLabel("Photo")
            .accessibilityAddTraits(.isButton)
    }
}

struct AddPhotosCard: View {
    let denied: Bool
    let action: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            ZStack {
                RoundedRectangle(cornerRadius: 36).fill(.white.opacity(0.7))
                    .overlay(RoundedRectangle(cornerRadius: 36).stroke(.white, lineWidth: 6))
                    .frame(width: 250, height: 300)
                    .shadow(color: Color.purple.opacity(0.12), radius: 30)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(64), spacing: 8), count: 3), spacing: 8) {
                    ForEach(0..<9) { i in
                        RoundedRectangle(cornerRadius: 10)
                            .fill(LinearGradient(colors: [Color.pink.opacity(0.10 + Double(i % 3) * 0.04), Color.blue.opacity(0.08)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(height: 64)
                    }
                }
                .frame(width: 210)
            }
            .padding(.bottom, 4)
            VStack(spacing: 0) {
                Text("Add Photos").foregroundStyle(Theme.brand)
                Text("for Editing")
            }
            .font(.system(size: 28, weight: .bold))
            Text(denied
                 ? "Facecard doesn't have access to your photos. Allow access in Settings, or pick a single photo with the button below."
                 : "Facecard shows your photos here so you can pick one to edit. Photos stay on your device unless you use an AI tool.")
                .font(.system(size: 15))
                .foregroundStyle(.black.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
            Button(denied ? "Open Settings" : "Continue") {
                if denied, let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } else { action() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, 12)
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 28).fill(LinearGradient(colors: [.white, Color(red: 0.97, green: 0.96, blue: 1)], startPoint: .top, endPoint: .bottom)))
        .padding(.vertical, 8)
    }
}

struct AlbumsSheet: View {
    let library: PhotoLibrary
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                row(title: "All Albums", count: library.allPhotosCount, album: nil)
                ForEach(library.albums) { a in row(title: a.title, count: a.count, album: a) }
            }
            .listStyle(.plain)
            .navigationTitle("Albums")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CircleIconButton(symbol: "xmark", size: 34) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(title: String, count: Int, album: AlbumInfo?) -> some View {
        Button {
            library.selectedAlbum = album
            library.reload()
            dismiss()
        } label: {
            HStack(spacing: 14) {
                AlbumCover(album: album, library: library)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16)).foregroundStyle(.black)
                    Text("\(count)").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                if library.selectedAlbum?.id == album?.id { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
            }
            .frame(minHeight: 56)
        }
    }
}

struct AlbumCover: View {
    let album: AlbumInfo?
    let library: PhotoLibrary
    @State private var image: UIImage?
    var body: some View {
        RoundedRectangle(cornerRadius: 8).fill(Theme.background)
            .frame(width: 50, height: 50)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .task {
                let opts = PHFetchOptions()
                opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
                opts.fetchLimit = 1
                let r = album?.collection.map { PHAsset.fetchAssets(in: $0, options: opts) } ?? PHAsset.fetchAssets(with: .image, options: opts)
                if let a = r.firstObject { image = await library.thumbnail(for: a, side: 120) }
            }
    }
}
