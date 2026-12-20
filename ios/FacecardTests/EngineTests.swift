import XCTest
import UIKit
import CoreImage
@testable import Facecard

final class EngineTests: XCTestCase {
    private func gradient(_ w: CGFloat = 200, _ h: CGFloat = 300) -> CIImage {
        let f = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0), "inputColor0": CIColor(red: 0.2, green: 0.3, blue: 0.4),
            "inputPoint1": CIVector(x: w, y: h), "inputColor1": CIColor(red: 0.8, green: 0.6, blue: 0.5),
        ])!
        return f.outputImage!.cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
    }

    private func meanLuma(_ img: CIImage) -> Double {
        let avg = img.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: img.extent)])
        var px = [UInt8](repeating: 0, count: 4)
        Renderer.shared.context.render(avg, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        return (0.2126 * Double(px[0]) + 0.7152 * Double(px[1]) + 0.0722 * Double(px[2])) / 255
    }

    /// Float, linear-light average (no 8-bit quantization or sRGB gamma).
    private func linearMean(_ img: CIImage) -> Double {
        let avg = img.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: img.extent)])
        var px = [Float](repeating: 0, count: 4)
        Renderer.shared.context.render(avg, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                                       format: .RGBAf, colorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!)
        return 0.2126 * Double(px[0]) + 0.7152 * Double(px[1]) + 0.0722 * Double(px[2])
    }

    func testOriginalIsIdentity() {
        let img = gradient()
        let out = EffectEngine.apply(.original, level: 1, to: EditInput(image: img))
        XCTAssertEqual(out.extent, img.extent)
        XCTAssertEqual(meanLuma(out), meanLuma(img), accuracy: 0.001)
    }

    func testBrightnessAdjustmentRaisesLuma() {
        let img = gradient()
        var a = Adjustments(); a[.brightness] = 0.8
        let out = EffectEngine.apply(.adjust(.brightness), level: 1, adjustments: a, to: EditInput(image: img))
        XCTAssertGreaterThan(meanLuma(out), meanLuma(img) + 0.05)
        XCTAssertEqual(out.extent, img.extent)
    }

    func testNoirFilterDesaturates() {
        let img = gradient()
        let out = EffectEngine.apply(.filter(.noir), level: 1, to: EditInput(image: img))
        let avg = out.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: out.extent)])
        var px = [UInt8](repeating: 0, count: 4)
        Renderer.shared.context.render(avg, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        XCTAssertLessThanOrEqual(abs(Int(px[0]) - Int(px[2])), 3)
    }

    func testCropProducesAspectAndZeroOrigin() {
        let out = EffectEngine.apply(.crop(.square), level: 1, to: EditInput(image: gradient(200, 300)))
        XCTAssertEqual(out.extent, CGRect(x: 0, y: 0, width: 200, height: 200))
        let rotated = EffectEngine.apply(.crop(.rotate), level: 1, to: EditInput(image: gradient(200, 300)))
        XCTAssertEqual(rotated.extent.size, CGSize(width: 300, height: 200))
        XCTAssertEqual(rotated.extent.origin, .zero)
    }

    func testFaceToolsReportMissingFace() {
        let input = EditInput(image: gradient())
        XCTAssertEqual(EffectEngine.requirementError(tool: .makeup, input: input), .noFace)
        XCTAssertEqual(EffectEngine.requirementError(tool: .backgrounds, input: input), .noPerson)
        XCTAssertNil(EffectEngine.requirementError(tool: .filters, input: input))
        // Face tools are no-ops (not crashes) without a face.
        let out = EffectEngine.apply(.makeup(.glam), level: 1, to: input)
        XCTAssertEqual(meanLuma(out), meanLuma(input.image), accuracy: 0.001)
    }

    func testHealChangesOnlyAroundSpot() {
        // Checkerboard so blur visibly changes pixels.
        let checker = CIFilter(name: "CICheckerboardGenerator", parameters: ["inputWidth": 4, "inputSharpness": 1])!.outputImage!
            .cropped(to: CGRect(x: 0, y: 0, width: 200, height: 200))
        let healed = EffectEngine.apply(.retouch(.heal), level: 1, to: EditInput(image: checker, healSpots: [CGPoint(x: 0.5, y: 0.5)]))
        func pixel(_ img: CIImage, _ x: CGFloat, _ y: CGFloat) -> Double {
            meanLuma(img.cropped(to: CGRect(x: x, y: y, width: 1, height: 1)))
        }
        // Inside the spot a hard black/white checker becomes close to mid gray.
        let before = pixel(checker, 101, 101), after = pixel(healed, 101, 101)
        XCTAssertGreaterThan(abs(before - 0.5), 0.4)
        XCTAssertLessThan(abs(after - 0.5), abs(before - 0.5) - 0.15)
        // Far from the spot nothing changes.
        XCTAssertEqual(pixel(healed, 5, 5), pixel(checker, 5, 5), accuracy: 0.02)
    }

    func testMaskBuilderPolygon() {
        let m = MaskBuilder.mask(size: CGSize(width: 100, height: 100),
                                 shapes: [.init(kind: .polygon([CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 0), CGPoint(x: 50, y: 100), CGPoint(x: 0, y: 100)]))],
                                 feather: 0)
        // Masks are applied in Core Image's linear working space.
        XCTAssertEqual(linearMean(m), 0.5, accuracy: 0.02)
        XCTAssertEqual(linearMean(MaskBuilder.scale(m, by: 0.5)), 0.25, accuracy: 0.02)
    }

    func testFaceDetectionOnBundledPortrait() async throws {
        let hero = try XCTUnwrap(UIImage(named: "OnboardingHero")?.cgImage)
        let face = FaceAnalyzer.detectFace(hero)
        let geometry = try XCTUnwrap(face, "Expected a face in the onboarding portrait")
        XCTAssertGreaterThan(geometry.boundingBox.width, 0.2)
        XCTAssertFalse(geometry.points(.outerLips, in: CGSize(width: 100, height: 100)).isEmpty)
        // Face-dependent effects now change the image.
        let input = EditInput(image: CIImage(cgImage: hero), face: geometry)
        let out = EffectEngine.apply(.makeup(.boldRed), level: 1, to: input)
        let size = input.image.extent.size
        let lips = GeometryMath.bounds(geometry.points(.outerLips, in: size)).insetBy(dx: -2, dy: -2)
        XCTAssertGreaterThan(lips.width, 10)
        func redness(_ img: CIImage) -> Double {
            let avg = img.cropped(to: lips).applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: lips)])
            var px = [Float](repeating: 0, count: 4)
            Renderer.shared.context.render(avg, toBitmap: &px, rowBytes: 16, bounds: CGRect(origin: avg.extent.origin, size: CGSize(width: 1, height: 1)),
                                           format: .RGBAf, colorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!)
            return Double(px[0]) - Double(px[1])
        }
        // Lipstick makes the lips noticeably redder.
        XCTAssertGreaterThan(redness(out), redness(input.image) + 0.01)
    }
}

