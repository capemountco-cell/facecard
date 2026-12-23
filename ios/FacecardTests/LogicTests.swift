import XCTest
import UIKit
import CoreImage
import SwiftUI
@testable import Facecard

final class EditHistoryTests: XCTestCase {
    func testUndoRedo() {
        var h = EditHistory(0, limit: 10)
        XCTAssertFalse(h.canUndo)
        h.push(1); h.push(2)
        XCTAssertEqual(h.current, 2)
        XCTAssertEqual(h.undo(), 1)
        XCTAssertEqual(h.current, 1)
        XCTAssertTrue(h.canRedo)
        XCTAssertEqual(h.redo(), 2)
        XCTAssertNil(h.redo())
    }

    func testPushClearsRedo() {
        var h = EditHistory("a")
        h.push("b"); h.undo(); h.push("c")
        XCTAssertFalse(h.canRedo)
        XCTAssertEqual(h.current, "c")
        XCTAssertEqual(h.undo(), "a")
    }

    func testLimit() {
        var h = EditHistory(0, limit: 3)
        for i in 1...10 { h.push(i) }
        XCTAssertEqual(h.stepCount, 3)
        h.undo(); h.undo(); h.undo()
        XCTAssertEqual(h.current, 7)
        XCTAssertNil(h.undo())
    }

    func testReset() {
        var h = EditHistory(0)
        h.push(1)
        h.reset(to: 5)
        XCTAssertEqual(h.current, 5)
        XCTAssertFalse(h.canUndo)
    }
}

final class ImageMathTests: XCTestCase {
    func testCenteredCropSquareFromPortrait() {
        let r = ImageMath.centeredCrop(size: CGSize(width: 1000, height: 2000), aspect: 1)
        XCTAssertEqual(r, CGRect(x: 0, y: 500, width: 1000, height: 1000))
    }

    func testCenteredCropFromLandscape() {
        let r = ImageMath.centeredCrop(size: CGSize(width: 1600, height: 900), aspect: 9.0 / 16.0)
        XCTAssertEqual(r.height, 900)
        XCTAssertEqual(r.width, 506)
        XCTAssertEqual(r.midX, 800, accuracy: 1)
    }

    func testFitNeverUpscales() {
        XCTAssertEqual(ImageMath.fit(CGSize(width: 400, height: 300), maxEdge: 2048), CGSize(width: 400, height: 300))
        XCTAssertEqual(ImageMath.fit(CGSize(width: 4000, height: 3000), maxEdge: 2000), CGSize(width: 2000, height: 1500))
    }

    func testAISize() {
        XCTAssertEqual(ImageMath.aiSize(for: CGSize(width: 768, height: 1024)), "1024x1536")
        XCTAssertEqual(ImageMath.aiSize(for: CGSize(width: 1000, height: 1000)), "1024x1024")
        XCTAssertEqual(ImageMath.aiSize(for: CGSize(width: 1600, height: 900)), "1536x1024")
    }

    func testAspectFitAndTapMapping() {
        let r = ImageMath.aspectFitRect(imageSize: CGSize(width: 100, height: 200), in: CGRect(x: 0, y: 0, width: 300, height: 300))
        XCTAssertEqual(r, CGRect(x: 75, y: 0, width: 150, height: 300))
        let p = ImageMath.normalizedPoint(CGPoint(x: 150, y: 75), inImageRect: r)
        XCTAssertEqual(p!.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(p!.y, 0.75, accuracy: 0.0001)   // flipped to bottom-left origin
        XCTAssertNil(ImageMath.normalizedPoint(CGPoint(x: 10, y: 10), inImageRect: r))
    }

    func testFaceSquareStaysInBounds() {
        let size = CGSize(width: 1000, height: 1500)
        let sq = ImageMath.faceSquare(face: CGRect(x: 0.8, y: 0.85, width: 0.3, height: 0.2), size: size)
        XCTAssertEqual(sq.width, sq.height, accuracy: 0.001)
        XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5).contains(sq))
        let noFace = ImageMath.faceSquare(face: nil, size: size)
        XCTAssertEqual(noFace.width, 1000)
    }
}

