import XCTest
import CoreImage
import UIKit
@testable import Facecard

/// Hair colour: the on-device hair model must match the original MediaPipe model, and the AI
/// result must be blended in through the hair only.
final class HairColorTests: XCTestCase {
    static let fixtures = ["short-afro", "coily", "landscape-centred", "square", "portrait"]

    private func fixture(_ name: String, _ ext: String = "jpg") throws -> UIImage {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: ext), name)
        return try XCTUnwrap(UIImage(contentsOfFile: url.path), name)
    }

    private func gray(_ cg: CGImage, side: Int) -> [Float] {
        var bytes = [UInt8](repeating: 0, count: side * side)
        bytes.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return bytes.map { Float($0) / 255 }
    }

    func testModelIsBundled() {
        XCTAssertTrue(HairSegmentation.isAvailable)
    }

    func testCoreMLMaskMatchesMediaPipe() throws {
        for name in Self.fixtures {
            let photo = try XCTUnwrap(fixture(name).cgImage)
            let expected = gray(try XCTUnwrap(fixture("\(name)-hair", "png").cgImage), side: 128)
            let got = gray(try XCTUnwrap(HairSegmentation.segment(photo), "\(name): no mask"), side: 128)
            var inter: Float = 0, union: Float = 0, diff: Float = 0
            for i in 0..<expected.count {
                let a = expected[i] > 0.5, b = got[i] > 0.5
                if a && b { inter += 1 }
                if a || b { union += 1 }
                diff += abs(expected[i] - got[i])
            }
            let iou = inter / max(1, union), mad = diff / Float(expected.count)
            print("HAIR \(name): IoU \(iou), mean diff \(mad)")
            XCTAssertGreaterThan(iou, 0.85, name)
            XCTAssertLessThan(mad, 0.05, name)
        }
    }

    /// The AI result changes the hair *and* (as image models do) drifts everywhere else; the
    /// composite must keep the hair from the result and every pixel away from the hair original.
    func testCompositeKeepsEverythingButTheHair() throws {
        let photo = try fixture("short-afro").normalized(maxEdge: 600)
        let cg = try XCTUnwrap(photo.cgImage)
        let face = try XCTUnwrap(FaceAnalyzer.detectFace(cg))
        let seg = try XCTUnwrap(HairSegmentation.segment(cg))
        let extent = CGRect(x: 0, y: 0, width: cg.width, height: cg.height)
        let base = CIImage(cgImage: cg)
        // Fake "AI": everything brighter and warmer (drift), hair turned bright green.
        let drift = base.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: 0.08, kCIInputSaturationKey: 1.3])
        let green = CIImage(color: CIColor(red: 0.55, green: 0.85, blue: 0.15)).cropped(to: extent)
        let hairMask = MaskBuilder.resized(seg, to: extent)
        let fake = green.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: drift, kCIInputMaskImageKey: hairMask])
        let fakeUI = UIImage(cgImage: try XCTUnwrap(Renderer.shared.cgImage(fake.cropped(to: extent))))
        let out = AIComposite.compose(original: photo, result: fakeUI, face: face, effect: "hairColors", option: "Lime Green")
        let a = rgba(cg), b = rgba(try XCTUnwrap(out.cgImage))
        let m = HairColorTests.grayFull(seg, width: cg.width, height: cg.height)
        var farMax = 0, hairG = 0.0, hairR = 0.0, n = 0.0
        for i in 0..<(cg.width * cg.height) {
            if m[i] < 0.01 && HairColorTests.farFromHair(m, i, w: cg.width, h: cg.height) {
                for c in 0..<3 { farMax = max(farMax, abs(Int(a[i * 4 + c]) - Int(b[i * 4 + c]))) }
            } else if m[i] > 0.95 {
                hairR += Double(b[i * 4]); hairG += Double(b[i * 4 + 1]); n += 1
            }
        }
        print("HAIR composite: far-from-hair max diff \(farMax), hair mean R \(hairR / n) G \(hairG / n)")
        XCTAssertLessThanOrEqual(farMax, 1, "face, skin, clothes and background stay original")
        XCTAssertGreaterThan(n, 500)
        XCTAssertGreaterThan(hairG / n, 150, "hair takes the AI colour")
    }

    func testHairColorsIsAnAITool() {
        XCTAssertEqual(ToolKind.hairColors.aiEffect, "hairColors")
        XCTAssertTrue(ToolCatalog.aiOptions["hairColors"]?.contains("Lime Green") ?? false)
        XCTAssertTrue(ToolCatalog.aiOptions["hairColors"]?.contains("Platinum") ?? false)
    }

    static func grayFull(_ cg: CGImage, width: Int, height: Int) -> [Float] {
        var bytes = [UInt8](repeating: 0, count: width * height)
        bytes.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return bytes.map { Float($0) / 255 }
    }

    /// No hair within a few percent of the image size (the blend edge is soft).
    static func farFromHair(_ m: [Float], _ i: Int, w: Int, h: Int) -> Bool {
        let r = max(4, max(w, h) / 40), x = i % w, y = i / w
        for dy in stride(from: -r, through: r, by: max(1, r / 3)) {
            for dx in stride(from: -r, through: r, by: max(1, r / 3)) {
                let xx = x + dx, yy = y + dy
                if xx >= 0, yy >= 0, xx < w, yy < h, m[yy * w + xx] > 0.02 { return false }
            }
        }
        return true
    }

    private func rgba(_ cg: CGImage) -> [UInt8] {
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return px
    }
}
