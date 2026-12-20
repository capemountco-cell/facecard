import CoreImage
import Vision

/// Runs Vision on a working image: face landmarks, person segmentation and hair segmentation.
enum FaceAnalyzer {
    struct Result {
        var face: FaceGeometry?
        var personMask: CGImage?
        /// 512×512 gray, white = hair (see HairSegmentation).
        var hairMask: CGImage?
    }

    static func analyze(_ cgImage: CGImage) async -> Result {
        await Task.detached(priority: .userInitiated) {
            Result(face: detectFace(cgImage), personMask: segmentPerson(cgImage), hairMask: HairSegmentation.segment(cgImage))
        }.value
    }

    static func detectFace(_ cgImage: CGImage) -> FaceGeometry? {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        do { try handler.perform([request]) } catch { return nil }
        guard let obs = request.results?.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }),
              let lm = obs.landmarks else { return nil }
        let bb = obs.boundingBox
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        // Landmarks must lie on the face: Vision has been seen returning garbage points (far
        // outside the image) for some regions; such a region is dropped and callers fall back.
        let plausible = bb.insetBy(dx: -bb.width * 0.5, dy: -bb.height * 0.5)
        func conv(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint]? {
            guard let region, region.pointCount > 0 else { return nil }
            let pts = region.pointsInImage(imageSize: size).map { CGPoint(x: $0.x / size.width, y: $0.y / size.height) }
            guard pts.allSatisfy({ $0.x.isFinite && $0.y.isFinite && plausible.contains($0) }) else { return nil }
            return pts
        }
        var regions: [FaceRegion: [CGPoint]] = [:]
        regions[.faceContour] = conv(lm.faceContour)
        regions[.leftEye] = conv(lm.leftEye)
        regions[.rightEye] = conv(lm.rightEye)
        regions[.leftEyebrow] = conv(lm.leftEyebrow)
        regions[.rightEyebrow] = conv(lm.rightEyebrow)
        regions[.outerLips] = conv(lm.outerLips)
        regions[.innerLips] = conv(lm.innerLips)
        regions[.nose] = conv(lm.nose)
        return FaceGeometry(boundingBox: bb, regions: regions)
    }

    static func segmentPerson(_ cgImage: CGImage) -> CGImage? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        do { try handler.perform([request]) } catch { return nil }
        guard let buffer = request.results?.first?.pixelBuffer else { return nil }
        let ci = CIImage(cvPixelBuffer: buffer)
        return Renderer.shared.context.createCGImage(ci, from: ci.extent)
    }
}
