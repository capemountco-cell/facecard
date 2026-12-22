import XCTest
import CoreImage
import UIKit
@testable import Facecard

/// Hair colour: the on-device hair model must match the original MediaPipe model, and dyeing
/// must change the hair only. Also writes before/after images to SCREENSHOT_DIR for review.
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

    func testDyeChangesOnlyTheHair() throws {
        let photo = try fixture("square").normalized(maxEdge: 600)
        let cg = try XCTUnwrap(photo.cgImage)
        let seg = try XCTUnwrap(HairSegmentation.segment(cg))
        let face = FaceAnalyzer.detectFace(cg)
        let input = EditInput(image: CIImage(cgImage: cg), face: face, hairMask: seg)
        let out = try XCTUnwrap(Renderer.shared.cgImage(EffectEngine.apply(.hairColor(.lime), level: 1, to: input)))
        let mask = try XCTUnwrap(HairDye.mask(from: seg, width: cg.width, height: cg.height, face: face?.rect(in: CGSize(width: cg.width, height: cg.height))))
        let a = rgba(cg), b = rgba(out)
        XCTAssertEqual(a.count, b.count)
        var outsideMax = 0, hairG: Double = 0, hairR: Double = 0, hairB: Double = 0, n = 0.0
        var before: [Double] = [], after: [Double] = []
        for i in 0..<(cg.width * cg.height) {
            let m = mask.values[i]
            if m == 0 {
                for c in 0..<3 { outsideMax = max(outsideMax, abs(Int(a[i * 4 + c]) - Int(b[i * 4 + c]))) }
            } else if m > 0.9 {
                hairR += Double(b[i * 4]); hairG += Double(b[i * 4 + 1]); hairB += Double(b[i * 4 + 2]); n += 1
                func lum(_ p: [UInt8]) -> Double { 0.2126 * Double(p[i * 4]) + 0.7152 * Double(p[i * 4 + 1]) + 0.0722 * Double(p[i * 4 + 2]) }
                before.append(lum(a)); after.append(lum(b))
            }
        }
        print("HAIR dye: outside max diff \(outsideMax), hair mean RGB \(hairR / n) \(hairG / n) \(hairB / n)")
        XCTAssertLessThanOrEqual(outsideMax, 1, "pixels outside the hair must not change")
        XCTAssertGreaterThan(n, 1000)
        XCTAssertGreaterThan(hairG / n, hairR / n, "lime hair is green")
        XCTAssertGreaterThan(hairG / n, hairB / n * 1.5, "lime hair is green")
        XCTAssertGreaterThan(hairG / n, 90, "dark hair is lifted")
        // The haircut's own light and shade carry over: brighter strands stay brighter.
        let corr = correlation(before, after)
        print("HAIR dye: texture correlation \(corr)")
        XCTAssertGreaterThan(corr, 0.7, "strand texture is kept")
    }

    /// The real pipeline on real OpenAI hair-colour edits of short-afro: the AI hair is shade-corrected
    /// and blended in through the ORIGINAL hair outline. Far from the hair nothing changes; the hair
    /// lands near the reference shade measured from natural dye jobs, with its texture kept.
    func testAIHairColorKeepsTheFaceAndHitsTheShade() throws {
        let photo = try fixture("short-afro")
        let cg = try XCTUnwrap(photo.cgImage)
        let face = try XCTUnwrap(FaceAnalyzer.detectFace(cg))
        let seg = try XCTUnwrap(HairSegmentation.segment(cg))
        let size = CGSize(width: cg.width, height: cg.height)
        let mask = try XCTUnwrap(HairDye.mask(from: seg, width: cg.width, height: cg.height, face: face.rect(in: size)))
        let far = farFromHair(mask, w: cg.width, h: cg.height)
        let o = rgba(cg)
        var tiles: [(String, UIImage)] = [("Original", photo)]
        for (file, shade) in [("lime", "Lime Green"), ("blonde", "Blonde"), ("platinum", "Platinum")] {
            let raw = try fixture("short-afro-ai-\(file)")
            let out = try XCTUnwrap(AIComposite.compose(original: photo, result: raw, face: face, effect: "hairColors", option: shade).cgImage)
            XCTAssertEqual(out.width, cg.width)
            let p = rgba(out)
            var outside = 0, n = 0.0
            var r = 0.0, g = 0.0, b = 0.0
            for i in 0..<(cg.width * cg.height) {
                if far[i] { for c in 0..<3 { outside = max(outside, abs(Int(o[i * 4 + c]) - Int(p[i * 4 + c]))) } }
                if mask.values[i] > 0.9 {
                    r += Double(p[i * 4]); g += Double(p[i * 4 + 1]); b += Double(p[i * 4 + 2]); n += 1
                }
            }
            let target = try XCTUnwrap(HairDye.referenceTarget(for: shade))
            print("HAIR ai \(shade): outside \(outside), hair RGB \(r / n) \(g / n) \(b / n), target \(target.r * 255) \(target.g * 255) \(target.b * 255)")
            XCTAssertLessThanOrEqual(outside, 1, "\(shade): face, skin, clothes and background stay original")
            XCTAssertGreaterThan(n, 1000)
            // Mean of a textured head of hair sits below the median target; hue must match.
            XCTAssertLessThan(abs((g / n - r / n) - Double(target.g - target.r) * 255), 40, "\(shade): hue")
            XCTAssertLessThan(abs((r / n - b / n) - Double(target.r - target.b) * 255), 55, "\(shade): warmth")
            tiles.append((shade, UIImage(cgImage: out)))
            tiles.append(("\(shade) (AI raw)", raw))
        }
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("screenshots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tw: CGFloat = 400, th: CGFloat = 400
        let sheet = UIGraphicsImageRenderer(size: CGSize(width: tw * 4, height: th * 2)).image { _ in
            for (i, t) in tiles.enumerated() {
                let rect = CGRect(x: CGFloat(i % 4) * tw, y: CGFloat(i / 4) * th, width: tw, height: th)
                t.1.draw(in: rect)
                NSAttributedString(string: t.0, attributes: [.font: UIFont.boldSystemFont(ofSize: 20), .foregroundColor: UIColor.white,
                                                             .strokeColor: UIColor.black, .strokeWidth: -3])
                    .draw(at: CGPoint(x: rect.minX + 8, y: rect.minY + 6))
            }
        }
        try sheet.jpegData(compressionQuality: 0.85)?.write(to: dir.appendingPathComponent("haircolor-ai-short-afro.jpg"))
    }

    /// The AI often reframes. When its picture is moved back into line, the strip it no longer
    /// covers must show the original photo, never stretched edge pixels.
    func testShiftedAIResultLeavesTheBottomUntouched() throws {
        let photo = try fixture("short-afro")
        let cg = try XCTUnwrap(photo.cgImage)
        let face = try XCTUnwrap(FaceAnalyzer.detectFace(cg))
        let raw = try fixture("short-afro-ai-platinum")
        // The AI picture with everything moved down 8% and zoomed out a little (bottom cut off).
        let s = raw.size
        let shifted = UIGraphicsImageRenderer(size: s).image { ctx in
            UIColor.gray.setFill(); ctx.fill(CGRect(origin: .zero, size: s))
            raw.draw(in: CGRect(x: s.width * 0.04, y: s.height * 0.08, width: s.width * 0.92, height: s.height * 0.92))
        }
        let out = try XCTUnwrap(AIComposite.compose(original: photo, result: shifted, face: face, effect: "hairColors", option: "Platinum").cgImage)
        let o = rgba(cg), p = rgba(out)
        let w = cg.width, h = cg.height
        var worst = 0
        for y in (h - h / 8)..<h { for x in 0..<w { for c in 0..<3 {
            worst = max(worst, abs(Int(o[(y * w + x) * 4 + c]) - Int(p[(y * w + x) * 4 + c])))
        } } }
        print("HAIR shifted: bottom max diff \(worst)")
        XCTAssertLessThanOrEqual(worst, 2, "the bottom of the photo stays the original")
    }

    func testShadeGainKeepsShadowsAndHue() {
        // Dark mossy AI hair toward the lime reference: greener and lighter, but brightness capped at 2.2x.
        let g = HairDye.shadeGain(median: [0.10, 0.12, 0.03], target: [0.37, 0.47, 0.06])
        XCTAssertGreaterThan(g[1], 1)
        let lum = { (m: [Float]) in 0.2126 * m[0] + 0.7152 * m[1] + 0.0722 * m[2] }
        let ratio = lum([0.10 * g[0], 0.12 * g[1], 0.03 * g[2]]) / lum([0.10, 0.12, 0.03])
        XCTAssertLessThanOrEqual(ratio, 2.2 * 1.01)
        XCTAssertNil(HairDye.referenceTarget(for: "Ash Blonde"))
        XCTAssertNil(HairDye.referenceTarget(for: "Sun-Kissed Brunette"))
    }

    /// True outside the reach of the hair blend.
    private func farFromHair(_ mask: HairDye.Mask, w: Int, h: Int) -> [Bool] {
        // Same reach as the blend (grown by side/45, feathered by side/90), plus a margin.
        let side = Float(max(w, h))
        let wide = HairDye.dilate(mask.values, w: w, h: h, r: Int(side / 45) + 2)
        let grown = HairDye.gaussian(wide, w: w, h: h, sigma: side / 60)
        return grown.map { $0 < 0.001 }
    }

    func testRequiresHair() {
        let input = EditInput(image: CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 10, height: 10)))
        XCTAssertEqual(EffectEngine.requirementError(tool: .hairColors, input: input), .noHair)
    }

    /// Before/after sheets for each sample photo, saved for review in the CI "screenshots" artifact.
    func testWriteHairColorSheets() throws {
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("screenshots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let shades: [HairShade] = [.lime, .blonde, .platinum, .honeyBlonde, .pink, .blue]
        for name in Self.fixtures {
            let photo = try fixture(name).normalized(maxEdge: 700)
            let cg = try XCTUnwrap(photo.cgImage)
            let seg = try XCTUnwrap(HairSegmentation.segment(cg))
            let input = EditInput(image: CIImage(cgImage: cg), face: FaceAnalyzer.detectFace(cg), hairMask: seg)
            var tiles: [(String, UIImage)] = [("Original", photo)]
            for s in shades {
                let ui = try XCTUnwrap(Renderer.shared.uiImage(EffectEngine.apply(.hairColor(s), level: 1, to: input)))
                tiles.append((s.rawValue, ui))
            }
            let tw: CGFloat = 300, th = tw * photo.size.height / photo.size.width
            let sheet = UIGraphicsImageRenderer(size: CGSize(width: tw * 4, height: th * 2)).image { _ in
                for (i, t) in tiles.enumerated() {
                    let r = CGRect(x: CGFloat(i % 4) * tw, y: CGFloat(i / 4) * th, width: tw, height: th)
                    t.1.draw(in: r)
                    let label = NSAttributedString(string: t.0, attributes: [
                        .font: UIFont.boldSystemFont(ofSize: 20), .foregroundColor: UIColor.white,
                        .strokeColor: UIColor.black, .strokeWidth: -3])
                    label.draw(at: CGPoint(x: r.minX + 8, y: r.minY + 6))
                }
            }
            try sheet.jpegData(compressionQuality: 0.85)?.write(to: dir.appendingPathComponent("haircolor-\(name).jpg"))
        }
    }

    private func correlation(_ x: [Double], _ y: [Double]) -> Double {
        let n = Double(x.count), mx = x.reduce(0, +) / n, my = y.reduce(0, +) / n
        var sxy = 0.0, sxx = 0.0, syy = 0.0
        for i in 0..<x.count { sxy += (x[i] - mx) * (y[i] - my); sxx += (x[i] - mx) * (x[i] - mx); syy += (y[i] - my) * (y[i] - my) }
        return sxy / max(1e-9, (sxx * syy).squareRoot())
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
