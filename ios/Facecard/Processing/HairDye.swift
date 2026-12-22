import CoreImage
import CoreGraphics
import Foundation

/// Recolours the hair that is already there, like a salon dye job. Nothing about the haircut
/// changes: every hair pixel keeps its place, and its brightness rank among the hair pixels picks
/// a shade from a dark-to-light ramp of the target colour, so strand texture, coils, shine and
/// shadows stay where they were. Only pixels inside the hair mask change.
enum HairDye {
    struct Tuning {
        var low: Float = 0.1      // ramp start: deepest shadow, as a multiple of the target colour
        var high: Float = 1.5     // ramp end: brightest strand
        var gamma: Float = 1.3    // >1 keeps more of the hair in the deeper shades
        var lift: Float = 0.35    // how far the brightest shades drift toward white
        var roots: Float = 0.45   // deeper colour at the roots and edges
    }

    /// The hair mask as floats (0...1), `width × height`, top row first.
    struct Mask {
        var width: Int, height: Int
        var values: [Float]
    }

    /// Resamples the 512×512 segmentation to the image size, sharpens it a little and drops
    /// anything far from the face (`face` in pixels, Core Image coordinates).
    static func mask(from cg: CGImage, width: Int, height: Int, face: CGRect?) -> Mask? {
        guard let src = grayBytes(cg) else { return nil }
        let sw = cg.width, sh = cg.height
        var out = [Float](repeating: 0, count: width * height)
        // Region around the head where hair can be (generous: long hair reaches the chest).
        var guardCentre = CGPoint.zero, rx: CGFloat = 0, ry: CGFloat = 0
        if let f = face {
            guardCentre = CGPoint(x: f.midX, y: CGFloat(height) - (f.midY - f.height * 0.6))
            rx = f.width * 2.8; ry = f.height * 3.9
        }
        for y in 0..<height {
            let fy = (Float(y) + 0.5) * Float(sh) / Float(height) - 0.5
            let y0 = max(0, min(sh - 1, Int(fy.rounded(.down)))), y1 = min(sh - 1, y0 + 1)
            let ty = max(0, min(1, fy - Float(y0)))
            for x in 0..<width {
                let fx = (Float(x) + 0.5) * Float(sw) / Float(width) - 0.5
                let x0 = max(0, min(sw - 1, Int(fx.rounded(.down)))), x1 = min(sw - 1, x0 + 1)
                let tx = max(0, min(1, fx - Float(x0)))
                let a = src[y0 * sw + x0], b = src[y0 * sw + x1], c = src[y1 * sw + x0], d = src[y1 * sw + x1]
                let p = ((a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty)
                var m = max(0, min(1, (p - 0.1) / 0.8))
                if rx > 0 {
                    let dx = (CGFloat(x) - guardCentre.x) / rx, dy = (CGFloat(y) - guardCentre.y) / ry
                    let r = Float(sqrt(dx * dx + dy * dy))
                    m *= max(0, min(1, (1.1 - r) / 0.2))
                }
                out[y * width + x] = m
            }
        }
        // Grow a touch so the outermost dark strands are coloured too (no dark rim at the edge).
        let r = max(2, max(width, height) / 400)
        return Mask(width: width, height: height, values: dilate(out, w: width, h: height, r: r))
    }

    /// Max filter, square of radius `r` (separable).
    static func dilate(_ src: [Float], w: Int, h: Int, r: Int) -> [Float] {
        var tmp = src, out = src
        for y in 0..<h {
            let row = y * w
            for x in 0..<w {
                var m: Float = 0
                for k in max(0, x - r)...min(w - 1, x + r) { m = max(m, src[row + k]) }
                tmp[row + x] = m
            }
        }
        for x in 0..<w {
            for y in 0..<h {
                var m: Float = 0
                for k in max(0, y - r)...min(h - 1, y + r) { m = max(m, tmp[k * w + x]) }
                out[y * w + x] = m
            }
        }
        return out
    }

    /// The colour ramp from deepest shadow to brightest highlight, linear RGB.
    static func palette(_ color: RGB, tuning: Tuning = Tuning(), count: Int = 64) -> [[Float]] {
        let t = [color.r, color.g, color.b].map { Float(srgbToLinear(Double($0))) }
        return (0..<count).map { i in
            let q = Float(i) / Float(count - 1)
            let k = tuning.low + (tuning.high - tuning.low) * powf(q, tuning.gamma)
            let p = t.map { $0 * k }
            let y = 0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2]
            let w = max(0, min(1, (k - 1) / 0.6)) * tuning.lift
            return p.map { $0 * (1 - w) + y * w }
        }
    }

