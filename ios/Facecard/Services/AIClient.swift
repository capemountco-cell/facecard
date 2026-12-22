import Foundation
import UIKit

enum AIError: LocalizedError, Equatable {
    case server(String), badResponse, offline
    var errorDescription: String? {
        switch self {
        case .server(let m): return m
        case .badResponse: return "The AI server returned an unexpected response."
        case .offline: return "You're offline. AI tools need an internet connection."
        }
    }
}

/// Talks to the Facecard Supabase Edge Function. The function holds the AI key;
/// the app only ships the project's public (publishable) anon key.
struct AIClient {
    static let endpoint = URL(string: "https://qxicmbqqyedtggaowvrr.supabase.co/functions/v1/facecard-ai")!
    static let publicKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InF4aWNtYnFxeWVkdGdnYW93dnJyIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTQxNTM1MDAsImV4cCI6MjEwOTcyOTUwMH0.-Maqm6RtG8nLqHyNa1OPo1kE5yQbgYOwlYatvZsHeV0"

    struct EditRequest: Codable, Equatable {
        var image: String
        var effect: String
        var option: String
        var size: String
    }

    struct EditResponse: Codable {
        var image: String?
        var error: String?
    }

    struct ClassifyRequest: Codable, Equatable {
        var task = "classify"
        var image: String
    }

    struct Classification: Codable, Equatable {
        var presentation: String
        var confidence: Double
        /// The interface to use, or nil when the server isn't confident enough.
        var interface: InterfaceGender? {
            guard confidence >= 0.6 else { return nil }
            switch presentation {
            case "male": return .male
            case "female": return .female
            default: return nil
            }
        }
    }

    struct Status: Codable {
        var ok: Bool
        var configured: Bool
    }

    var session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 180
        c.timeoutIntervalForResource = 240
        return URLSession(configuration: c)
    }()

    static func makeRequest(jpeg: Data, size: CGSize, effect: String, option: String) throws -> URLRequest {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(publicKey)", forHTTPHeaderField: "Authorization")
        req.setValue(publicKey, forHTTPHeaderField: "apikey")
        let body = EditRequest(image: jpeg.base64EncodedString(), effect: effect, option: option, size: ImageMath.aiSize(for: size))
        req.httpBody = try JSONEncoder().encode(body)
        return req
    }

    static func makeClassifyRequest(jpeg: Data) throws -> URLRequest {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(publicKey)", forHTTPHeaderField: "Authorization")
        req.setValue(publicKey, forHTTPHeaderField: "apikey")
        req.httpBody = try JSONEncoder().encode(ClassifyRequest(image: jpeg.base64EncodedString()))
        return req
    }

    /// Asks the server which tool set suits the face in `faceCrop`. Returns nil on any failure.
    func classify(faceCrop: UIImage) async -> Classification? {
        let small = faceCrop.normalized(maxEdge: 384)
        guard let jpeg = small.jpegData(compressionQuality: 0.8),
              let req = try? Self.makeClassifyRequest(jpeg: jpeg),
              let (data, response) = try? await session.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(Classification.self, from: data)
    }

    /// Decodes the server reply into image bytes, or throws the server's message.
    static func parse(data: Data, status: Int) throws -> Data {
        let decoded = try? JSONDecoder().decode(EditResponse.self, from: data)
        guard (200..<300).contains(status) else {
            throw AIError.server(decoded?.error ?? "AI server error (\(status)).")
        }
        guard let b64 = decoded?.image, let bytes = Data(base64Encoded: b64) else { throw AIError.badResponse }
        return bytes
    }

    /// Sends `image` for an AI edit and returns the result fitted to the original framing.
    func edit(_ image: UIImage, effect: String, option: String) async throws -> UIImage {
        let small = image.normalized(maxEdge: 1024)
        guard let jpeg = small.jpegData(compressionQuality: 0.88) else { throw AIError.badResponse }
        let req = try Self.makeRequest(jpeg: jpeg, size: small.size, effect: effect, option: option)
        let (data, response) = try await send(req)
        let bytes = try Self.parse(data: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        guard let result = UIImage(data: bytes) else { throw AIError.badResponse }
        return Self.fit(result, toAspectOf: image.size, maxEdge: max(image.size.width, image.size.height))
    }

    /// Sends a request, retrying once when an established connection drops mid-request
    /// (common on mobile for long AI calls). Only a missing connection is reported as offline.
    private func send(_ req: URLRequest) async throws -> (Data, URLResponse) {
        var attempt = 0
        while true {
            do {
                return try await session.data(for: req)
            } catch let e as URLError {
                attempt += 1
                if Self.isOffline(e) { throw AIError.offline }
                if Self.isRetryable(e), attempt < 2, !Task.isCancelled { continue }
                if e.code == .timedOut { throw AIError.server("The AI server took too long. Please try again.") }
                if e.code == .cancelled { throw e }
                throw AIError.server("Couldn't reach the AI server (\(e.code.rawValue)). Please try again.")
            }
        }
    }

    static func isOffline(_ e: URLError) -> Bool {
        [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff].contains(e.code)
    }

    static func isRetryable(_ e: URLError) -> Bool {
        [.networkConnectionLost, .timedOut, .cannotConnectToHost, .dnsLookupFailed, .secureConnectionFailed].contains(e.code)
    }

    /// The model only outputs a few fixed sizes; crop back to the photo's aspect ratio.
    static func fit(_ result: UIImage, toAspectOf original: CGSize, maxEdge: CGFloat) -> UIImage {
        guard let cg = result.cgImage, original.height > 0 else { return result }
        let src = CGSize(width: cg.width, height: cg.height)
        let rect = ImageMath.centeredCrop(size: src, aspect: original.width / original.height)
        guard let cropped = cg.cropping(to: rect) else { return result }
        let target = ImageMath.fit(original, maxEdge: maxEdge)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            UIImage(cgImage: cropped).draw(in: CGRect(origin: .zero, size: target))
        }
    }

    func status() async -> Status? {
        var req = URLRequest(url: Self.endpoint)
        req.setValue("Bearer \(Self.publicKey)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 15
        guard let (data, _) = try? await session.data(for: req) else { return nil }
        return try? JSONDecoder().decode(Status.self, from: data)
    }
}
