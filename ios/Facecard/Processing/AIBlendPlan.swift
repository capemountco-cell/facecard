import CoreGraphics
import Foundation

/// Decides where an AI result may change the photo. Everything outside the region keeps the
/// original pixels. Geometry is in pixel space with a bottom-left origin (Core Image / Vision).
enum AIBlendPlan {
    /// Similarity transform (uniform scale, rotation, translation) fitted by least squares.
    struct Similarity: Equatable {
        var a: CGFloat = 1, b: CGFloat = 0, tx: CGFloat = 0, ty: CGFloat = 0
        var scale: CGFloat { hypot(a, b) }
        var angle: CGFloat { atan2(b, a) }
        var affine: CGAffineTransform { CGAffineTransform(a: a, b: b, c: -b, d: a, tx: tx, ty: ty) }
        func apply(_ p: CGPoint) -> CGPoint { CGPoint(x: a * p.x - b * p.y + tx, y: b * p.x + a * p.y + ty) }

        /// Maps `src` points onto `dst` points (same count, at least 2).
        static func fit(from src: [CGPoint], to dst: [CGPoint]) -> Similarity? {
            guard src.count == dst.count, src.count >= 2 else { return nil }
            let n = CGFloat(src.count)
            let sc = CGPoint(x: src.map(\.x).reduce(0, +) / n, y: src.map(\.y).reduce(0, +) / n)
            let dc = CGPoint(x: dst.map(\.x).reduce(0, +) / n, y: dst.map(\.y).reduce(0, +) / n)
            var num1: CGFloat = 0, num2: CGFloat = 0, den: CGFloat = 0
            for (s, d) in zip(src, dst) {
                let sx = s.x - sc.x, sy = s.y - sc.y, dx = d.x - dc.x, dy = d.y - dc.y
                num1 += sx * dx + sy * dy
                num2 += sx * dy - sy * dx
                den += sx * sx + sy * sy
            }
            guard den > 1e-6 else { return nil }
            let a = num1 / den, b = num2 / den
            return Similarity(a: a, b: b, tx: dc.x - (a * sc.x - b * sc.y), ty: dc.y - (b * sc.x + a * sc.y))
        }

        /// True when the fit looks like the same face slightly reframed (not a wrong match).
        var isPlausible: Bool { scale > 0.75 && scale < 1.35 && abs(angle) < 0.35 }
    }

    /// Stable landmark anchors used to line the AI result up with the original.
    static func anchors(_ face: FaceGeometry, size: CGSize) -> [CGPoint]? {
        let regions: [FaceRegion] = [.leftEye, .rightEye, .nose, .outerLips]
        let pts = regions.compactMap { face.center(of: $0, in: size) }
        return pts.count == regions.count ? pts : nil
    }

    struct Region {
        var include: [MaskBuilder.Shape]
        var exclude: [MaskBuilder.Shape]
        var feather: CGFloat
        /// Only pixels above this y (bottom-left origin) may change; fades out below it.
        var floorY: CGFloat? = nil
        var floorFade: CGFloat = 0
        /// Where AI pixels may land relative to the person outline.
        var person: PersonRule = .inside
    }

    enum PersonRule { case inside, outside, any }

    static let longStyles: Set<String> = ["Long Hair", "Big Waves", "Box Braids", "Glam Blowout", "Butterfly Cut", "High Ponytail",
                                          "Locs", "Afro", "Knotless Braids", "Boho Braids", "Honey Boho Braids", "Fulani Braids", "Passion Twists", "Faux Locs",
                                          "Silk Press", "Twist Out", "High Top Fade", "Afro Puff"]