    /// Dyes `image` (origin at zero) inside `mask` towards `color` by `amount` (0...1).
    static func apply(_ image: CIImage, mask: Mask, color: RGB, amount: Float, tuning: Tuning = Tuning(),
                      context: CIContext = Renderer.shared.context) -> CIImage {
        let w = mask.width, h = mask.height
        guard amount > 0, w > 0, h > 0, let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else { return image }
        let n = w * h
        var px = [Float](repeating: 0, count: n * 4)
        px.withUnsafeMutableBytes { buf in
            context.render(image, toBitmap: buf.baseAddress!, rowBytes: w * 16,
                           bounds: CGRect(x: image.extent.minX, y: image.extent.minY, width: CGFloat(w), height: CGFloat(h)),
                           format: .RGBAf, colorSpace: linear)
        }
        let m = mask.values
        // Log luminance of every pixel; the sorted values of the hair's core give each pixel its rank.
        var logY = [Float](repeating: 0, count: n)
        var core: [Float] = []
        core.reserveCapacity(n / 8)
        for i in 0..<n {
            let y = max(0, 0.2126 * px[i * 4] + 0.7152 * px[i * 4 + 1] + 0.0722 * px[i * 4 + 2])
            logY[i] = logf(y + 0.003)
            if m[i] > 0.8 { core.append(logY[i]) }
        }
        guard core.count > 50 else { return image }
        core.sort()
        // Skin showing through sparse hair is brighter than the hair itself: leave it alone.
        let brightest = expf(core[Int(Float(core.count - 1) * 0.97)]) - 0.003
        let edges = gaussian(m, w: w, h: h, sigma: Float(max(w, h)) / 250)
        let pal = palette(color, tuning: tuning)
        let last = Float(pal.count - 1)
        for i in 0..<n where m[i] > 0 {
            // Rank = share of core hair pixels darker than this one.
            var lo = 0, hi = core.count
            while lo < hi { let mid = (lo + hi) / 2; if core[mid] < logY[i] { lo = mid + 1 } else { hi = mid } }
            var rank = Float(lo) / Float(core.count - 1)
            rank = max(0, min(1, rank * (1 - tuning.roots + tuning.roots * max(0, min(1, edges[i])))))
            let f = rank * last, i0 = Int(f), i1 = min(pal.count - 1, i0 + 1), t = f - Float(i0)
            let y = expf(logY[i]) - 0.003
            let bright = max(0, min(1, (y - brightest) / (brightest * 1.5 + 1e-4)))
            let a = m[i] * (1 - bright) * amount
            for c in 0..<3 {
                let dyed = pal[i0][c] * (1 - t) + pal[i1][c] * t
                px[i * 4 + c] = px[i * 4 + c] * (1 - a) + dyed * a
            }
        }
        let data = px.withUnsafeBytes { Data($0) }
        return CIImage(bitmapData: data, bytesPerRow: w * 16, size: CGSize(width: w, height: h), format: .RGBAf, colorSpace: linear)
            .transformed(by: CGAffineTransform(translationX: image.extent.minX, y: image.extent.minY))
    }

    // MARK: - AI hair colour finishing