final class CatalogTests: XCTestCase {
    func testStrengthLevels() {
        XCTAssertEqual(Strength.allCases.map(\.label), ["A", "B", "C", "D", "E"])
        XCTAssertEqual(Strength.a.level, 0.2, accuracy: 1e-9)
        XCTAssertEqual(Strength.e.level, 1.0, accuracy: 1e-9)
    }

    func testEveryToolHasOptions() {
        for tool in ToolKind.allCases {
            XCTAssertFalse(ToolCatalog.options(for: tool).isEmpty, "\(tool) has no options")
        }
    }

    func testAIToolsMatchServerCatalogue() {
        for tool in ToolKind.allCases where tool.isAI {
            let names = ToolCatalog.options(for: tool).compactMap { o -> String? in
                if case .ai(let e, let n) = o { XCTAssertEqual(e, tool.aiEffect); return n }
                return nil
            }
            XCTAssertEqual(Set(names), Set(ToolCatalog.aiOptions[tool.rawValue] ?? []))
        }
    }

    func testTrayDependsOnGender() {
        XCTAssertTrue(ToolKind.tray(for: .male).contains(.beards))
        XCTAssertFalse(ToolKind.tray(for: .female).contains(.beards))
        XCTAssertTrue(ToolKind.tray(for: .female).contains(.makeup))
    }

    func testMaleHairstylesFirst() {
        let opts = ToolCatalog.options(for: .hairstyles, gender: .male)
        XCTAssertEqual(opts.first, .original)
        let firstReal = opts.dropFirst().first?.title
        XCTAssertTrue(["Buzz Cut", "Curly Top", "Slick Back"].contains(firstReal ?? ""))
    }

    func testAdjustmentsClampAndIdentity() {
        var a = Adjustments()
        XCTAssertTrue(a.isIdentity)
        a[.contrast] = 3
        XCTAssertEqual(a[.contrast], 1)
        XCTAssertFalse(a.isIdentity)
        a[.contrast] = 0
        XCTAssertTrue(a.isIdentity)
    }

    func testRGBHex() {
        let c = RGB(hex: 0xFF8000)
        XCTAssertEqual(c.r, 1); XCTAssertEqual(c.g, 128.0 / 255.0, accuracy: 1e-6); XCTAssertEqual(c.b, 0)
    }

    func testProjectRecordsTools() {
        let p = EditProject()
        p.record(tool: "Retouch"); p.record(tool: "Filters"); p.record(tool: "Retouch")
        XCTAssertEqual(p.appliedTools, ["Retouch", "Filters"])
        XCTAssertTrue(p.currentFile.hasPrefix(p.id.uuidString))
        XCTAssertEqual(Set(p.allFiles).count, 3)
    }

    func testEditsSummaryCountsAndFilters() {
        let untouched = EditProject()                       // opened but never edited: hidden
        let fresh = EditProject(); fresh.record(tool: "Hair colors")
        let saved = EditProject(); saved.record(tool: "Retouch"); saved.savedToPhotosAt = saved.updatedAt.addingTimeInterval(2)
        let changed = EditProject(); changed.record(tool: "Smiles")
        changed.savedToPhotosAt = changed.updatedAt.addingTimeInterval(-60)   // edited again after saving
        let s = EditsSummary([fresh, untouched, saved, changed])
        XCTAssertEqual(s.edits.map(\.id), [fresh.id, saved.id, changed.id])
        XCTAssertEqual(s.unsaved.map(\.id), [fresh.id, changed.id])
        XCTAssertEqual(s.count(.saved), 1)
        XCTAssertEqual(s.count(.all), 3)
        XCTAssertFalse(s.showsFilters)
        XCTAssertTrue(s.showsTips)
        XCTAssertEqual(fresh.editLabel, "Hair colors")
        fresh.record(tool: "Hair colors", option: "Lime Green")
        XCTAssertEqual(fresh.editLabel, "Lime Green")
        fresh.record(tool: "Adjustments", option: ToolOption.adjust(.brightness).labelForTile)
        XCTAssertEqual(fresh.editLabel, "Adjustments")
        XCTAssertEqual(ToolOption.ai(effect: "hairColors", option: "Platinum").labelForTile, "Platinum")
        XCTAssertNil(ToolOption.crop(.original).labelForTile)
        XCTAssertEqual(untouched.editLabel, "Edited")
        XCTAssertEqual(EditsSummary.bannerText(1), "1 edit isn't in Photos yet")
        XCTAssertEqual(EditsSummary.bannerText(3), "3 edits aren't in Photos yet")
        XCTAssertEqual(EditsSummary.countText(1), "1 edited photo")
    }