final class AICompositeTests: XCTestCase {
    func testSimilarityFitRecoversTransform() {
        let truth = AIBlendPlan.Similarity(a: 1.05 * cos(0.1), b: 1.05 * sin(0.1), tx: 12, ty: -7)
        let src = [CGPoint(x: 10, y: 20), CGPoint(x: 80, y: 25), CGPoint(x: 45, y: 60), CGPoint(x: 47, y: 90)]
        let fit = try! XCTUnwrap(AIBlendPlan.Similarity.fit(from: src, to: src.map(truth.apply)))
        XCTAssertEqual(fit.a, truth.a, accuracy: 1e-6); XCTAssertEqual(fit.b, truth.b, accuracy: 1e-6)
        XCTAssertEqual(fit.tx, truth.tx, accuracy: 1e-4); XCTAssertEqual(fit.ty, truth.ty, accuracy: 1e-4)
        XCTAssertTrue(fit.isPlausible)
    }

    func testEveryCatalogueOptionIsComposited() {
        let face = FaceGeometry(boundingBox: CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4), regions: [:])
        for (effect, names) in ToolCatalog.aiOptions {
            for name in names {
                XCTAssertNotNil(AIBlendPlan.region(effect: effect, option: name, face: face, size: CGSize(width: 400, height: 400)),
                                "\(effect)/\(name) must only change its own region")
            }
        }
    }

    func testEveryEffectHasARegion() {
        let face = FaceGeometry(boundingBox: CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4), regions: [:])
        // Every tool has a region now (Headshots/Remover keep the face).
        let head = AIBlendPlan.region(effect: "headshots", option: "Studio", face: face, size: CGSize(width: 100, height: 100))
        XCTAssertNotNil(head); XCTAssertFalse(head!.exclude.isEmpty)
        XCTAssertEqual(AIBlendPlan.region(effect: "remover", option: "Distractions", face: face, size: CGSize(width: 100, height: 100))?.person, .outside)
        XCTAssertNotNil(AIBlendPlan.region(effect: "hairstyles", option: "Buzz Cut", face: face, size: CGSize(width: 100, height: 100)))
    }

    /// A fake "AI result" that is shifted and tinted blue everywhere: after compositing, pixels
    /// far from the eyes must be the original's, and the eye band must carry the tint.
    func testOnlyTheEditedRegionChanges() throws {
        let hero = try XCTUnwrap(UIImage(named: "OnboardingHero")?.normalized(maxEdge: 640))
        let cg = try XCTUnwrap(hero.cgImage)
        let face = try XCTUnwrap(FaceAnalyzer.detectFace(cg))
        let size = CGSize(width: cg.width, height: cg.height)
        // Fake AI result: shifted, with colours inverted (a change no gate can miss).
        let tinted = CIImage(cgImage: cg)
            .transformed(by: CGAffineTransform(translationX: 9, y: -6)).clampedToExtent()
            .applyingFilter("CIColorInvert")
            .cropped(to: CGRect(origin: .zero, size: size))
        let fake = try XCTUnwrap(Renderer.shared.uiImage(tinted))
        let l0 = try XCTUnwrap(face.center(of: .leftEye, in: size)), r0 = try XCTUnwrap(face.center(of: .rightEye, in: size))
        let band = CGRect(x: min(l0.x, r0.x), y: (l0.y + r0.y) / 2 - 6, width: abs(r0.x - l0.x), height: 12)
        AIComposite.debugStage = { name, img in print("DIAG", name, AIComposite.average(img.cropped(to: band)) ?? [], "extent", img.extent) }
        defer { AIComposite.debugStage = nil }
        let out = AIComposite.compose(original: hero, result: fake, face: face, effect: "glasses", option: "Round")
        let outCG = try XCTUnwrap(out.cgImage)
        XCTAssertEqual(outCG.width, cg.width); XCTAssertEqual(outCG.height, cg.height)

        let orig = CIImage(cgImage: cg), comp = CIImage(cgImage: outCG)
        // Bottom-left corner (clothes/background), far from the eyes: unchanged.
        let corner = CGRect(x: 0, y: 0, width: 60, height: 60)
        let a = try XCTUnwrap(AIComposite.average(orig.cropped(to: corner)))
        let b = try XCTUnwrap(AIComposite.average(comp.cropped(to: corner)))
        for i in 0..<3 { XCTAssertEqual(a[i], b[i], accuracy: 0.004) }
        // Between the eyes: bluer than the original.
        let l = try XCTUnwrap(face.center(of: .leftEye, in: size)), r = try XCTUnwrap(face.center(of: .rightEye, in: size))
        let eyes = CGRect(x: min(l.x, r.x), y: (l.y + r.y) / 2 - 6, width: abs(r.x - l.x), height: 12)
        let oe = try XCTUnwrap(AIComposite.average(orig.cropped(to: eyes)))
        let ce = try XCTUnwrap(AIComposite.average(comp.cropped(to: eyes)))
        let change = (0..<3).map { abs(ce[$0] - oe[$0]) }.max() ?? 0
        XCTAssertGreaterThan(change, 0.05, "eye band should take the edit")
    }
}

