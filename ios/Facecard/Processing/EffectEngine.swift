import CoreImage
import CoreGraphics

/// Everything an on-device effect needs: the image plus analysis results.
struct EditInput {
    var image: CIImage
    var face: FaceGeometry?
    var personMask: CGImage?
    /// Normalized (0...1, bottom-left origin) points for the Heal tool.
    var healSpots: [CGPoint] = []
}

enum EffectError: LocalizedError, Equatable {
    case noFace, noPerson
    var errorDescription: String? {
        switch self {
        case .noFace: return "No face found in this photo. Try a clearer, front-facing portrait."
        case .noPerson: return "Couldn't find a person in this photo."
        }
    }
}

/// Pure Core Image implementations of every on-device tool.
enum EffectEngine {
    static func ciColor(_ c: RGB, alpha: CGFloat = 1) -> CIColor { CIColor(red: c.r, green: c.g, blue: c.b, alpha: alpha) }

    static func requirementError(tool: ToolKind, input: EditInput) -> EffectError? {
        if tool.needsFace, input.face == nil { return .noFace }
        if tool.needsPerson, input.personMask == nil { return .noPerson }
        return nil
    }

    /// Renders `option` of `tool` at `level` (0...1). Returns the input image for `.original`.
    static func apply(_ option: ToolOption, level: Double, adjustments: Adjustments = Adjustments(), to input: EditInput) -> CIImage {
        let img = input.image
        let l = CGFloat(max(0, min(1, level)))
        switch option {
        case .original, .ai:
            return img
        case .retouch(let mode):
            switch mode {
            case .auto:
                var out = smooth(input, strength: 0.55 * l)
                out = whiten(EditInput(image: out, face: input.face), strength: 0.6 * l)
                return enhance(out, strength: 0.6 * l)
            case .heal: return heal(input, strength: l)
            case .smooth: return smooth(input, strength: 0.6 * l)
            case .smoother: return smooth(input, strength: min(1, 1.0 * l + 0.2))
            case .whiten: return whiten(input, strength: l)
            case .enhance: return enhance(img, strength: l)
            }
        case .makeup(let look): return makeup(input, look: look, strength: l)
        case .hairColor(let shade): return hairColor(input, shade: shade, strength: l)
        case .reshape(let kind): return reshape(input, kind: kind, strength: l)
        case .filter(let f): return filter(img, preset: f, strength: l)
        case .glow(let g): return glow(img, style: g, strength: l)
        case .blur(let b): return backgroundBlur(input, style: b, strength: l)
        case .background(let b): return background(input, style: b)
        case .crop(let c): return crop(img, action: c)
        case .adjust: return adjust(img, adjustments)
        }
    }

    // MARK: - Helpers

