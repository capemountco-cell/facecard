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
        func conv(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint]? {
            guard let region else { return nil }
            return region.normalizedPoints.map { CGPoint(x: bb.minX + CGFloat($0.x) * bb.width, y: bb.minY + CGFloat($0.y) * bb.height) }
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