    /// The editable region for an AI effect. Every tool gets one, so nothing outside it changes.
    static func region(effect: String, option: String, face: FaceGeometry, size: CGSize) -> Region? {
        let r = face.rect(in: size)
        let w = r.width, h = r.height
        guard w > 2, h > 2 else { return nil }
        let mouth = face.center(of: .outerLips, in: size) ?? CGPoint(x: r.midX, y: r.minY + h * 0.25)
        let eyesL = face.center(of: .leftEye, in: size), eyesR = face.center(of: .rightEye, in: size)
        let eyes = (eyesL != nil && eyesR != nil)
            ? CGPoint(x: (eyesL!.x + eyesR!.x) / 2, y: (eyesL!.y + eyesR!.y) / 2)
            : CGPoint(x: r.midX, y: r.minY + h * 0.65)
        func ellipse(_ c: CGPoint, _ ew: CGFloat, _ eh: CGFloat) -> MaskBuilder.Shape {
            .init(kind: .ellipse(CGRect(x: c.x - ew / 2, y: c.y - eh / 2, width: ew, height: eh)))
        }
        /// Eyes, nose and mouth: kept from the original for hair edits so the face never drifts.
        func coreFeatures(scale: CGFloat) -> MaskBuilder.Shape? {
            let pts = [FaceRegion.leftEye, .rightEye, .nose, .outerLips].flatMap { face.points($0, in: size) }
            guard pts.count > 3 else { return nil }
            return .init(kind: .polygon(GeometryMath.scale(convexHull(pts), sx: scale, sy: scale)))
        }
        /// The whole face from brows to jaw: never changed by hair edits.
        func faceOval() -> MaskBuilder.Shape? {
            let pts = [FaceRegion.faceContour, .leftEyebrow, .rightEyebrow, .leftEye, .rightEye, .nose, .outerLips]
                .flatMap { face.points($0, in: size) }
            guard pts.count > 6 else { return coreFeatures(scale: 1.25) ?? .init(kind: .ellipse(face.skinEllipse(in: size))) }
            return .init(kind: .polygon(convexHull(pts)))
        }
        let feather = max(2, w * 0.07)

        switch effect {
        case "hairstyles", "hair", "hairColors":
            // Hair colours normally blend through the hair mask (AIComposite.hairColor); this
            // head region is the fallback when no hair is found.
            let long = longStyles.contains(option) || effect == "hairColors"
            let head = long
                ? ellipse(CGPoint(x: r.midX, y: r.midY - h * 0.1), w * 3.0, h * 4.6)
                : ellipse(CGPoint(x: r.midX, y: r.midY + h * 0.6), w * 2.2, h * 3.0)
            var region = Region(include: [head], exclude: faceOval().map { [$0] } ?? [], feather: feather)
            if !long {
                // Short styles: nothing below the mouth changes (neck, collar, jewellery stay).
                region.floorY = mouth.y - h * 0.1
                region.floorFade = h * 0.25
            }
            return region
        case "beards":
            var ex: [MaskBuilder.Shape] = []
            if let l = eyesL, let rr = eyesR {
                ex.append(ellipse(l, w * 0.32, h * 0.2)); ex.append(ellipse(rr, w * 0.32, h * 0.2))
            }
            return Region(include: [ellipse(CGPoint(x: r.midX, y: r.minY + h * 0.12), w * 1.4, h * 1.0)], exclude: ex, feather: feather)
        case "smiles":
            return Region(include: [ellipse(CGPoint(x: mouth.x, y: mouth.y + h * 0.04), w * 1.0, h * 0.62)], exclude: [], feather: feather)
        case "emotions":
            return Region(include: [ellipse(CGPoint(x: r.midX, y: r.midY + h * 0.05), w * 1.2, h * 1.45)], exclude: [], feather: feather)
        case "glasses":
            return Region(include: [ellipse(CGPoint(x: eyes.x, y: eyes.y + h * 0.02), w * 1.45, h * 0.6)], exclude: [], feather: feather * 0.8)
        case "eyeColors":
            // Only the eyes themselves: a snug oval around each eye outline, so skin, brows and
            // everything else stay exactly as photographed.
            var shapes: [MaskBuilder.Shape] = []
            for region in [FaceRegion.leftEye, .rightEye] {
                let pts = face.points(region, in: size)
                guard pts.count > 2 else { continue }
                let b = GeometryMath.bounds(pts)
                shapes.append(ellipse(CGPoint(x: b.midX, y: b.midY), max(b.width * 1.3, w * 0.12), max(b.height * 1.9, h * 0.06)))
            }
            if shapes.count < 2 {
                // No eye outlines: where eyes sit in a face box.
                shapes = [0.3, 0.7].map { ellipse(CGPoint(x: r.minX + w * $0, y: r.minY + h * 0.62), w * 0.24, h * 0.12) }
            }
            return Region(include: shapes, exclude: [], feather: max(1.5, w * 0.015))
        case "age", "gender":
            return Region(include: [ellipse(CGPoint(x: r.midX, y: r.midY + h * 0.35), w * 2.8, h * 3.6)], exclude: [], feather: feather)
        case "remover":
            // Only the background changes; the person stays exactly as photographed.
            let all = MaskBuilder.Shape(kind: .polygon([CGPoint(x: -10, y: -10), CGPoint(x: size.width + 10, y: -10),
                                                        CGPoint(x: size.width + 10, y: size.height + 10), CGPoint(x: -10, y: size.height + 10)]))
            var region = Region(include: [all], exclude: faceOval().map { [$0] } ?? [], feather: feather * 0.5)
            region.person = .outside
            return region
        case "headshots":
            // New backdrop, clothes and light, but the face itself stays the original.
            let all = MaskBuilder.Shape(kind: .polygon([CGPoint(x: -10, y: -10), CGPoint(x: size.width + 10, y: -10),
                                                        CGPoint(x: size.width + 10, y: size.height + 10), CGPoint(x: -10, y: size.height + 10)]))
            var region = Region(include: [all], exclude: faceOval().map { [$0] } ?? [], feather: feather * 0.6)
            region.person = .any
            return region
        default:
            return nil
        }
    }

    /// Andrew's monotone chain.
    static func convexHull(_ points: [CGPoint]) -> [CGPoint] {
        let p = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard p.count > 2 else { return p }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [CGPoint] = [], upper: [CGPoint] = []
        for pt in p {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], pt) <= 0 { lower.removeLast() }
            lower.append(pt)
        }
        for pt in p.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], pt) <= 0 { upper.removeLast() }
            upper.append(pt)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }
}