    static func blend(_ fg: CIImage, over bg: CIImage, mask: CIImage) -> CIImage {
        fg.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: bg, kCIInputMaskImageKey: mask]).cropped(to: bg.extent)
    }

    static func dissolve(from a: CIImage, to b: CIImage, amount: CGFloat) -> CIImage {
        a.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: b, kCIInputTimeKey: amount]).cropped(to: a.extent)
    }

    static func blurred(_ img: CIImage, radius: CGFloat) -> CIImage {
        img.clampedToExtent().applyingGaussianBlur(sigma: Double(radius)).cropped(to: img.extent)
    }

    static func solid(_ c: RGB, extent: CGRect, alpha: CGFloat = 1) -> CIImage {
        CIImage(color: ciColor(c, alpha: alpha)).cropped(to: extent)
    }

    // MARK: - Skin

    static func skinMask(_ face: FaceGeometry, size: CGSize) -> CIImage {
        let fr = face.rect(in: size)
        var shapes: [MaskBuilder.Shape] = [.init(kind: .ellipse(face.skinEllipse(in: size)))]
        for r in [FaceRegion.leftEye, .rightEye] {
            shapes.append(.init(kind: .polygon(GeometryMath.scale(face.points(r, in: size), sx: 1.5, sy: 2.6)), value: 0))
        }
        for r in [FaceRegion.leftEyebrow, .rightEyebrow] {
            shapes.append(.init(kind: .polygon(GeometryMath.scale(face.points(r, in: size), sx: 1.15, sy: 2.2)), value: 0))
        }
        shapes.append(.init(kind: .polygon(GeometryMath.scale(face.points(.outerLips, in: size), sx: 1.12, sy: 1.25)), value: 0))
        return MaskBuilder.mask(size: size, shapes: shapes, feather: max(2, fr.width * 0.035))
    }

    static func smooth(_ input: EditInput, strength: CGFloat) -> CIImage {
        let img = input.image
        guard strength > 0 else { return img }
        let size = img.extent.size
        let faceW = input.face?.rect(in: size).width ?? size.width * 0.5
        // Frequency separation: blur the low frequencies, keep a portion of fine texture.
        let radius = max(1.5, faceW * 0.012)
        let low = blurred(img, radius: radius)
        let denoised = low.applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": 0.04, "inputSharpness": 0.2])
        let textured = dissolve(from: denoised, to: img, amount: 0.25)
        let brightened = textured.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: 0.015 * strength, kCIInputSaturationKey: 1.0])
        let mask: CIImage
        if let face = input.face {
            mask = MaskBuilder.scale(skinMask(face, size: size), by: strength)
        } else if let pm = input.personMask {
            mask = MaskBuilder.scale(MaskBuilder.resized(pm, to: img.extent), by: strength * 0.5)
        } else {
            return dissolve(from: img, to: brightened, amount: strength * 0.4)
        }
        return blend(brightened, over: img, mask: mask)
    }

    static func whiten(_ input: EditInput, strength: CGFloat) -> CIImage {
        let img = input.image
        guard strength > 0, let face = input.face else { return img }
        let size = img.extent.size
        let inner = GeometryMath.scale(face.points(.innerLips, in: size), sx: 1.05, sy: 1.1)
        guard inner.count > 2 else { return img }
        let lipsW = GeometryMath.bounds(face.points(.outerLips, in: size)).width
        let mask = MaskBuilder.mask(size: size, shapes: [.init(kind: .polygon(inner))], feather: max(1, lipsW * 0.03))
        let white = img
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 - 0.65 * strength, kCIInputBrightnessKey: 0.07 * strength])
            .applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 6500 + 900 * strength, y: 0)])
        return blend(white, over: img, mask: mask)
    }

    static func enhance(_ img: CIImage, strength: CGFloat) -> CIImage {
        guard strength > 0 else { return img }
        var out = img
        for f in img.autoAdjustmentFilters(options: [.redEye: false]) {
            f.setValue(out, forKey: kCIInputImageKey)
            if let o = f.outputImage { out = o.cropped(to: img.extent) }
        }
        out = out.applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": 0.02, "inputSharpness": 0.6])
            .applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: 0.5, kCIInputRadiusKey: 1.6])
            .applyingFilter("CIVibrance", parameters: ["inputAmount": 0.25])
            .cropped(to: img.extent)
        return dissolve(from: img, to: out, amount: strength)
    }

    static func heal(_ input: EditInput, strength: CGFloat) -> CIImage {
        let img = input.image
        guard !input.healSpots.isEmpty else { return img }
        let size = img.extent.size
        let faceW = input.face?.rect(in: size).width ?? size.width * 0.4
        let r = max(4, faceW * (0.025 + 0.025 * strength))
        let patch = blurred(img, radius: r * 0.9)
        let shapes = input.healSpots.map { p -> MaskBuilder.Shape in
            let c = CGPoint(x: p.x * size.width, y: p.y * size.height)
            return .init(kind: .ellipse(CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)))
        }
        let mask = MaskBuilder.mask(size: size, shapes: shapes, feather: r * 0.45)
        // Re-add a little grain so the healed spot doesn't look plastic.
        let grain = CIFilter(name: "CIRandomGenerator")?.outputImage?
            .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.03, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0.03, y: 0, z: 0, w: 0),
                                              "inputBVector": CIVector(x: 0.03, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                                              "inputBiasVector": CIVector(x: -0.015, y: -0.015, z: -0.015, w: 0)])
            .cropped(to: img.extent)
        let textured = grain.map { $0.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: patch]).cropped(to: img.extent) } ?? patch
        return blend(textured, over: img, mask: mask)
    }

    // MARK: - Makeup

    static func tint(_ img: CIImage, color: RGB) -> CIImage {
        let c = solid(color, extent: img.extent)
        let colored = c.applyingFilter("CIColorBlendMode", parameters: [kCIInputBackgroundImageKey: img]).cropped(to: img.extent)
        let multiplied = c.applyingFilter("CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: img]).cropped(to: img.extent)
        return dissolve(from: colored, to: multiplied, amount: 0.35)
    }

    static func makeup(_ input: EditInput, look: MakeupLook, strength: CGFloat) -> CIImage {
        guard let face = input.face, strength > 0 else { return input.image }
        let img = input.image
        let size = img.extent.size
        let fr = face.rect(in: size)
        var out = img

        // Lips
        let outer = face.points(.outerLips, in: size), inner = face.points(.innerLips, in: size)
        if outer.count > 2 {
            let lipMask = MaskBuilder.mask(size: size, shapes: [.init(kind: .polygon(outer)), .init(kind: .polygon(GeometryMath.scale(inner, sx: 1.0, sy: 0.9)), value: 0)],
                                           feather: max(1, fr.width * 0.008))
            out = blend(tint(out, color: look.lip), over: out, mask: MaskBuilder.scale(lipMask, by: 0.85 * strength))
        }

        // Blush on cheeks
        if let le = face.center(of: .leftEye, in: size), let re = face.center(of: .rightEye, in: size),
           let mouth = face.center(of: .outerLips, in: size) {
            let mid = CGPoint(x: (le.x + re.x) / 2, y: (le.y + re.y) / 2)
            let rad = fr.width * 0.14
            var shapes: [MaskBuilder.Shape] = []
            for e in [le, re] {
                let dx: CGFloat = (e.x - mid.x) * 0.3
                let dy: CGFloat = (e.y - mouth.y) * 0.5
                let cx: CGFloat = e.x + dx
                let cy: CGFloat = e.y - dy
                let oval = CGRect(x: cx - rad, y: cy - rad * 0.8, width: rad * 2, height: rad * 1.6)
                shapes.append(MaskBuilder.Shape(kind: .ellipse(oval)))
            }
            let mask = MaskBuilder.subtract(MaskBuilder.mask(size: size, shapes: shapes, feather: rad * 0.6), MaskBuilder.mask(size: size, shapes: [.init(kind: .polygon(outer))], feather: 2))
            let soft = solid(look.blush, extent: img.extent).applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: img.extent)
            out = blend(soft, over: out, mask: MaskBuilder.scale(mask, by: 0.75 * strength))
        }

        // Eyeshadow
        if let shadow = look.shadow {
            var shapes: [MaskBuilder.Shape] = []
            var cut: [MaskBuilder.Shape] = []
            for r in [FaceRegion.leftEye, .rightEye] {
                let eye = face.points(r, in: size)
                guard eye.count > 2 else { continue }
                let h = GeometryMath.bounds(eye).height
                shapes.append(.init(kind: .polygon(GeometryMath.scale(eye, sx: 1.35, sy: 2.6, dy: h * 0.9))))
                cut.append(.init(kind: .polygon(GeometryMath.scale(eye, sx: 1.05, sy: 1.15))))
            }
            let mask = MaskBuilder.subtract(MaskBuilder.mask(size: size, shapes: shapes, feather: fr.width * 0.02),
                                            MaskBuilder.mask(size: size, shapes: cut, feather: 1))
            let shaded = solid(shadow, extent: img.extent).applyingFilter("CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: img.extent)
            out = blend(shaded, over: out, mask: MaskBuilder.scale(mask, by: 0.55 * strength))
        }
        return out
    }

    // MARK: - Hair

    static func hairMask(_ input: EditInput) -> CIImage? {
        guard let pm = input.personMask else { return nil }
        let img = input.image
        let size = img.extent.size
        let person = MaskBuilder.resized(pm, to: img.extent)
        guard let face = input.face else { return nil }
        let fr = face.rect(in: size)
        // Region where hair can be: around and above the head, down to slightly below the chin.
        let region = CGRect(x: fr.minX - fr.width * 0.9, y: fr.minY - fr.height * 0.15,
                            width: fr.width * 2.8, height: size.height)
        let allowed = MaskBuilder.mask(size: size, shapes: [.init(kind: .ellipse(region.insetBy(dx: 0, dy: -fr.height)))], feather: fr.width * 0.1)
        // Remove skin of the face and the neck below the chin.
        let skin = face.skinEllipse(in: size)
        let neck = CGRect(x: fr.minX + fr.width * 0.15, y: 0, width: fr.width * 0.7, height: fr.minY + fr.height * 0.2)
        let exclude = MaskBuilder.mask(size: size, shapes: [.init(kind: .ellipse(skin.insetBy(dx: fr.width * 0.03, dy: fr.height * 0.03))),
                                                            .init(kind: .ellipse(neck))], feather: fr.width * 0.04)
        return MaskBuilder.subtract(MaskBuilder.multiply(person, allowed), exclude)
    }

    static func hairColor(_ input: EditInput, shade: HairShade, strength: CGFloat) -> CIImage {
        let img = input.image
        guard strength > 0, let mask = hairMask(input) else { return img }
        let lift = max(0, shade.color.luminance - 0.25) * 0.35
        let base = img.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: lift, kCIInputContrastKey: 1.0 + lift * 0.4, kCIInputSaturationKey: 0.6])
        let colored = solid(shade.color, extent: img.extent).applyingFilter("CIColorBlendMode", parameters: [kCIInputBackgroundImageKey: base]).cropped(to: img.extent)
        let overlay = solid(shade.color, extent: img.extent).applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: colored]).cropped(to: img.extent)
        return blend(overlay, over: img, mask: MaskBuilder.scale(mask, by: 0.9 * strength))
    }

    // MARK: - Reshape

    static func reshape(_ input: EditInput, kind: ReshapeKind, strength: CGFloat) -> CIImage {
        guard let face = input.face, strength > 0 else { return input.image }
        let img = input.image
        let size = img.extent.size
        let fr = face.rect(in: size)
        func distort(_ name: String, _ c: CGPoint, radius: CGFloat, scale: CGFloat, on image: CIImage) -> CIImage {
            image.clampedToExtent().applyingFilter(name, parameters: [kCIInputCenterKey: CIVector(cgPoint: c), kCIInputRadiusKey: radius, kCIInputScaleKey: scale]).cropped(to: img.extent)
        }
        switch kind {
        case .slimFace:
            let c = CGPoint(x: fr.midX, y: fr.minY + fr.height * 0.3)
            return distort("CIPinchDistortion", c, radius: fr.width * 0.75, scale: 0.12 * strength, on: img)
        case .biggerEyes:
            var out = img
            for r in [FaceRegion.leftEye, .rightEye] {
                let pts = face.points(r, in: size)
                guard let c = GeometryMath.centroid(pts) else { continue }
                out = distort("CIBumpDistortion", c, radius: GeometryMath.bounds(pts).width * 1.1, scale: 0.28 * strength, on: out)
            }
            return out
        case .smallerNose:
            let pts = face.points(.nose, in: size)
            guard let c = GeometryMath.centroid(pts) else { return img }
            return distort("CIPinchDistortion", c, radius: GeometryMath.bounds(pts).width * 1.1, scale: 0.3 * strength, on: img)
        case .fullerLips:
            let pts = face.points(.outerLips, in: size)
            guard let c = GeometryMath.centroid(pts) else { return img }
            return distort("CIBumpDistortion", c, radius: GeometryMath.bounds(pts).width * 0.65, scale: 0.22 * strength, on: img)
        }
    }

    // MARK: - Looks

    static func filter(_ img: CIImage, preset: FilterPreset, strength: CGFloat) -> CIImage {
        let out: CIImage
        switch preset {
        case .vivid:
            out = img.applyingFilter("CIVibrance", parameters: ["inputAmount": 0.7]).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.12, kCIInputContrastKey: 1.06])
        case .warm:
            out = img.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 4800, y: 8)])
        case .cool:
            out = img.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 8800, y: -4)])
        case .chrome: out = img.applyingFilter("CIPhotoEffectChrome")
        case .fade: out = img.applyingFilter("CIPhotoEffectFade")
        case .instant: out = img.applyingFilter("CIPhotoEffectInstant")
        case .process: out = img.applyingFilter("CIPhotoEffectProcess")
        case .transfer: out = img.applyingFilter("CIPhotoEffectTransfer")
        case .mono: out = img.applyingFilter("CIPhotoEffectMono")
        case .noir: out = img.applyingFilter("CIPhotoEffectNoir")
        case .tonal: out = img.applyingFilter("CIPhotoEffectTonal")
        }
        return dissolve(from: img, to: out.cropped(to: img.extent), amount: strength)
    }

    static func glow(_ img: CIImage, style: GlowStyle, strength: CGFloat) -> CIImage {
        let w = img.extent.width
        var out: CIImage
        switch style {
        case .glow:
            out = img.clampedToExtent().applyingFilter("CIBloom", parameters: [kCIInputRadiusKey: w * 0.012, kCIInputIntensityKey: 0.6])
        case .softFocus:
            let soft = blurred(img, radius: w * 0.006)
            out = soft.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: img])
            out = dissolve(from: img, to: out.cropped(to: img.extent), amount: 0.45)
        case .dreamy:
            out = img.clampedToExtent().applyingFilter("CIBloom", parameters: [kCIInputRadiusKey: w * 0.025, kCIInputIntensityKey: 0.8])
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 0.92, kCIInputSaturationKey: 1.05])
        case .golden:
            out = img.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 5000, y: 10)])
                .clampedToExtent().applyingFilter("CIBloom", parameters: [kCIInputRadiusKey: w * 0.015, kCIInputIntensityKey: 0.5])
        }
        return dissolve(from: img, to: out.cropped(to: img.extent), amount: strength)
    }

    static func adjust(_ img: CIImage, _ a: Adjustments) -> CIImage {
        guard !a.isIdentity else { return img }
        var out = img
        out = out.applyingFilter("CIColorControls", parameters: [
            kCIInputBrightnessKey: a[.brightness] * 0.25,
            kCIInputContrastKey: 1 + a[.contrast] * 0.35,
            kCIInputSaturationKey: 1 + a[.saturation],
        ])
        if a[.exposure] != 0 { out = out.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: a[.exposure] * 1.5]) }
        if a[.warmth] != 0 {
            out = out.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 6500 - a[.warmth] * 2500, y: 0)])
        }
        if a[.highlights] != 0 || a[.shadows] != 0 {
            out = out.applyingFilter("CIHighlightShadowAdjust", parameters: ["inputHighlightAmount": 1 + min(0, a[.highlights]),
                                                                "inputShadowAmount": a[.shadows]])
            if a[.highlights] > 0 {
                out = out.applyingFilter("CIToneCurve", parameters: ["inputPoint3": CIVector(x: 0.75, y: 0.75 + a[.highlights] * 0.1)])
            }
        }
        if a[.sharpness] > 0 { out = out.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: a[.sharpness]]) }
        if a[.sharpness] < 0 { out = blurred(out, radius: -a[.sharpness] * img.extent.width * 0.004) }
        if a[.vignette] != 0 {
            out = out.applyingFilter("CIVignette", parameters: [kCIInputIntensityKey: a[.vignette] * 1.5, kCIInputRadiusKey: 1.5])
        }
        return out.cropped(to: img.extent)
    }

    // MARK: - Background

    static func personMask(_ input: EditInput) -> CIImage? {
        guard let pm = input.personMask else { return nil }
        let m = MaskBuilder.resized(pm, to: input.image.extent)
        return m.clampedToExtent().applyingGaussianBlur(sigma: 1.2).cropped(to: input.image.extent)
    }

    static func backgroundBlur(_ input: EditInput, style: BlurStyle, strength: CGFloat) -> CIImage {
        let img = input.image
        guard strength > 0, let mask = personMask(input) else { return img }
        let w = img.extent.width
        let bg: CIImage
        switch style {
        case .lens: bg = blurred(img, radius: w * 0.012 * strength)
        case .strong: bg = blurred(img, radius: w * 0.03 * strength)
        case .motion:
            bg = img.clampedToExtent().applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: w * 0.04 * strength, kCIInputAngleKey: 0]).cropped(to: img.extent)
        case .zoom:
            let c = CIVector(x: img.extent.midX, y: img.extent.midY)
            bg = img.clampedToExtent().applyingFilter("CIZoomBlur", parameters: [kCIInputCenterKey: c, "inputAmount": w * 0.03 * strength]).cropped(to: img.extent)
        }
        return blend(img, over: bg, mask: mask)
    }

    static func background(_ input: EditInput, style: BackgroundStyle) -> CIImage {
        let img = input.image
        guard let mask = personMask(input) else { return img }
        let (top, bottom) = style.colors
        let e = img.extent
        let gradient = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: e.midX, y: e.maxY), "inputColor0": ciColor(top),
            "inputPoint1": CIVector(x: e.midX, y: e.minY), "inputColor1": ciColor(bottom),
        ])?.outputImage?.cropped(to: e) ?? solid(top, extent: e)
        return blend(img, over: gradient, mask: mask)
    }

    // MARK: - Geometry

    static func crop(_ img: CIImage, action: CropAction) -> CIImage {
        switch action {
        case .rotate:
            return normalizeOrigin(img.oriented(.right))
        case .flip:
            return normalizeOrigin(img.oriented(.upMirrored))
        default:
            guard let aspect = action.aspect?.value else { return img }
            let rect = ImageMath.centeredCrop(size: img.extent.size, aspect: aspect).offsetBy(dx: img.extent.minX, dy: img.extent.minY)
            return normalizeOrigin(img.cropped(to: rect))
        }
    }

    static func normalizeOrigin(_ img: CIImage) -> CIImage {
        img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
    }
}