    /// The shade each AI hair colour is corrected toward (sRGB 0...255, median of the hair), so
    /// results look like real dye rather than the AI's own, darker and more saturated colour.
    ///
    /// Measured from photos of real dye jobs: Lime Green, Blonde, Platinum and Copper Brown.
    /// For those four the AI got the hue right but the real dye came out 1.4 to 1.8 times lighter
    /// (linear light) and a little softer. The other shades apply that to the AI's own result on
    /// neutral studio portraits: 1.5 times lighter and 15% less saturated (golden shades keep their
    /// saturation, or warm light turns them ashy).
    ///
    /// Ash Blonde and Sun-Kissed Brunette keep the AI's colour: an ash target turns grey in warm
    /// light, and a two-tone highlighted look has no single shade to aim for.
    static func referenceTarget(for shade: String) -> RGB? {
        switch shade {
        case "Lime Green": return RGB(162 / 255, 182 / 255, 70 / 255)
        case "Blonde": return RGB(187 / 255, 160 / 255, 115 / 255)
        case "Platinum": return RGB(200 / 255, 185 / 255, 175 / 255)
        case "Copper Brown": return RGB(79 / 255, 46 / 255, 33 / 255)
        case "Honey Blonde": return RGB(140 / 255, 100 / 255, 68 / 255)
        case "Golden Brown": return RGB(88 / 255, 61 / 255, 44 / 255)
        case "Caramel": return RGB(102 / 255, 70 / 255, 51 / 255)
        case "Strawberry Blonde": return RGB(151 / 255, 100 / 255, 70 / 255)
        case "Cinnamon": return RGB(70 / 255, 45 / 255, 37 / 255)
        case "Copper": return RGB(109 / 255, 53 / 255, 36 / 255)
        case "Auburn": return RGB(75 / 255, 42 / 255, 33 / 255)
        case "Chestnut": return RGB(63 / 255, 44 / 255, 37 / 255)
        case "Mahogany": return RGB(50 / 255, 27 / 255, 28 / 255)
        case "Burgundy": return RGB(53 / 255, 23 / 255, 27 / 255)
        case "Dark Chocolate": return RGB(44 / 255, 35 / 255, 32 / 255)
        case "Brown": return RGB(65 / 255, 46 / 255, 38 / 255)
        case "Black": return RGB(24 / 255, 24 / 255, 24 / 255)
        case "Rose Gold": return RGB(164 / 255, 115 / 255, 100 / 255)
        case "Red": return RGB(97 / 255, 23 / 255, 27 / 255)
        case "Pink": return RGB(174 / 255, 87 / 255, 100 / 255)
        case "Purple": return RGB(68 / 255, 33 / 255, 81 / 255)
        case "Blue": return RGB(26 / 255, 48 / 255, 103 / 255)
        case "Mint": return RGB(107 / 255, 141 / 255, 115 / 255)
        case "Silver": return RGB(121 / 255, 114 / 255, 112 / 255)
        default: return nil
        }
    }

    /// Per-channel gain that moves the AI hair's median colour `med` (linear) toward `target`
    /// (linear): hue fully, brightness only within limits (shadows must stay shadows).
    static func shadeGain(median med: [Float], target tgt: [Float]) -> [Float] {
        let wts: [Float] = [0.2126, 0.7152, 0.0722]
        let g = (0..<3).map { min(3, max(0.35, tgt[$0] / max(med[$0], 1e-4))) }
        var num: Float = 0, den: Float = 0
        for c in 0..<3 { num += g[c] * med[c] * wts[c]; den += med[c] * wts[c] }
        let ly = den > 0 ? num / den : 1
        return g.map { $0 / ly * min(2.2, max(0.8, ly)) }
    }

