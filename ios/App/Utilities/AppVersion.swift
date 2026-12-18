import Foundation

enum AppVersion {
    /// "2.0.1 (42)" — marketing version and build number from the bundle's Info.plist.
    static func displayString() -> String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}
