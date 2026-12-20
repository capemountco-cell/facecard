import CoreGraphics
import CoreImage

/// Builds grayscale masks (white = affected) in Core Image coordinates.
enum MaskBuilder {
    struct Shape {
        enum Kind { case polygon([CGPoint]), ellipse(CGRect), stroke([CGPoint], CGFloat) }
        var kind: Kind
        var value: CGFloat = 1   // 0...1 gray level
    }

    static func mask(size: CGSize, shapes: [Shape], feather: CGFloat) -> CIImage {
        let w = max(1, Int(size.width.rounded())), h = max(1, Int(size.height.rounded()))
        let extent = CGRect(x: 0, y: 0, width: w, height: h)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return CIImage(color: .black).cropped(to: extent)
        }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(extent)
        for shape in shapes {
            ctx.setFillColor(gray: shape.value, alpha: 1)
            ctx.setStrokeColor(gray: shape.value, alpha: 1)
            switch shape.kind {
            case .polygon(let pts):
                guard pts.count > 2 else { continue }
                ctx.beginPath(); ctx.addLines(between: pts); ctx.closePath(); ctx.fillPath()
            case .ellipse(let r):
                ctx.fillEllipse(in: r)
            case .stroke(let pts, let width):
                guard pts.count > 1 else { continue }
                ctx.setLineWidth(width); ctx.setLineCap(.round); ctx.setLineJoin(.round)
                ctx.beginPath(); ctx.addLines(between: pts); ctx.strokePath()
            }
        }
        guard let cg = ctx.makeImage() else { return CIImage(color: .black).cropped(to: extent) }
        var img = CIImage(cgImage: cg)
        if feather > 0.5 {
            img = img.clampedToExtent().applyingGaussianBlur(sigma: Double(feather)).cropped(to: extent)
        }
        return img
    }

    /// Multiplies a mask by `k` (0...1).
    static func scale(_ mask: CIImage, by k: CGFloat) -> CIImage {
        let v = CIVector(x: k, y: 0, z: 0, w: 0)
        return mask.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": v, "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
    }

    /// Returns a mask = a * (1 - b).
    static func subtract(_ a: CIImage, _ b: CIImage) -> CIImage {
        let inv = b.applyingFilter("CIColorInvert")
        return a.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: inv]).cropped(to: a.extent)
    }

    static func multiply(_ a: CIImage, _ b: CIImage) -> CIImage {
        a.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: b]).cropped(to: a.extent)
    }

    /// Scales a CGImage mask (e.g. person segmentation) to `extent`.
    static func resized(_ cg: CGImage, to extent: CGRect) -> CIImage {
        let img = CIImage(cgImage: cg)
        let sx = extent.width / img.extent.width, sy = extent.height / img.extent.height
        return img.transformed(by: CGAffineTransform(scaleX: sx, y: sy)).cropped(to: extent)
    }
}
