import Foundation

/// The version shown in Settings, e.g. "1.1.42 (42)". CI stamps a unique
/// version and build number into every IPA.
enum AppVersion {
    static func display(info: [String: Any]?) -> String {
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        guard let build = info?["CFBundleVersion"] as? String, !build.isEmpty, build != version else {
            return version
        }
        return "\(version) (\(build))"
    }

    static var display: String { display(info: Bundle.main.infoDictionary) }
}
