import CoreGraphics
import Foundation

/// Landmark regions we use for local (on-device) beauty effects.
enum FaceRegion: String, CaseIterable, Codable {
    case faceContour, leftEye, rightEye, leftEyebrow, rightEyebrow, outerLips, innerLips, nose
}

/// Face landmarks stored in *normalized* image coordinates (0...1, origin bottom-left,
/// matching Vision and Core Image). Normalized storage lets the same geometry be reused
/// for the full working image and for tiny option thumbnails.
struct FaceGeometry: Equatable, Codable {
    var boundingBox: CGRect
    var regions: [FaceRegion: [CGPoint]]

    func rect(in size: CGSize) -> CGRect {
        CGRect(x: boundingBox.minX * size.width, y: boundingBox.minY * size.height,
               width: boundingBox.width * size.width, height: boundingBox.height * size.height)
    }

    func points(_ region: FaceRegion, in size: CGSize) -> [CGPoint] {
        (regions[region] ?? []).map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
    }

    func center(of region: FaceRegion, in size: CGSize) -> CGPoint? {
        GeometryMath.centroid(points(region, in: size))
    }

    /// Ellipse that covers the skin of the face including the forehead.
    func skinEllipse(in size: CGSize) -> CGRect {
        let r = rect(in: size)
        return CGRect(x: r.minX + r.width * 0.02, y: r.minY - r.height * 0.02,
                      width: r.width * 0.96, height: r.height * 1.32)
    }
}

enum GeometryMath {
    static func centroid(_ pts: [CGPoint]) -> CGPoint? {
        guard !pts.isEmpty else { return nil }
        let sx = pts.reduce(0) { $0 + $1.x }, sy = pts.reduce(0) { $0 + $1.y }
        return CGPoint(x: sx / CGFloat(pts.count), y: sy / CGFloat(pts.count))
    }

    /// Scales a polygon around its centroid (sx horizontally, sy vertically).
    static func scale(_ pts: [CGPoint], sx: CGFloat, sy: CGFloat, dy: CGFloat = 0) -> [CGPoint] {
        guard let c = centroid(pts) else { return pts }
        return pts.map { CGPoint(x: c.x + ($0.x - c.x) * sx, y: c.y + ($0.y - c.y) * sy + dy) }
    }

    static func bounds(_ pts: [CGPoint]) -> CGRect {
        guard let f = pts.first else { return .zero }
        var r = CGRect(origin: f, size: .zero)
        for p in pts.dropFirst() { r = r.union(CGRect(origin: p, size: .zero)) }
        return r
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
