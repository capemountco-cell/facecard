import Foundation
import SwiftData

/// A photo being edited. Image bytes live in ImageStore; this row holds metadata.
@Model
final class EditProject {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var updatedAt: Date
    var originalFile: String
    var currentFile: String
    var thumbnailFile: String
    var savedToPhotosAt: Date?
    var appliedTools: [String]
    /// Tool set chosen for this photo (auto-detected or picked by the user); nil until decided.
    var interfaceGender: String?
    /// The option picked in the most recent edit, such as the hair shade ("Lime Green"); nil when that tool has none.
    var lastOption: String?

    init(id: UUID = UUID(), createdAt: Date = .now) {
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.originalFile = "\(id.uuidString)-original.jpg"
        self.currentFile = "\(id.uuidString)-current.jpg"
        self.thumbnailFile = "\(id.uuidString)-thumb.jpg"
        self.savedToPhotosAt = nil
        self.appliedTools = []
    }

    var allFiles: [String] { [originalFile, currentFile, thumbnailFile] }
    var isSaved: Bool { savedToPhotosAt != nil }

    /// Records a tool in the applied list, keeping it short and de-duplicated.
    func record(tool: String, option: String? = nil) {
        lastOption = option
        appliedTools.removeAll { $0 == tool }
        appliedTools.insert(tool, at: 0)
        if appliedTools.count > 12 { appliedTools = Array(appliedTools.prefix(12)) }
        updatedAt = .now
    }
}
