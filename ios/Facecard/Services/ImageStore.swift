import UIKit

/// Stores project images as JPEG files under Application Support.
struct ImageStore {
    let directory: URL

    static let shared: ImageStore = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return ImageStore(directory: base.appendingPathComponent("Projects", isDirectory: true))
    }()

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func url(for name: String) -> URL { directory.appendingPathComponent(name) }

    @discardableResult
    func save(_ image: UIImage, name: String, quality: CGFloat = 0.95) throws -> URL {
        guard let data = image.jpegData(compressionQuality: quality) else { throw CocoaError(.fileWriteUnknown) }
        let u = url(for: name)
        try data.write(to: u, options: .atomic)
        return u
    }

    func load(_ name: String) -> UIImage? {
        guard let data = try? Data(contentsOf: url(for: name)) else { return nil }
        return UIImage(data: data)
    }

    func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(for: name).path) }

    func delete(_ names: [String]) {
        for n in names { try? FileManager.default.removeItem(at: url(for: n)) }
    }

    static func thumbnail(of image: UIImage, maxEdge: CGFloat = 400) -> UIImage {
        image.normalized(maxEdge: maxEdge)
    }
}