final class HairCompositeTests: XCTestCase {
    /// Hair edits must leave the face (brows to jaw) exactly as it was.
    func testHairEditKeepsTheFace() throws {
        let hero = try XCTUnwrap(UIImage(named: "OnboardingHero")?.normalized(maxEdge: 640))
        let cg = try XCTUnwrap(hero.cgImage)
        let face = try XCTUnwrap(FaceAnalyzer.detectFace(cg))
        let size = CGSize(width: cg.width, height: cg.height)
        // Fake result: colours inverted everywhere (a change the gate can't miss).
        let tinted = CIImage(cgImage: cg).applyingFilter("CIColorInvert").cropped(to: CGRect(origin: .zero, size: size))
        let fake = try XCTUnwrap(Renderer.shared.uiImage(tinted))
        let r0 = face.rect(in: size)
        let band = CGRect(x: r0.minX, y: min(size.height - 20, r0.maxY + r0.height * 0.05), width: r0.width, height: 20)
        AIComposite.debugStage = { name, img in print("DIAG hair", name, AIComposite.average(img.cropped(to: band)) ?? [], "extent", img.extent) }
        defer { AIComposite.debugStage = nil }
        print("DIAG hair face", r0, "size", size)
        if let plan = AIBlendPlan.region(effect: "hairstyles", option: "Buzz Cut", face: face, size: size) {
            func box(_ sh: MaskBuilder.Shape) -> CGRect {
                switch sh.kind {
                case .ellipse(let r): return r
                case .polygon(let p), .stroke(let p, _):
                    let xs = p.map(\.x), ys = p.map(\.y)
                    return CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0, width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
                }
            }
            print("DIAG plan include", plan.include.map(box), "exclude", plan.exclude.map(box), "floorY", plan.floorY ?? -1,
                  "fade", plan.floorFade, "feather", plan.feather)
            for reg in [FaceRegion.faceContour, .leftEyebrow, .rightEyebrow, .leftEye, .nose, .outerLips] {
                let p = face.points(reg, in: size)
                print("DIAG landmarks", reg, p.count, p.first.map { "\($0)" } ?? "-", p.last.map { "\($0)" } ?? "-")
            }
        }
        let out = AIComposite.compose(original: hero, result: fake, face: face, effect: "hairstyles", option: "Buzz Cut")
        let outCI = CIImage(cgImage: try XCTUnwrap(out.cgImage)), orig = CIImage(cgImage: cg)
        let nose = face.center(of: .nose, in: size) ?? CGPoint(x: face.rect(in: size).midX, y: face.rect(in: size).midY)
        let box = CGRect(x: nose.x - 15, y: nose.y - 15, width: 30, height: 30)
        let a = try XCTUnwrap(AIComposite.average(orig.cropped(to: box))), b = try XCTUnwrap(AIComposite.average(outCI.cropped(to: box)))
        for i in 0..<3 { XCTAssertEqual(a[i], b[i], accuracy: 0.004, "face must be untouched") }
        // Above the head (hair/background) the tint comes through.
        let r = face.rect(in: size)
        // The hair band above the face (inside the person; background there stays original).
        let top = CGRect(x: r.minX, y: min(size.height - 20, r.maxY + r.height * 0.05), width: r.width,
                         height: min(r.height * 0.45, size.height - min(size.height - 20, r.maxY + r.height * 0.05)))
        let ta = try XCTUnwrap(AIComposite.average(orig.cropped(to: top))), tb = try XCTUnwrap(AIComposite.average(outCI.cropped(to: top)))
        let change = (0..<3).map { abs(ta[$0] - tb[$0]) }.max() ?? 0
        XCTAssertGreaterThan(change, 0.02, "hair area should take the edit")
    }
}

