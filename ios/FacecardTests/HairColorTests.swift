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

    /// The real pipeline on a real AI bleach (FLUX Kontext output for short-afro): the bleached hair goes
    /// in only inside the ORIGINAL hair outline, then each shade is toned from it. Nothing outside the
    /// hair may change, and the haircut's outline stays the original's.
    func testBleachAndToneKeepTheHaircut() throws {
        let photo = try fixture("short-afro")
        let bleached = try fixture("short-afro-bleached")
        let cg = try XCTUnwrap(photo.cgImage)
        let face = try XCTUnwrap(FaceAnalyzer.detectFace(cg))
        let base = try XCTUnwrap(AIComposite.hairBase(original: photo, bleached: bleached, face: face), "no hair base")
        let baseCG = try XCTUnwrap(base.cgImage)
        XCTAssertEqual(baseCG.width, cg.width)
        let seg = try XCTUnwrap(HairSegmentation.segment(cg))
        let size = CGSize(width: cg.width, height: cg.height)
        let mask = try XCTUnwrap(HairDye.mask(from: seg, width: cg.width, height: cg.height, face: face.rect(in: size)))
        // Far from the hair (beyond the feathered edge) every pixel is the original's.
        let far = farFromHair(mask, w: cg.width, h: cg.height)
        let o = rgba(cg), b = rgba(baseCG)
        var outside = 0, hairY = 0.0, origY = 0.0, n = 0.0
        for i in 0..<(cg.width * cg.height) {
            if far[i] { for c in 0..<3 { outside = max(outside, abs(Int(o[i * 4 + c]) - Int(b[i * 4 + c]))) } }
            if mask.values[i] > 0.9 {
                hairY += Double(b[i * 4]) + Double(b[i * 4 + 1]) + Double(b[i * 4 + 2])
                origY += Double(o[i * 4]) + Double(o[i * 4 + 1]) + Double(o[i * 4 + 2]); n += 3
            }
        }
        print("HAIR bleach: outside max diff \(outside), hair mean \(origY / n) -> \(hairY / n)")
        XCTAssertLessThanOrEqual(outside, 1, "face, skin, clothes and background stay original")
        XCTAssertGreaterThan(hairY / n, origY / n + 60, "hair is bleached")

        let input = EditInput(image: CIImage(cgImage: cg), face: face, hairMask: seg, hairBase: CIImage(cgImage: baseCG))
        let lime = try XCTUnwrap(Renderer.shared.cgImage(EffectEngine.apply(.hairColor(.lime), level: 1, to: input)))
        let l = rgba(lime)
        var r = 0.0, g = 0.0, bl = 0.0, m = 0.0, out2 = 0
        for i in 0..<(cg.width * cg.height) {
            if far[i] { for c in 0..<3 { out2 = max(out2, abs(Int(o[i * 4 + c]) - Int(l[i * 4 + c]))) } }
            if mask.values[i] > 0.9 { r += Double(l[i * 4]); g += Double(l[i * 4 + 1]); bl += Double(l[i * 4 + 2]); m += 1 }
        }
        print("HAIR tone lime: outside \(out2), hair RGB \(r / m) \(g / m) \(bl / m)")
        XCTAssertLessThanOrEqual(out2, 1)
        XCTAssertGreaterThan(g / m, 120, "lime is bright")
        XCTAssertGreaterThan(g / m, r / m * 1.15, "lime is green")
        XCTAssertGreaterThan(g / m, bl / m * 2, "lime is green")

        // Sheet for review in the CI screenshots artifact.
        let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("screenshots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var tiles: [(String, UIImage)] = [("Original", photo), ("AI bleach", base)]
        for s: HairShade in [.lime, .blonde, .platinum, .pink, .blue, .red] {
            tiles.append((s.rawValue, try XCTUnwrap(Renderer.shared.uiImage(EffectEngine.apply(.hairColor(s), level: 1, to: input)))))
        }
        let tw: CGFloat = 300, th: CGFloat = 300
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

    /// True where no hair is within ~3% of the image side (outside the feathered blend).
    private func farFromHair(_ mask: HairDye.Mask, w: Int, h: Int) -> [Bool] {
        let grown = HairDye.gaussian(mask.values, w: w, h: h, sigma: Float(max(w, h)) / 60)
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
