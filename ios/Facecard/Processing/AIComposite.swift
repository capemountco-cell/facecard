import CoreImage
import UIKit

/// Puts an AI result back into the original photo so only the edited feature changes:
/// 1. lines the result up with the original using face landmarks (the model often reframes),
/// 2. matches its colour to the original around the edit,
/// 3. blends it in through a feathered region mask; pixels outside the region stay original.
enum AIComposite {
    /// Test hook: receives each intermediate mask by name.
    nonisolated(unsafe) static var debugStage: ((String, CIImage) -> Void)?

    static func compose(original: UIImage, result: UIImage, face: FaceGeometry?, effect: String, option: String) -> UIImage {
        guard let face, let og = original.cgImage, let rg = result.cgImage else { return result }
        let size = CGSize(width: og.width, height: og.height)
        if effect == "hairColors", let out = hairColor(original: og, result: rg, face: face, shade: option) { return out }
        guard let region = AIBlendPlan.region(effect: effect, option: option, face: face, size: size) else { return result }
        let extent = CGRect(origin: .zero, size: size)
        let base = CIImage(cgImage: og)

        // 1. Result at the original's pixel size, lined up by face landmarks.
        var ai = aligned(rg, to: face, size: size, base: base)

        // 2. Region mask (white = take the AI pixels).
        var mask = MaskBuilder.mask(size: size, shapes: region.include, feather: region.feather)
        if let floor = region.floorY {
            let above = MaskBuilder.Shape(kind: .polygon([CGPoint(x: -10, y: floor), CGPoint(x: size.width + 10, y: floor),
                                                          CGPoint(x: size.width + 10, y: size.height + 10), CGPoint(x: -10, y: size.height + 10)]))
            mask = MaskBuilder.multiply(mask, MaskBuilder.mask(size: size, shapes: [above], feather: max(1, region.floorFade / 2)))
        }
        if !region.exclude.isEmpty {
            mask = MaskBuilder.subtract(mask, MaskBuilder.mask(size: size, shapes: region.exclude, feather: region.feather * 0.4))
        }
        debugStage?("region", mask)
        // Only where the AI really changed something: small drift elsewhere keeps the original.
        let faceWidth = face.rect(in: size).width
        if let gate = changeGate(ai: ai, base: base, extent: extent, faceWidth: faceWidth) {
            debugStage?("gate", gate)
            mask = MaskBuilder.multiply(mask, gate)
        }
        debugStage?("afterGate", mask)
        // The background stays the original: only pixels inside the person's outline (in the
        // original or in the result) may change, so removed hair is filled but nothing else moves.
        switch region.person {
        case .inside:
            if let person = personUnion(original: og, ai: ai, extent: extent, faceWidth: faceWidth),
               let checked = validated(person, faceRect: face.rect(in: size), extent: extent) {
                debugStage?("person", checked)
                mask = MaskBuilder.multiply(mask, checked)
            }
        case .outside:
            // Remover: keep the person (grown a little) exactly as photographed.
            if let seg = FaceAnalyzer.segmentPerson(og),
               let checked = validated(MaskBuilder.resized(seg, to: extent), faceRect: face.rect(in: size), extent: extent) {
                let grown = checked.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: max(2, faceWidth * 0.03)])
                    .clampedToExtent().applyingGaussianBlur(sigma: Double(max(1.5, faceWidth * 0.02))).cropped(to: extent)
                mask = MaskBuilder.subtract(mask, grown)
            }
        case .any:
            break
        }

        debugStage?("final", mask)
        // 3. Colour match using a ring just outside the region, where both should agree.
        let outer = MaskBuilder.mask(size: size, shapes: region.include, feather: region.feather * 3.5)
        let ring = MaskBuilder.subtract(outer, MaskBuilder.mask(size: size, shapes: region.include, feather: 0))
        if let o = maskedMean(base, ring), let a = maskedMean(ai, ring) {
            func gain(_ i: Int) -> CGFloat { a[i] > 0.02 ? min(1.15, max(0.87, CGFloat(o[i] / a[i]))) : 1 }
            ai = ai.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: gain(0), y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: gain(1), z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: gain(2), w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ]).cropped(to: extent)
        }

        let out = ai.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: base, kCIInputMaskImageKey: mask,
        ]).cropped(to: extent)
        guard let cg = Renderer.shared.cgImage(out) else { return result }
        return UIImage(cgImage: cg)
    }

    /// White where the aligned result differs clearly from the original, grown a little and softened.
    static func changeGate(ai: CIImage, base: CIImage, extent: CGRect, faceWidth: CGFloat) -> CIImage? {
        // Compare in sRGB (perceptual) so dark hair changes count as much as light ones.
        let a = ai.applyingFilter("CILinearToSRGBToneCurve"), b = base.applyingFilter("CILinearToSRGBToneCurve")
        let diff = a.applyingFilter("CIDifferenceBlendMode", parameters: [kCIInputBackgroundImageKey: b]).cropped(to: extent)
        let k: CGFloat = 0.55   // ~max channel for coloured differences
        let gray = diff.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: k, y: k, z: k, w: 0), "inputGVector": CIVector(x: k, y: k, z: k, w: 0),
            "inputBVector": CIVector(x: k, y: k, z: k, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
        let hard = gray.applyingFilter("CIColorThreshold", parameters: ["inputThreshold": 0.09])
        let opened = hard.applyingFilter("CIMorphologyMinimum", parameters: [kCIInputRadiusKey: 2])
            .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 2])
        let grown = opened.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: max(3, faceWidth * 0.06)])
        return grown.clampedToExtent().applyingGaussianBlur(sigma: Double(max(2, faceWidth * 0.04))).cropped(to: extent)
    }

    /// Hair colors: the AI's recoloured hair, shade-corrected and softly blended into the original
    /// through the original hair outline (the haircut, face and background can't change).
    static func hairColor(original og: CGImage, result rg: CGImage, face: FaceGeometry, shade: String) -> UIImage? {
        let size = CGSize(width: og.width, height: og.height)
        guard let out = HairDye.finishAIColor(original: og, ai: aligned(rg, to: face, size: size, base: CIImage(cgImage: og)), face: face.rect(in: size),
                                              target: HairDye.referenceTarget(for: shade)),
              let cg = Renderer.shared.cgImage(out.cropped(to: CGRect(origin: .zero, size: size))) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// The result scaled to `size` and mapped onto the original by face landmarks (the model often reframes).
    /// Where the moved result no longer covers the frame, `base` (the original) shows instead of
    /// stretched edge pixels, so nothing smeared can reach the photo.
    static func aligned(_ rg: CGImage, to face: FaceGeometry, size: CGSize, base: CIImage? = nil) -> CIImage {
        let extent = CGRect(origin: .zero, size: size)
        var ai = CIImage(cgImage: rg)
        if ai.extent.size != size {
            ai = ai.transformed(by: CGAffineTransform(scaleX: size.width / ai.extent.width, y: size.height / ai.extent.height))
        }
        if let resultCG = Renderer.shared.cgImage(ai), let resultFace = FaceAnalyzer.detectFace(resultCG),
           let fit = alignment(from: resultFace, to: face, size: size) {
            if let base {
                ai = ai.transformed(by: fit.affine).composited(over: base)
            } else {
                ai = ai.clampedToExtent().transformed(by: fit.affine)
            }
        }
        return ai.clampedToExtent().cropped(to: extent)
    }

    /// Maps the result's face onto the original's. The face boxes are reliable, so they give the
    /// base fit (scale + shift); the landmark fit (adds rotation, more precise) is used only when
    /// it agrees with the box fit, because landmarks can be wrong. Nil when the faces don't match.
    static func alignment(from result: FaceGeometry, to face: FaceGeometry, size: CGSize) -> AIBlendPlan.Similarity? {
        let rb = result.rect(in: size), ob = face.rect(in: size)
        guard rb.width > 2, rb.height > 2 else { return nil }
        let s = (ob.width / rb.width + ob.height / rb.height) / 2
        let box = AIBlendPlan.Similarity(a: s, b: 0, tx: ob.midX - s * rb.midX, ty: ob.midY - s * rb.midY)
        // The model may reframe a little, never a lot.
        guard s > 0.75, s < 1.33, hypot(box.tx + (s - 1) * rb.midX, box.ty + (s - 1) * rb.midY) < ob.width * 0.6 else { return nil }
        if let src = AIBlendPlan.anchors(result, size: size), let dst = AIBlendPlan.anchors(face, size: size),
           let fit = AIBlendPlan.Similarity.fit(from: src, to: dst), fit.isPlausible,
           abs(fit.scale / s - 1) < 0.1, abs(fit.angle) < 0.2,
           GeometryMath.distance(fit.apply(CGPoint(x: rb.midX, y: rb.midY)), CGPoint(x: ob.midX, y: ob.midY)) < ob.width * 0.12 {
            return fit
        }
        return box
    }

    /// Person outline of the original ∪ the aligned result, grown a little (thin hair strands are
    /// often missed by segmentation) and softened. Nil if segmentation is unavailable.
    static func personUnion(original: CGImage, ai: CIImage, extent: CGRect, faceWidth: CGFloat) -> CIImage? {
        guard let a = FaceAnalyzer.segmentPerson(original),
              let aiCG = Renderer.shared.cgImage(ai), let b = FaceAnalyzer.segmentPerson(aiCG) else { return nil }
        let union = MaskBuilder.resized(a, to: extent)
            .applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: MaskBuilder.resized(b, to: extent)])
        return union.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: max(3, faceWidth * 0.08)])
            .clampedToExtent().applyingGaussianBlur(sigma: Double(max(1.5, faceWidth * 0.03))).cropped(to: extent)
    }

    /// A person mask must cover the face. If it doesn't, try it flipped (pixel-buffer row order);
    /// if neither covers the face, segmentation failed and the constraint is skipped.
    static func validated(_ person: CIImage, faceRect: CGRect, extent: CGRect) -> CIImage? {
        let box = faceRect.insetBy(dx: faceRect.width * 0.2, dy: faceRect.height * 0.2).intersection(extent)
        guard !box.isEmpty else { return nil }
        func coverage(_ m: CIImage) -> Float { average(m.cropped(to: box))?[0] ?? 0 }
        if coverage(person) >= 0.5 { return person }
        let flipped = person.transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -extent.height)).cropped(to: extent)
        if coverage(flipped) >= 0.5 { return flipped }
        return nil
    }

    /// Mean linear RGB of `image` weighted by `mask`.
    static func maskedMean(_ image: CIImage, _ mask: CIImage) -> [Float]? {
        let weighted = MaskBuilder.multiply(image, mask)
        guard let s = average(weighted), let m = average(mask), m[0] > 0.002 else { return nil }
        return [s[0] / m[0], s[1] / m[0], s[2] / m[0]]
    }

    static func average(_ img: CIImage) -> [Float]? {
        let avg = img.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: img.extent)])
        var px = [Float](repeating: 0, count: 4)
        guard let space = CGColorSpace(name: CGColorSpace.linearSRGB) else { return nil }
        Renderer.shared.context.render(avg, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                                       format: .RGBAf, colorSpace: space)
        return px
    }
}
