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

    // MARK: - AI bleach + tone

    /// The original photo with the bleached hair of `bleached` (aligned, same extent) inside the
    /// original hair outline. Where the AI's hair doesn't reach the original outline (it tends to
    /// tidy fuzzy edges), the original hair takes the AI's own hair colours by brightness rank.
    static func bleachBase(original: CGImage, bleached: CIImage, face: CGRect?,
                           context: CIContext = Renderer.shared.context) -> CIImage? {
        let w = original.width, h = original.height, n = w * h
        guard let segO = HairSegmentation.segment(original),
              let mo = mask(from: segO, width: w, height: h, face: face),
              let bcg = context.createCGImage(bleached, from: CGRect(x: 0, y: 0, width: w, height: h)),
              let segA = HairSegmentation.segment(bcg) else { return nil }
        // The hair model can miss light or vividly dyed hair: then the AI's pixels inside the
        // original outline are used as they are.
        var ma = mask(from: segA, width: w, height: h, face: face) ?? Mask(width: w, height: h, values: [])
        if ma.values.filter({ $0 > 0.8 }).count < 200 { ma = Mask(width: w, height: h, values: mo.values) }
        let O = pixels(CIImage(cgImage: original), w: w, h: h, context: context)
        let A = pixels(CIImage(cgImage: bcg), w: w, h: h, context: context)
        // The AI's hair colours from dark to light (64 bins).
        var aiHair: [(Float, Int)] = []
        var origHair: [Float] = []
        for i in 0..<n {
            if ma.values[i] > 0.8 { aiHair.append((lum(A, i), i)) }
            if mo.values[i] > 0.5 { origHair.append(lum(O, i)) }
        }
        guard origHair.count > 200 else { return nil }
        if aiHair.count < 200 { aiHair = (0..<n).filter { mo.values[$0] > 0.8 }.map { (lum(A, $0), $0) } }
        guard aiHair.count > 200 else { return nil }
        aiHair.sort { $0.0 < $1.0 }
        origHair.sort()
        let bins = 64
        var pal = [[Float]](repeating: [0, 0, 0], count: bins)
        for b in 0..<bins {
            let lo = b * aiHair.count / bins, hi = max(lo + 1, (b + 1) * aiHair.count / bins)
            var acc: [Float] = [0, 0, 0]
            for j in lo..<hi { for c in 0..<3 { acc[c] += A[aiHair[j].1 * 4 + c] } }
            pal[b] = acc.map { $0 / Float(hi - lo) }
        }
        let side = Float(max(w, h))
        let cover = gaussian(ma.values, w: w, h: h, sigma: max(1, side / 600))
        let edge = gaussian(mo.values, w: w, h: h, sigma: max(1, side / 900))
        var out = O
        for i in 0..<n where edge[i] > 0.002 {
            let rank = Float(lowerBound(origHair, lum(O, i))) / Float(origHair.count - 1)
            let fill = pal[min(bins - 1, max(0, Int(rank * Float(bins - 1))))]
            let k = min(1, cover[i]), a = edge[i]
            for c in 0..<3 {
                let src = A[i * 4 + c] * k + fill[c] * (1 - k)
                out[i * 4 + c] = O[i * 4 + c] * (1 - a) + src * a
            }
        }
        return image(out, w: w, h: h)
    }

    /// Tones the bleached hair of `base` (from bleachBase, same size as `image`) to `color`, like a
    /// toner over bleach, aiming for a natural salon result: the bleach's light and shade, the
    /// photo's own fine strand and scalp texture, deeper colour at the edges and hairline, the
    /// darkest roots left dark, and no foil-like highlights. `amount` 0...1.
    static func tone(_ image: CIImage, base: CIImage, mask: Mask, color: RGB, amount: Float,
                     context: CIContext = Renderer.shared.context) -> CIImage {
        let w = mask.width, h = mask.height, n = w * h
        guard amount > 0, n > 0 else { return image }
        let O = pixels(image, w: w, h: h, context: context)
        let B = pixels(base, w: w, h: h, context: context)
        var coreB: [Float] = [], coreO: [Float] = []
        var solid = [Float](repeating: 0, count: n)
        for i in 0..<n where mask.values[i] > 0.5 {
            solid[i] = 1
            if mask.values[i] > 0.8 { coreB.append(lum(B, i)); coreO.append(lum(O, i)) }
        }
        guard coreB.count > 50 else { return image }
        coreB.sort(); coreO.sort()
        let med = max(1e-4, coreB[coreB.count / 2])
        let hi = max(1e-4, coreO[Int(Float(coreO.count - 1) * 0.97)])
        let t = [color.r, color.g, color.b].map { Float(srgbToLinear(Double($0))) }
        let tY = 0.2126 * t[0] + 0.7152 * t[1] + 0.0722 * t[2]
        let g = 0.95 + 0.25 * min(1, tY / 0.5)
        let side = Float(max(w, h))
        let m = gaussian(mask.values, w: w, h: h, sigma: max(1, side / 900))
        let yO = (0..<n).map { lum(O, $0) }
        let yOBlur = gaussian(yO, w: w, h: h, sigma: max(1, side / 250))
        let edge = gaussian(solid, w: w, h: h, sigma: max(1, side / 200))
        let own: Float = 0.12, sat: Float = 0.95
        var out = O
        for i in 0..<n where m[i] > 0.002 {
            let yB = lum(B, i)
            var k = powf(max(0.05, min(3, yB / med)), g)
            k *= powf(max(0.2, min(4, (yO[i] + 0.01) / (yOBlur[i] + 0.01))), 0.45)  // the photo's own strands
            k *= 0.7 + 0.3 * max(0, min(1, edge[i] * 2 - 0.2))                       // deeper at edges
            k = min(k, 1.6 - 0.6 * expf(-k))                                          // soft shoulder
            let ownK: Float = (tY / med) * own
            let tintK: Float = k * (1 - own)
            var p: [Float] = [0, 0, 0]
            for c in 0..<3 {
                let tint: Float = t[c] * tintK
                let bleach: Float = B[i * 4 + c] * ownK
                p[c] = tint + bleach
            }
            let pY: Float = 0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2]
            for c in 0..<3 { p[c] = pY + (p[c] - pY) * sat }
            // The darkest roots stay dark; skin or background showing at the fuzzy edge stays as it was.
            let rank = Float(lowerBound(coreB, yB)) / Float(coreB.count - 1)
            let roots = max(0, min(1, (0.1 - rank) / 0.1)) * 0.35
            let bright = max(0, min(1, (yO[i] - hi) / (hi * 0.6)))
            let a = m[i] * (1 - max(roots, bright)) * amount
            for c in 0..<3 { out[i * 4 + c] = O[i * 4 + c] * (1 - a) + p[c] * a }
        }
        return self.image(out, w: w, h: h).transformed(by: CGAffineTransform(translationX: image.extent.minX, y: image.extent.minY))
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
