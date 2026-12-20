import CoreImage
import CoreGraphics
import Foundation

/// Recolours hair like a salon dye job: the hair is lifted to the target colour, keeping its own
/// strand texture and lighting, with slightly deeper colour at the roots and edges. Only pixels
/// inside the hair mask change; everything else is left exactly as it was.
enum HairDye {
    struct Tuning {
        var texture: Float = 0.6      // how much of the hair's own strand detail is kept
        var lighting: Float = 0.5     // how much of the hair's large-scale shading is kept
        var roots: Float = 0.3        // darkening at the mask edge
        var sheen: Float = 0.03       // white sheen on the brightest strands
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
        return Mask(width: width, height: height, values: out)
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
        // Luminance, its large-scale blur (lighting) and the blurred mask (to find edges).
        var lum = [Float](repeating: 0, count: n)
        var sumY: Float = 0, sumM: Float = 0
        for i in 0..<n {
            let y = 0.2126 * px[i * 4] + 0.7152 * px[i * 4 + 1] + 0.0722 * px[i * 4 + 2]
            lum[i] = max(0, y)
            sumY += lum[i] * m[i]; sumM += m[i]
        }
        guard sumM > 1 else { return image }
        let meanY = sumY / sumM
        let side = Float(max(w, h))
        let lightBlur = gaussian(lum, w: w, h: h, sigma: side / 80)
        let edgeBlur = gaussian(m, w: w, h: h, sigma: side / 150)

        let target = [color.r, color.g, color.b].map { Float(srgbToLinear(Double($0))) }
        let targetY = max(1e-4, 0.2126 * target[0] + 0.7152 * target[1] + 0.0722 * target[2])
        for i in 0..<n where m[i] > 0 {
            let detail = tanhf(logf((lum[i] + 0.01) / (lightBlur[i] + 0.01)) / 0.5)
            let shade = tanhf(logf((lightBlur[i] + 0.01) / (meanY + 0.01)))
            let edge = max(0, min(1, 1 - edgeBlur[i]))
            let newY = targetY * expf(tuning.texture * detail + tuning.lighting * shade - tuning.roots * edge)
            let k = newY / targetY
            // Shadows hold less colour; the brightest strands pick up a little sheen.
            let sat = max(0.55, min(1, 0.55 + 0.45 * k))
            let sheen = max(0, detail) * tuning.sheen
            let a = m[i] * amount
            for c in 0..<3 {
                let dyed = newY + (target[c] * k - newY) * sat + sheen
                px[i * 4 + c] = px[i * 4 + c] * (1 - a) + dyed * a
            }
        }
        let data = px.withUnsafeBytes { Data($0) }
        return CIImage(bitmapData: data, bytesPerRow: w * 16, size: CGSize(width: w, height: h), format: .RGBAf, colorSpace: linear)
            .transformed(by: CGAffineTransform(translationX: image.extent.minX, y: image.extent.minY))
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
