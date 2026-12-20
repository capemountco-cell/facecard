import XCTest
import SwiftUI
import SwiftData
import Vision
@testable import Facecard

/// Opens sample photos in the real editor in the simulator, waits for the face analysis and
/// auto-zoom, and saves a screenshot of the screen. CI uploads the PNGs as the "screenshots"
/// artifact so every fix can be checked by eye. Each screenshot is also checked: the face
/// found on screen must sit in the middle horizontally.
@MainActor
final class EditorScreenshotTests: XCTestCase {
    static let fixtures = ["landscape-centred", "landscape-offcentre", "square", "portrait"]

    private var outputDir: URL {
        let env = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"]
        let dir = env.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("screenshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    override func setUp() {
        super.setUp()
        // No network calls or first-run tip in screenshots.
        UserDefaults.standard.set(false, forKey: "autoInterface")
        UserDefaults.standard.set(true, forKey: "genderTipShown")
    }

    /// The home grid while faces are still being found: progress strip and placeholder tiles.
    func testHomeLoadingState() async throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("No window scene")
        }
        let view = VStack(spacing: 10) {
            ScanProgressBar(done: 880, total: 2310, found: 11).padding(.horizontal, 20)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                ForEach(0..<12, id: \.self) { _ in SkeletonTile() }
            }
            Spacer()
        }
        .padding(.top, 80)
        .background(Color(red: 0.95, green: 0.95, blue: 0.97))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        try await Task.sleep(for: .milliseconds(600))
        let shot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try shot.pngData()?.write(to: outputDir.appendingPathComponent("home-loading.png"))
        window.isHidden = true
        window.rootViewController = nil
        XCTAssertGreaterThan(shot.size.width, 0)
    }

    func testEditorOpensCentredOnTheFace() async throws {
        let container = try ModelContainer(for: EditProject.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("No window scene")
        }
        for name in Self.fixtures {
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "jpg"), name)
            let photo = try XCTUnwrap(UIImage(contentsOfFile: url.path)?.normalized(), name)

            let project = EditProject()
            container.mainContext.insert(project)
            let model = EditorModel(project: project, original: photo, current: photo)
            let host = UIHostingController(rootView: EditorView(model: model).modelContainer(container))
            let window = UIWindow(windowScene: scene)
            window.rootViewController = host
            window.makeKeyAndVisible()

            // Wait for analysis, then for the zoom animation to settle.
            let deadline = Date().addingTimeInterval(20)
            try await Task.sleep(for: .milliseconds(500))
            while model.isAnalyzing || model.analysis.face == nil, Date() < deadline {
                try await Task.sleep(for: .milliseconds(200))
            }
            try await Task.sleep(for: .milliseconds(900))

            let shot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let file = outputDir.appendingPathComponent("editor-\(name).png")
            try shot.pngData()?.write(to: file)
            let attachment = XCTAttachment(image: shot)
            attachment.name = "editor-\(name)"
            attachment.lifetime = .keepAlways
            add(attachment)
            print("SCREENSHOT \(file.path)")

            window.isHidden = true
            window.rootViewController = nil

            guard model.analysis.face != nil else {
                XCTFail("\(name): no face found in the photo"); continue
            }
            let faces = try Self.faces(in: shot)
            let face = try XCTUnwrap(faces.max { $0.width * $0.height < $1.width * $1.height }, "\(name): no face on screen")
            print("SCREENSHOT \(name): face on screen at x \(face.midX), y \(1 - face.midY), height \(face.height)")
            XCTAssertEqual(face.midX, 0.5, accuracy: 0.08, "\(name): face should be centred horizontally")
            XCTAssertGreaterThan(face.minX, 0, "\(name): whole face on screen")
            XCTAssertLessThan(face.maxX, 1, "\(name): whole face on screen")
        }
    }

    private static func faces(in image: UIImage) throws -> [CGRect] {
        guard let cg = image.cgImage else { return [] }
        let request = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(cgImage: cg).perform([request])
        return (request.results ?? []).map(\.boundingBox)
    }
}