    /// Finishes an AI hair-colour edit (`ai`, aligned to `original`, same pixel size): the AI's
    /// hair is corrected toward the reference shade inside the hair, then blended into the
    /// original through a wide, soft version of the ORIGINAL hair outline, so the AI's own fuzzy
    /// strand edges come through while the face and background stay exactly as photographed.
    /// Nil when the original has no hair the model can find.
    static func finishAIColor(original: CGImage, ai: CIImage, face: CGRect?, target: RGB?,
                              context: CIContext = Renderer.shared.context) -> CIImage? {
        let w = original.width, h = original.height, n = w * h
        guard let seg = HairSegmentation.segment(original),
              let hm = mask(from: seg, width: w, height: h, face: face),
              hm.values.filter({ $0 > 0.8 }).count > 200 else { return nil }
        let O = pixels(CIImage(cgImage: original), w: w, h: h, context: context)
        var A = pixels(ai, w: w, h: h, context: context)
        let side = Float(max(w, h))
        func median(_ keep: (Int) -> Bool) -> [Float] {
            var ch: [[Float]] = [[], [], []]
            for i in 0..<n where keep(i) { for c in 0..<3 { ch[c].append(A[i * 4 + c]) } }
            return ch.map { col in
                let s = col.sorted()
                return s.isEmpty ? 0 : s[s.count / 2]
            }
        }
        // The AI's hair colour, before any correction.
        let hairMedian = median { hm.values[$0] > 0.8 }

        // Below the chin, only AI pixels that look like the AI's hair are taken: the hair model
        // can take a dark jacket for hair, and the AI's jacket is never placed exactly.
        var belowGate = [Float](repeating: 1, count: n)
        if let f = face {
            let chinRow = Float(h) - Float(f.minY)
            let fade = max(1, Float(f.height) * 0.15)
            var ref: Float = 0
            for c in 0..<3 { ref += hairMedian[c] * hairMedian[c] }
            ref = max(0.06, ref.squareRoot())
            for y in 0..<h {
                let t = min(1, max(0, (Float(y) - chinRow) / fade))
                guard t > 0 else { continue }
                for x in 0..<w {
                    let i = y * w + x
                    var d: Float = 0
                    for c in 0..<3 { let e = A[i * 4 + c] - hairMedian[c]; d += e * e }
                    let like = 1 - min(1, max(0, (d.squareRoot() / ref - 0.5) / 0.5))
                    belowGate[i] = 1 - t * (1 - like)
                }
            }
            belowGate = gaussian(belowGate, w: w, h: h, sigma: max(1, side / 400))
        }

        if let target {
            // Weight for the shade correction: the original hair, softened, and only where the AI
            // pixel really is hair (the AI often draws the cut a little smaller; correcting the
            // background there would leave a glowing halo round the head).
            var hw = gaussian(hm.values.map { min(1, max(0, ($0 - 0.25) / 0.6)) }, w: w, h: h, sigma: max(1, side / 300))
            let near = dilate(hm.values, w: w, h: h, r: max(2, Int(side / 20)))
            let med = hairMedian
            let bg = median { near[$0] > 0.5 && hm.values[$0] < 0.05 }
            var span: Float = 0
            for c in 0..<3 { span += (med[c] - bg[c]) * (med[c] - bg[c]) }
            span = max(1e-3, span.squareRoot())
            var hairLike = [Float](repeating: 0, count: n)
            for i in 0..<n where hw[i] > 0.002 {
                var d: Float = 0
                for c in 0..<3 { let e = A[i * 4 + c] - bg[c]; d += e * e }
                hairLike[i] = min(1, max(0, (d.squareRoot() / span - 0.25) / 0.35))
            }
            hairLike = gaussian(hairLike, w: w, h: h, sigma: max(1, side / 600))
            for i in 0..<n { hw[i] *= hairLike[i] }
            let tgt = [target.r, target.g, target.b].map { Float(srgbToLinear(Double($0))) }
            let gain = shadeGain(median: med, target: tgt)
            for i in 0..<n where hw[i] > 0.002 {
                for c in 0..<3 { A[i * 4 + c] *= 1 + (gain[c] - 1) * hw[i] }
            }
        }

        // Wide soft blend: grow the hair outline, then feather it.
        let core = hm.values.map { min(1, max(0, ($0 - 0.06) / 0.85)) }
        let grown = dilate(core, w: w, h: h, r: max(3, Int(side / 45)))
        let m = gaussian(grown, w: w, h: h, sigma: max(1, side / 90))
        var out = O
        for i in 0..<n where m[i] > 0.001 {
            let k = min(1, m[i]) * belowGate[i]
            for c in 0..<3 { out[i * 4 + c] = O[i * 4 + c] * (1 - k) + A[i * 4 + c] * k }
        }
        return image(out, w: w, h: h)
    }

