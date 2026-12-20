import CoreGraphics

enum AspectRatio: String, CaseIterable, Identifiable, Codable {
    case original = "Original", square = "Square", fourFive = "4:5", threeFour = "3:4", nineSixteen = "9:16", sixteenNine = "16:9"
    var id: String { rawValue }
    /// width / height, nil for original
    var value: CGFloat? {
        switch self {
        case .original: return nil
        case .square: return 1
        case .fourFive: return 4.0 / 5.0
        case .threeFour: return 3.0 / 4.0
        case .nineSixteen: return 9.0 / 16.0
        case .sixteenNine: return 16.0 / 9.0
        }
    }
}

enum ImageMath {
    /// Largest centered rect of `aspect` (w/h) that fits inside `size`.
    static func centeredCrop(size: CGSize, aspect: CGFloat) -> CGRect {
        guard size.width > 0, size.height > 0, aspect > 0 else { return CGRect(origin: .zero, size: size) }
        let current = size.width / size.height
        if current > aspect {
            let w = (size.height * aspect).rounded(.down)
            return CGRect(x: ((size.width - w) / 2).rounded(.down), y: 0, width: w, height: size.height)
        } else {
            let h = (size.width / aspect).rounded(.down)
            return CGRect(x: 0, y: ((size.height - h) / 2).rounded(.down), width: size.width, height: h)
        }
    }

    /// Size scaled down (never up) so that the longest edge is at most `maxEdge`.
    static func fit(_ size: CGSize, maxEdge: CGFloat) -> CGSize {
        let longest = max(size.width, size.height)
        guard longest > maxEdge, longest > 0 else { return size }
        let s = maxEdge / longest
        return CGSize(width: (size.width * s).rounded(), height: (size.height * s).rounded())
    }

    /// Output size requested from the AI server for an input of `size`.
    static func aiSize(for size: CGSize) -> String {
        guard size.height > 0 else { return "1024x1024" }
        let a = size.width / size.height
        if a < 0.83 { return "1024x1536" }
        if a > 1.2 { return "1536x1024" }
        return "1024x1024"
    }
}

extension ImageMath {
    /// Rect occupied by an image of `imageSize` drawn aspect-fit inside `container`.
    static func aspectFitRect(imageSize: CGSize, in container: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else { return .zero }
        let s = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * s, h = imageSize.height * s
        return CGRect(x: container.midX - w / 2, y: container.midY - h / 2, width: w, height: h)
    }

    /// Converts a tap in view space (top-left origin) to normalized image space (bottom-left origin).
    /// Returns nil when the tap is outside the displayed image.
    static func normalizedPoint(_ p: CGPoint, inImageRect r: CGRect) -> CGPoint? {
        guard r.width > 0, r.height > 0, r.contains(p) else { return nil }
        return CGPoint(x: (p.x - r.minX) / r.width, y: 1 - (p.y - r.minY) / r.height)
    }

    /// Square crop around the face (normalized bottom-left geometry) in a top-left pixel space of `size`.
    static func faceSquare(face: CGRect?, size: CGSize, padding: CGFloat = 1.9) -> CGRect {
        guard let f = face, f.width > 0 else {
            let side = min(size.width, size.height)
            return CGRect(x: (size.width - side) / 2, y: max(0, (size.height - side) / 2 - size.height * 0.1), width: side, height: side)
                .intersection(CGRect(origin: .zero, size: size))
        }
        let cx = f.midX * size.width
        let cy = (1 - f.midY) * size.height - f.height * size.height * 0.1
        var side = max(f.width * size.width, f.height * size.height) * padding
        side = min(side, min(size.width, size.height))
        var x = cx - side / 2, y = cy - side / 2
        x = min(max(0, x), size.width - side)
        y = min(max(0, y), size.height - side)
        return CGRect(x: x, y: y, width: side, height: side)
    }
}