    /// Hair colours include store-style box shades; Copper Brown is tuned to a real copper-brown dye job.
    func testHairColorsOfferStoreStyleShades() throws {
        let shades = try XCTUnwrap(ToolCatalog.aiOptions["hairColors"])
        for s in ["Copper Brown", "Caramel", "Chestnut", "Ash Blonde", "Strawberry Blonde", "Burgundy", "Rose Gold"] {
            XCTAssertTrue(shades.contains(s), s)
        }
        XCTAssertEqual(Set(shades).count, shades.count)
        // Store-style shades are corrected toward a target (all have more red than green); Ash Blonde
        // keeps the AI's colour so warm light doesn't turn it grey.
        let boxShades = ["Copper Brown", "Cinnamon", "Copper", "Golden Brown", "Caramel", "Chestnut", "Mahogany",
                         "Burgundy", "Dark Chocolate", "Strawberry Blonde", "Rose Gold"]
        for s in boxShades {
            let t = try XCTUnwrap(HairDye.referenceTarget(for: s), s)
            XCTAssertGreaterThan(t.r, t.g, s)
        }
        XCTAssertNil(HairDye.referenceTarget(for: "Ash Blonde"))
        // Sandy Blonde Curls adds a curl texture; its colour is kept as the AI drew it.
        XCTAssertTrue(shades.contains("Sandy Blonde Curls"))
        XCTAssertNil(HairDye.referenceTarget(for: "Sandy Blonde Curls"))
        // Every other shade, the original ones included, is tied to a dye-like target.
        for s in shades where !["Ash Blonde", "Sun-Kissed Brunette", "Sandy Blonde Curls"].contains(s) {
            XCTAssertNotNil(HairDye.referenceTarget(for: s), s)
        }
        let copper = try XCTUnwrap(HairDye.referenceTarget(for: "Copper Brown"))
        XCTAssertGreaterThan(copper.g, copper.b)
        // Lightest to darkest stays in order, so tiles and results read like a dye shelf.
        func luma(_ s: String) -> CGFloat { let t = HairDye.referenceTarget(for: s)!; return 0.2126 * t.r + 0.7152 * t.g + 0.0722 * t.b }
        XCTAssertGreaterThan(luma("Rose Gold"), luma("Caramel"))
        XCTAssertGreaterThan(luma("Caramel"), luma("Chestnut"))
        XCTAssertGreaterThan(luma("Chestnut"), luma("Dark Chocolate"))
    }

    func testEditsLayoutGrowsWithTheNumberOfEdits() {
        let many = (0..<8).map { _ in let p = EditProject(); p.record(tool: "Filters"); return p }
        let s = EditsSummary(many)
        XCTAssertTrue(s.showsFilters)
        XCTAssertFalse(s.showsTips)
        XCTAssertTrue(EditsSummary(Array(many.prefix(3))).showsTips)
        XCTAssertFalse(EditsSummary(Array(many.prefix(3))).showsFilters)
    }
}

final class AIClientTests: XCTestCase {
    func testRequestEncoding() throws {
        let req = try AIClient.makeRequest(jpeg: Data([1, 2, 3]), size: CGSize(width: 600, height: 900), effect: "beards", option: "Stubble")
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.url, AIClient.endpoint)
        XCTAssertTrue(req.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") ?? false)
        let body = try JSONDecoder().decode(AIClient.EditRequest.self, from: req.httpBody!)
        XCTAssertEqual(body, AIClient.EditRequest(image: Data([1, 2, 3]).base64EncodedString(), effect: "beards", option: "Stubble", size: "1024x1536"))
    }

    func testParseSuccess() throws {
        let payload = try JSONSerialization.data(withJSONObject: ["image": Data("hello".utf8).base64EncodedString()])
        XCTAssertEqual(try AIClient.parse(data: payload, status: 200), Data("hello".utf8))
    }

