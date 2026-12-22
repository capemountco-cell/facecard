import CoreImage
import UIKit

final class Renderer {
    static let shared = Renderer()
    let context = CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: false])

    func cgImage(_ image: CIImage) -> CGImage? {
        context.createCGImage(image, from: image.extent.integral)
    }

    func uiImage(_ image: CIImage) -> UIImage? {
        cgImage(image).map { UIImage(cgImage: $0) }
    }
}

extension UIImage {
    /// Redraws into an `.up`-oriented bitmap, scaled so the longest edge is <= maxEdge.
    func normalized(maxEdge: CGFloat = 2048) -> UIImage {
        let pixelSize = CGSize(width: size.width * scale, height: size.height * scale)
        let target = ImageMath.fit(pixelSize, maxEdge: maxEdge)
        if imageOrientation == .up, target == pixelSize, cgImage != nil { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }

    var ciImageUp: CIImage? {
        if let cg = cgImage { return CIImage(cgImage: cg) }
        return CIImage(image: self)
    }
}
