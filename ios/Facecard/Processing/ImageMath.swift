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

/// Zoom and pan state of the editor canvas. `zoom` is relative to aspect-fit (1 = whole photo
/// visible); `focus` is the normalized image point (top-left origin) shown at the canvas centre.
struct CanvasZoom: Equatable {
    var zoom: CGFloat = 1
    var focus = CGPoint(x: 0.5, y: 0.5)

    static let maxZoom: CGFloat = 6
    static let maxAutoZoom: CGFloat = 2.5

    /// Where the image is drawn in the canvas. The image always covers the canvas along any axis
    /// where it is larger than the canvas, and is centred along any axis where it is smaller.
    func imageRect(imageSize: CGSize, canvas: CGSize) -> CGRect {
        let fit = ImageMath.aspectFitRect(imageSize: imageSize, in: CGRect(origin: .zero, size: canvas))
        guard fit.width > 0 else { return .zero }
        let w = fit.width * zoom, h = fit.height * zoom
        return CGRect(x: Self.place(canvas.width / 2 - focus.x * w, length: w, in: canvas.width),
                      y: Self.place(canvas.height / 2 - focus.y * h, length: h, in: canvas.height),
                      width: w, height: h)
    }

    /// Rewrites `focus` to the point actually shown, so panning past an edge doesn't build up slack.
    func clamped(imageSize: CGSize, canvas: CGSize) -> CanvasZoom {
        let r = imageRect(imageSize: imageSize, canvas: canvas)
        guard r.width > 0, r.height > 0 else { return self }
        return CanvasZoom(zoom: zoom, focus: CGPoint(x: (canvas.width / 2 - r.minX) / r.width,
                                                     y: (canvas.height / 2 - r.minY) / r.height))
    }

    /// Opening view: fill the canvas (no empty bands) and frame the face and chest, centred on the
    /// face horizontally and a little below it vertically, zooming in only when the face is small.
    /// `face` is normalized with a bottom-left origin.
    static let faceShare: CGFloat = 0.3
    static let chestDrop: CGFloat = 0.45

    static func auto(imageSize: CGSize, canvas: CGSize, face: CGRect?) -> CanvasZoom {
        let fit = ImageMath.aspectFitRect(imageSize: imageSize, in: CGRect(origin: .zero, size: canvas))
        guard fit.width > 0, fit.height > 0 else { return CanvasZoom() }
        let fill = max(canvas.width / fit.width, canvas.height / fit.height)
        var zoom = fill
        var focus = CGPoint(x: 0.5, y: 0.5)
        if let f = face, f.height > 0 {
            focus = CGPoint(x: f.midX, y: 1 - f.midY + f.height * chestDrop)
            let faceZoom = canvas.height * faceShare / (f.height * fit.height)
            zoom = max(zoom, faceZoom)
        }
        zoom = min(max(1, zoom), max(fill, maxAutoZoom))
        return CanvasZoom(zoom: zoom, focus: focus).clamped(imageSize: imageSize, canvas: canvas)
    }

    private static func place(_ origin: CGFloat, length: CGFloat, in extent: CGFloat) -> CGFloat {
        length > extent ? min(0, max(extent - length, origin)) : (extent - length) / 2
    }
}