    func testParseServerError() {
        let payload = try! JSONSerialization.data(withJSONObject: ["error": "Unknown effect"])
        XCTAssertThrowsError(try AIClient.parse(data: payload, status: 400)) { e in
            XCTAssertEqual(e as? AIError, .server("Unknown effect"))
        }
    }

    func testParseGarbage() {
        XCTAssertThrowsError(try AIClient.parse(data: Data("nope".utf8), status: 200)) { e in
            XCTAssertEqual(e as? AIError, .badResponse)
        }
    }

    func testFitCropsToOriginalAspect() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 1536), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
        let result = renderer.image { ctx in UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 1536)) }
        let fitted = AIClient.fit(result, toAspectOf: CGSize(width: 900, height: 1200), maxEdge: 1200)
        XCTAssertEqual(fitted.size.width / fitted.size.height, 0.75, accuracy: 0.01)
        XCTAssertEqual(max(fitted.size.width, fitted.size.height), 1200, accuracy: 1)
    }
}

final class ImageStoreTests: XCTestCase {
    func testSaveLoadDelete() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = ImageStore(directory: dir)
        let img = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 10)).image { c in UIColor.blue.setFill(); c.fill(CGRect(x: 0, y: 0, width: 20, height: 10)) }
        try store.save(img, name: "a.jpg")
        XCTAssertTrue(store.exists("a.jpg"))
        XCTAssertNotNil(store.load("a.jpg"))
        store.delete(["a.jpg"])
        XCTAssertFalse(store.exists("a.jpg"))
        XCTAssertNil(store.load("a.jpg"))
    }
}

final class PhotoFilterTests: XCTestCase {
    func testFilterMatching() {
        XCTAssertTrue(PhotoFilter.selfies.matches(faces: 1, isSelfie: false))
        XCTAssertTrue(PhotoFilter.selfies.matches(faces: nil, isSelfie: true))
        XCTAssertFalse(PhotoFilter.selfies.matches(faces: 2, isSelfie: false))
        XCTAssertTrue(PhotoFilter.couples.matches(faces: 2, isSelfie: false))
        XCTAssertFalse(PhotoFilter.couples.matches(faces: nil, isSelfie: false))
        XCTAssertTrue(PhotoFilter.groups.matches(faces: 5, isSelfie: true))
        XCTAssertFalse(PhotoFilter.groups.matches(faces: 2, isSelfie: false))
        XCTAssertTrue(PhotoFilter.all.matches(faces: nil, isSelfie: false))
    }

    func testCountFacesOnPortrait() throws {
        let hero = try XCTUnwrap(UIImage(named: "OnboardingHero")?.normalized(maxEdge: 360).cgImage)
        XCTAssertEqual(FaceIndex.countFaces(in: hero), 1)
    }
}

final class CanvasZoomTests: XCTestCase {
    let canvas = CGSize(width: 390, height: 600)

    func testIdentityIsAspectFit() {
        let r = CanvasZoom().imageRect(imageSize: CGSize(width: 1600, height: 1200), canvas: canvas)
        XCTAssertEqual(r.width, 390, accuracy: 0.01)
        XCTAssertEqual(r.midY, 300, accuracy: 0.01)
    }

    func testAutoFillsCanvasAndCentresFace() {
        // Landscape photo, face right of centre.
        let img = CGSize(width: 1600, height: 1200)
        let face = CGRect(x: 0.55, y: 0.45, width: 0.2, height: 0.25)
        let z = CanvasZoom.auto(imageSize: img, canvas: canvas, face: face)
        let r = z.imageRect(imageSize: img, canvas: canvas)
        XCTAssertGreaterThanOrEqual(r.height, canvas.height - 0.5, "no empty bands")
        XCTAssertGreaterThanOrEqual(r.width, canvas.width - 0.5)
        XCTAssertLessThanOrEqual(r.minX, 0); XCTAssertGreaterThanOrEqual(r.maxX, canvas.width)
        // Face centre lands near the canvas centre horizontally.
        let faceX = r.minX + face.midX * r.width
        XCTAssertEqual(faceX, canvas.width / 2, accuracy: 2)
    }