    private static func lum(_ p: [Float], _ i: Int) -> Float {
        max(0, 0.2126 * p[i * 4] + 0.7152 * p[i * 4 + 1] + 0.0722 * p[i * 4 + 2])
    }

    private static func lowerBound(_ a: [Float], _ v: Float) -> Int {
        var lo = 0, hi = a.count
        while lo < hi { let mid = (lo + hi) / 2; if a[mid] < v { lo = mid + 1 } else { hi = mid } }
        return min(lo, a.count - 1)
    }

    /// Linear-light RGBA floats, top row first, of `image`'s first `w × h` pixels from its origin.
    static func pixels(_ image: CIImage, w: Int, h: Int, context: CIContext = Renderer.shared.context) -> [Float] {
        var px = [Float](repeating: 0, count: w * h * 4)
        guard let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else { return px }
        px.withUnsafeMutableBytes { buf in
            context.render(image, toBitmap: buf.baseAddress!, rowBytes: w * 16,
                           bounds: CGRect(x: image.extent.minX, y: image.extent.minY, width: CGFloat(w), height: CGFloat(h)),
                           format: .RGBAf, colorSpace: linear)
        }
        return px
    }

    static func image(_ px: [Float], w: Int, h: Int) -> CIImage {
        let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        let data = px.withUnsafeBytes { Data($0) }
        return CIImage(bitmapData: data, bytesPerRow: w * 16, size: CGSize(width: w, height: h), format: .RGBAf, colorSpace: linear)
    }

    static func srgbToLinear(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    // MARK: Helpers

    static func grayBytes(_ cg: CGImage) -> [Float]? {
        let w = cg.width, h = cg.height
        var bytes = [UInt8](repeating: 0, count: w * h)
        let ok = bytes.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? bytes.map { Float($0) / 255 } : nil
    }

    /// Gaussian blur approximated by three box blurs (separable running sums; cost is independent of sigma).
    static func gaussian(_ src: [Float], w: Int, h: Int, sigma: Float) -> [Float] {
        let width = Int((sqrtf(4 * sigma * sigma + 1)).rounded())
        let r = max(1, (width - 1) / 2)
        var a = src, b = [Float](repeating: 0, count: src.count)
        for _ in 0..<3 {
            boxH(a, &b, w: w, h: h, r: r)
            boxV(b, &a, w: w, h: h, r: r)
        }
        return a
    }

    private static func boxH(_ s: [Float], _ d: inout [Float], w: Int, h: Int, r: Int) {
        let norm = 1 / Float(2 * r + 1)
        for y in 0..<h {
            let row = y * w
            var acc: Float = 0
            for k in -r...r { acc += s[row + max(0, min(w - 1, k))] }
            for x in 0..<w {
                d[row + x] = acc * norm
                acc += s[row + min(w - 1, x + r + 1)] - s[row + max(0, x - r)]
            }
        }
    }

    private static func boxV(_ s: [Float], _ d: inout [Float], w: Int, h: Int, r: Int) {
        let norm = 1 / Float(2 * r + 1)
        for x in 0..<w {
            var acc: Float = 0
            for k in -r...r { acc += s[max(0, min(h - 1, k)) * w + x] }
            for y in 0..<h {
                d[y * w + x] = acc * norm
                acc += s[min(h - 1, y + r + 1) * w + x] - s[max(0, y - r) * w + x]
            }
        }
    }
}
