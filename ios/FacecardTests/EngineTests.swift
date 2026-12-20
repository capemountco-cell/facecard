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
