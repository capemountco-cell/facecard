import CoreGraphics
import CoreML
import Vision

/// Finds the hair in a photo with a small on-device model: Google's MediaPipe hair segmenter
/// (Apache 2.0), converted to Core ML. Returns a 512×512 grayscale image, white = hair.
enum HairSegmentation {
    static let side = 512

    private static let model: VNCoreMLModel? = {
        guard let url = Bundle.main.url(forResource: "HairSegmenter", withExtension: "mlmodelc") else { return nil }
        let config = MLModelConfiguration()
        config.computeUnits = .all
        guard let ml = try? MLModel(contentsOf: url, configuration: config) else { return nil }
        return try? VNCoreMLModel(for: ml)
    }()

    static var isAvailable: Bool { model != nil }

    static func segment(_ cgImage: CGImage) -> CGImage? {
        guard let model else { return nil }
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFill   // the model was trained on a stretched 512×512 input
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        do { try handler.perform([request]) } catch { return nil }
        guard let array = (request.results?.first as? VNCoreMLFeatureValueObservation)?.featureValue.multiArrayValue else {
            return nil
        }
        return grayImage(from: array)
    }

    /// Converts the model's [1, 1, H, W] probability array to an 8-bit gray image.
    static func grayImage(from array: MLMultiArray) -> CGImage? {
        let shape = array.shape.map(\.intValue)
        guard shape.count >= 2 else { return nil }
        let h = shape[shape.count - 2], w = shape[shape.count - 1]
        let strides = array.strides.map(\.intValue)
        let rowStride = strides[strides.count - 2], colStride = strides[strides.count - 1]
        var bytes = [UInt8](repeating: 0, count: w * h)
        func store(_ value: (Int) -> Float) {
            for y in 0..<h {
                for x in 0..<w {
                    let v = value(y * rowStride + x * colStride)
                    bytes[y * w + x] = UInt8(max(0, min(255, v * 255 + 0.5)))
                }
            }
        }
        switch array.dataType {
        case .float32:
            let p = array.dataPointer.assumingMemoryBound(to: Float.self)
            store { p[$0] }
        case .double:
            let p = array.dataPointer.assumingMemoryBound(to: Double.self)
            store { Float(p[$0]) }
        default:
            store { array[$0].floatValue }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
