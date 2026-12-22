import XCTest
import UIKit
@testable import Facecard

/// Eye colour: the AI recolours the irises; the composite must take only the eyes from the
/// result and keep every other pixel of the original. Writes a before/after sheet to SCREENSHOT_DIR.
final class EyeColorTests: XCTestCase {
    private func fixture(_ name: String) throws -> UIImage {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "jpg"), name)
        return try XCTUnwrap(UIImage(contentsOfFile: url.path), name)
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

    func testEyeColorChangesOnlyTheEyes() throws {
        let photo = try fixture("eye-portrait")
        let raw = try fixture("eye-portrait-ai-hazel-green")
        let cg = try XCTUnwrap(photo.cgImage)
        let face = try XCTUnwrap(FaceAnalyzer.detectFace(cg))
        let out = try XCTUnwrap(AIComposite.compose(original: photo, result: raw, face: face,
                                                    effect: "eyeColors", option: "Hazel Green").cgImage)
        XCTAssertEqual(out.width, cg.width)
        let w = cg.width, h = cg.height
        let size = CGSize(width: w, height: h)
        let faceW = face.rect(in: size).width
        // Eye centres in pixel rows from the top (Vision geometry has a bottom-left origin).
        let eyes = [FaceRegion.leftEye, .rightEye].compactMap { face.center(of: $0, in: size) }
            .map { CGPoint(x: $0.x, y: CGFloat(h) - $0.y) }
        XCTAssertEqual(eyes.count, 2)
        let o = rgba(cg), p = rgba(out)
        var farMax = 0, nearDiff = 0.0, nearN = 0.0
        for y in 0..<h {
            for x in 0..<w {
                let d = eyes.map { hypot(CGFloat(x) - $0.x, CGFloat(y) - $0.y) }.min()!
                let i = (y * w + x) * 4
                if d > faceW * 0.25 {
                    for c in 0..<3 { farMax = max(farMax, abs(Int(o[i + c]) - Int(p[i + c]))) }
                } else if d < faceW * 0.04 {
                    for c in 0..<3 { nearDiff += Double(abs(Int(o[i + c]) - Int(p[i + c]))) }
                    nearN += 3
                }
            }
        }
        print("EYES far max diff \(farMax), mean diff at the eyes \(nearDiff / nearN)")
        XCTAssertLessThanOrEqual(farMax, 1, "skin, hair, brows, clothes and background stay original")
        XCTAssertGreaterThan(nearDiff / nearN, 4, "the eyes take the new colour")

        // Before/after close-up of one eye for review.
        let e = eyes[0], r = faceW * 0.14
        let crop = CGRect(x: e.x - r, y: e.y - r, width: r * 2, height: r * 2)
        let tiles = [cg, out].compactMap { $0.cropping(to: crop) }
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("screenshots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let sheet = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 400)).image { _ in
            for (i, t) in tiles.enumerated() { UIImage(cgImage: t).draw(in: CGRect(x: i * 400, y: 0, width: 400, height: 400)) }
        }
        try sheet.jpegData(compressionQuality: 0.9)?.write(to: dir.appendingPathComponent("eyecolor-hazel-green.jpg"))
    }
}