    func testCentredPortraitStaysCentred() {
        // Square portrait, face in the middle, tall phone canvas: the photo is centred
        // horizontally (equal crop both sides) and the face and chest are in view.
        let img = CGSize(width: 1254, height: 1254)
        let face = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.45)
        let z = CanvasZoom.auto(imageSize: img, canvas: canvas, face: face)
        let r = z.imageRect(imageSize: img, canvas: canvas)
        XCTAssertEqual(r.midX, canvas.width / 2, accuracy: 1)
        XCTAssertEqual(r.height, canvas.height, accuracy: 0.5, "fills without over-zooming")
        let faceTop = r.minY + (1 - face.maxY) * r.height
        XCTAssertGreaterThanOrEqual(faceTop, 0)
    }

    func testAutoLeavesRoomForChest() {
        // Small face high in a tall photo: the view drops below the face to show the chest.
        let img = CGSize(width: 1200, height: 1600)
        let face = CGRect(x: 0.4, y: 0.6, width: 0.2, height: 0.15)
        let z = CanvasZoom.auto(imageSize: img, canvas: canvas, face: face)
        let r = z.imageRect(imageSize: img, canvas: canvas)
        let faceMidY = r.minY + (1 - face.midY) * r.height
        XCTAssertLessThan(faceMidY, canvas.height / 2, "face sits above centre")
        let faceBottom = r.minY + (1 - face.minY) * r.height
        XCTAssertLessThan(faceBottom, canvas.height * 0.75, "chest below the face is visible")
        XCTAssertEqual(r.minX + face.midX * r.width, canvas.width / 2, accuracy: 2)
    }

    @MainActor
    func testZoomedImageIsDrawnWhereTheFrameSays() {
        // Left half red, right half blue; zoomed 2x on the centre the boundary must sit at
        // the canvas centre. The old offset-based layout shifted the photo sideways.
        let size = CGSize(width: 200, height: 200)
        let photo = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { ctx in
            UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 200))
            UIColor.blue.setFill(); ctx.fill(CGRect(x: 100, y: 0, width: 100, height: 200))
        }
        let canvas = CGSize(width: 100, height: 160)
        let frame = CanvasZoom.auto(imageSize: size, canvas: canvas, face: nil).imageRect(imageSize: size, canvas: canvas)
        XCTAssertGreaterThan(frame.width, canvas.width)
        let view = ZoomedImage(image: photo, frame: frame).frame(width: canvas.width, height: canvas.height).clipped()
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let cg = renderer.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else {
            return XCTFail("render failed")
        }
        XCTAssertEqual(cg.width, 100)
        func isRed(_ x: Int) -> Bool {
            let i = 80 * cg.bytesPerRow + x * (cg.bitsPerPixel / 8)
            let a = bytes[i], b = bytes[i + 2]
            // Byte order differs by format; red and blue are the two non-zero channels.
            return cg.bitmapInfo.contains(CGBitmapInfo.byteOrder32Little) ? b > a : a > b
        }
        XCTAssertTrue(isRed(40), "left of centre shows the left half")
        XCTAssertFalse(isRed(60), "right of centre shows the right half")
    }

    func testAutoWithoutFaceCentres() {
        let img = CGSize(width: 1600, height: 1200)
        let z = CanvasZoom.auto(imageSize: img, canvas: canvas, face: nil)
        let r = z.imageRect(imageSize: img, canvas: canvas)
        XCTAssertEqual(r.midX, canvas.width / 2, accuracy: 0.5)
        XCTAssertEqual(r.height, canvas.height, accuracy: 0.5)
    }

    func testPanIsClampedToEdges() {
        let img = CGSize(width: 1200, height: 1600)
        var z = CanvasZoom(zoom: 3, focus: CGPoint(x: -5, y: 9))
        z = z.clamped(imageSize: img, canvas: canvas)
        let r = z.imageRect(imageSize: img, canvas: canvas)
        XCTAssertEqual(r.minX, 0, accuracy: 0.01)
        XCTAssertEqual(r.maxY, canvas.height, accuracy: 0.01)
    }

    func testTapMappingFollowsZoom() {
        let img = CGSize(width: 1000, height: 1000)
        let z = CanvasZoom(zoom: 2, focus: CGPoint(x: 0.5, y: 0.5))
        let r = z.imageRect(imageSize: img, canvas: CGSize(width: 400, height: 400))
        let n = ImageMath.normalizedPoint(CGPoint(x: 200, y: 200), inImageRect: r)!
        XCTAssertEqual(n.x, 0.5, accuracy: 0.001); XCTAssertEqual(n.y, 0.5, accuracy: 0.001)
    }
}

