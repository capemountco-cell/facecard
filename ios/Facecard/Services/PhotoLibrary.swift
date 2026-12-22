import Photos
import UIKit
import Observation

struct AlbumInfo: Identifiable, Hashable {
    let id: String
    let title: String
    let count: Int
    let collection: PHAssetCollection?
}

@MainActor
@Observable
final class PhotoLibrary {
    var status: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    var assets: [PHAsset] = []
    /// All assets of the current source (album or library) before the face filter.
    private var sourceAssets: [PHAsset] = []
    private var selfieIDs: Set<String> = []
    var filter: PhotoFilter = .selfies { didSet { applyFilter() } }
    var isScanning = false
    /// False until the library has been read once (the grid shows placeholders meanwhile).
    var hasLoaded = false
    /// Face scan progress over the recent photos: how many are done, out of how many.
    var scanDone = 0
    var scanTotal = 0
    var albums: [AlbumInfo] = []
    var selectedAlbum: AlbumInfo?
    private let manager = PHCachingImageManager()
    @ObservationIgnored private var observer: LibraryObserver?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?

    init() {
        // Refresh the grid when the library changes (e.g. an edit saved from Facecard).
        observer = LibraryObserver { [weak self] in
            Task { @MainActor in self?.scheduleReload() }
        }
    }

    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            reload()
        }
    }

    var hasAccess: Bool { status == .authorized || status == .limited }

    func requestAccess() async {
        status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        if hasAccess { reload() }
    }

    func reload() {
        guard hasAccess else { return }
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let result: PHFetchResult<PHAsset>
        if let c = selectedAlbum?.collection {
            result = PHAsset.fetchAssets(in: c, options: opts)
        } else {
            result = PHAsset.fetchAssets(with: opts)
        }
        var list: [PHAsset] = []
        list.reserveCapacity(min(result.count, 3000))
        result.enumerateObjects { a, i, stop in
            list.append(a)
            if i >= 2999 { stop.pointee = true }
        }
        sourceAssets = list
        loadSelfieIDs()
        applyFilter()
        loadAlbums()
        // Count faces in recent photos so Selfies / Couples / Groups can be shown.
        let recent = Array(list.prefix(1500))
        updateScanProgress(recent)
        hasLoaded = true
        FaceIndex.shared.scan(recent) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.applyFilter()
                self.updateScanProgress(recent)
            }
        }
    }

    private func updateScanProgress(_ recent: [PHAsset]) {
        let done = recent.reduce(0) { $0 + (FaceIndex.shared.faces(for: $1.localIdentifier) == nil ? 0 : 1) }
        scanTotal = recent.count
        scanDone = done
        isScanning = done < recent.count
    }

    private func loadSelfieIDs() {
        var ids = Set<String>()
        PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumSelfPortraits, options: nil).enumerateObjects { c, _, _ in
            PHAsset.fetchAssets(in: c, options: nil).enumerateObjects { a, _, _ in ids.insert(a.localIdentifier) }
        }
        selfieIDs = ids
    }

    func applyFilter() {
        let f = filter
        let selfies = selfieIDs
        assets = sourceAssets.filter { f.matches(faces: FaceIndex.shared.faces(for: $0.localIdentifier), isSelfie: selfies.contains($0.localIdentifier)) }
    }

    private func loadAlbums() {
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        var out: [AlbumInfo] = []
        let smart: [PHAssetCollectionSubtype] = [.smartAlbumSelfPortraits, .smartAlbumFavorites, .smartAlbumScreenshots, .smartAlbumPanoramas]
        for sub in smart {
            PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: sub, options: nil).enumerateObjects { c, _, _ in
                let n = PHAsset.fetchAssets(in: c, options: opts).count
                if n > 0 { out.append(AlbumInfo(id: c.localIdentifier, title: c.localizedTitle ?? "Album", count: n, collection: c)) }
            }
        }
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil).enumerateObjects { c, _, _ in
            let n = PHAsset.fetchAssets(in: c, options: opts).count
            if n > 0 { out.append(AlbumInfo(id: c.localIdentifier, title: c.localizedTitle ?? "Album", count: n, collection: c)) }
        }
        albums = out
    }

    var allPhotosCount: Int {
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        return PHAsset.fetchAssets(with: opts).count
    }

    func thumbnail(for asset: PHAsset, side: CGFloat) async -> UIImage? {
        await withCheckedContinuation { cont in
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat
            o.isNetworkAccessAllowed = true
            o.resizeMode = .fast
            manager.requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: o) { img, _ in
                cont.resume(returning: img)
            }
        }
    }

    func fullImage(for asset: PHAsset, maxEdge: CGFloat = 2048) async -> UIImage? {
        await withCheckedContinuation { cont in
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat
            o.isNetworkAccessAllowed = true
            o.resizeMode = .exact
            let target = ImageMath.fit(CGSize(width: asset.pixelWidth, height: asset.pixelHeight), maxEdge: maxEdge)
            PHImageManager.default().requestImage(for: asset, targetSize: target, contentMode: .aspectFit, options: o) { img, _ in
                cont.resume(returning: img)
            }
        }
    }

    static func saveToPhotos(_ image: UIImage) async throws {
        let st = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard st == .authorized || st == .limited else {
            throw NSError(domain: "Facecard", code: 1, userInfo: [NSLocalizedDescriptionKey: "Allow Facecard to add photos in Settings to save your edit."])
        }
        var newID: String?
        try await PHPhotoLibrary.shared().performChanges {
            newID = PHAssetChangeRequest.creationRequestForAsset(from: image).placeholderForCreatedAsset?.localIdentifier
        }
        // Index the saved edit right away so it appears under Selfies / Couples / Groups.
        if let id = newID, let cg = image.cgImage {
            let n = await Task.detached(priority: .userInitiated) { FaceIndex.countFaces(in: cg) }.value
            FaceIndex.shared.record(n, for: id)
        }
    }
}

/// Bridges PhotoKit change notifications to a closure.
final class LibraryObserver: NSObject, PHPhotoLibraryChangeObserver {
    private let onChange: () -> Void
    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        super.init()
        PHPhotoLibrary.shared().register(self)
    }
    deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self) }
    func photoLibraryDidChange(_ changeInstance: PHChange) { onChange() }
}
