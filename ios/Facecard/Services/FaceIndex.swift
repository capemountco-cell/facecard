import Photos
import UIKit
import Vision

/// Which photos the home grid shows.
enum PhotoFilter: String, CaseIterable, Identifiable, Codable {
    case selfies = "Selfies", couples = "Couples", groups = "Groups", all = "All Photos"
    var id: String { rawValue }

    /// Whether a photo with `faces` detected faces (nil = not scanned yet) belongs in this filter.
    func matches(faces: Int?, isSelfie: Bool) -> Bool {
        switch self {
        case .all: return true
        case .selfies: return isSelfie || faces == 1
        case .couples: return faces == 2
        case .groups: return (faces ?? 0) >= 3
        }
    }
}

/// Counts faces in library photos (on device, cached on disk) so the grid can
/// show selfies, couples and groups.
final class FaceIndex {
    static let shared = FaceIndex()
    private let queue = DispatchQueue(label: "facecard.faceindex", qos: .utility)
    private var counts: [String: Int] = [:]
    private let lock = NSLock()
    private let url: URL

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("face-index.json")
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([String: Int].self, from: data) {
            counts = saved
        }
    }

    func faces(for id: String) -> Int? {
        lock.lock(); defer { lock.unlock() }
        return counts[id]
    }

    var scannedCount: Int { lock.lock(); defer { lock.unlock() }; return counts.count }

    private func set(_ n: Int, for id: String) {
        lock.lock(); counts[id] = n; lock.unlock()
    }

    /// Records a known count (e.g. for an edit Facecard just saved) so it shows at once.
    func record(_ n: Int, for id: String) {
        set(n, for: id)
        queue.async { self.save() }
    }

    private func save() {
        lock.lock(); let snapshot = counts; lock.unlock()
        if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: url, options: .atomic) }
    }

    static func countFaces(in cg: CGImage) -> Int {
        let req = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up)
        guard (try? handler.perform([req])) != nil else { return 0 }
        // Ignore tiny background faces: count faces at least 4% of the image width.
        return (req.results ?? []).filter { $0.boundingBox.width >= 0.04 }.count
    }

    /// Scans unscanned assets (newest first). Calls `progress` on the main queue every batch.
    func scan(_ assets: [PHAsset], progress: @escaping () -> Void) {
        let todo = assets.filter { faces(for: $0.localIdentifier) == nil }
        guard !todo.isEmpty else { return }
        queue.async {
            let manager = PHImageManager.default()
            let opts = PHImageRequestOptions()
            opts.isSynchronous = true
            opts.deliveryMode = .fastFormat
            opts.resizeMode = .fast
            opts.isNetworkAccessAllowed = false
            for (i, asset) in todo.enumerated() {
                autoreleasepool {
                    var n = 0
                    manager.requestImage(for: asset, targetSize: CGSize(width: 360, height: 360), contentMode: .aspectFit, options: opts) { img, _ in
                        if let cg = img?.normalized(maxEdge: 360).cgImage { n = FaceIndex.countFaces(in: cg) }
                    }
                    self.set(n, for: asset.localIdentifier)
                }
                if i % 12 == 11 || i == todo.count - 1 {
                    if i % 60 == 59 || i == todo.count - 1 { self.save() }
                    DispatchQueue.main.async(execute: progress)
                }
            }
        }
    }
}