final class ClassifyTests: XCTestCase {
    func testClassifyRequest() throws {
        let req = try AIClient.makeClassifyRequest(jpeg: Data([9, 8]))
        let body = try JSONDecoder().decode(AIClient.ClassifyRequest.self, from: req.httpBody!)
        XCTAssertEqual(body.task, "classify")
        XCTAssertEqual(body.image, Data([9, 8]).base64EncodedString())
    }

    func testClassificationThreshold() {
        XCTAssertEqual(AIClient.Classification(presentation: "male", confidence: 0.85).interface, .male)
        XCTAssertEqual(AIClient.Classification(presentation: "female", confidence: 0.9).interface, .female)
        XCTAssertNil(AIClient.Classification(presentation: "male", confidence: 0.4).interface)
        XCTAssertNil(AIClient.Classification(presentation: "unknown", confidence: 1).interface)
    }
}

final class PreviewAssetTests: XCTestCase {
    func testPreviewNames() {
        XCTAssertEqual(ToolCatalog.previewAssetNames(effect: "beards", option: "Full Beard", gender: .male),
                       ["ai-beards-full-beard-m", "ai-beards-full-beard-f"])
        XCTAssertEqual(ToolCatalog.previewAssetNames(effect: "glasses", option: "Cat-eye", gender: .female).first, "ai-glasses-cat-eye-f")
    }

    /// Every AI option (except remover, shown as icons, and "None" glasses) has a bundled preview.
    func testEveryAIOptionHasPreview() {
        for (effect, names) in ToolCatalog.aiOptions where effect != "remover" {
            for name in names where !(effect == "glasses" && name == "None") {
                let found = ToolCatalog.previewAssetNames(effect: effect, option: name, gender: .female)
                    .contains { UIImage(named: $0) != nil }
                XCTAssertTrue(found, "missing preview for \(effect)/\(name)")
            }
        }
    }
}

final class AIProgressTests: XCTestCase {
    func testFractionRisesButNeverCompletes() {
        XCTAssertEqual(AIJob.fraction(elapsed: 0), 0)
        XCTAssertGreaterThan(AIJob.fraction(elapsed: 8), AIJob.fraction(elapsed: 3))
        XCTAssertLessThan(AIJob.fraction(elapsed: 600), 0.951)
        XCTAssertGreaterThan(AIJob.fraction(elapsed: 15), 0.85)
    }

    func testStages() {
        XCTAssertEqual(AIJob.stage(for: 0.02, option: "Hipster"), "Uploading photo…")
        XCTAssertEqual(AIJob.stage(for: 0.5, option: "Hipster"), "Applying Hipster…")
        XCTAssertEqual(AIJob.stage(for: 0.9, option: "Hipster"), "Finishing…")
    }
}

final class NetworkErrorTests: XCTestCase {
    func testDroppedConnectionIsNotOffline() {
        XCTAssertFalse(AIClient.isOffline(URLError(.networkConnectionLost)))
        XCTAssertTrue(AIClient.isRetryable(URLError(.networkConnectionLost)))
        XCTAssertTrue(AIClient.isOffline(URLError(.notConnectedToInternet)))
        XCTAssertFalse(AIClient.isRetryable(URLError(.cancelled)))
    }
}

final class AppVersionTests: XCTestCase {
    func testShowsVersionAndBuild() {
        XCTAssertEqual(AppVersion.display(info: ["CFBundleShortVersionString": "1.1.42", "CFBundleVersion": "42"]), "1.1.42 (42)")
    }

    func testFallsBackWithoutBuild() {
        XCTAssertEqual(AppVersion.display(info: ["CFBundleShortVersionString": "1.1.42"]), "1.1.42")
        XCTAssertEqual(AppVersion.display(info: nil), "1.0")
    }
}
