import Foundation

enum AppInfo {
    static let name = "Localfox"
    static let summary = String(
        localized: "Runs your dev servers on stable HTTPS domains.",
        comment: "One-line app summary shown in the About sheet"
    )
    static let author = "Ondra Kandera"
    static let repositoryURL = URL(string: "https://github.com/xergic/localfox")!

    static let versionLabel = "v\(version)"
    static let fullVersionLabel = String(
        localized: "Version \(version) (\(build))",
        comment: "App version and build number shown in the About sheet"
    )

    /// `$(MARKETING_VERSION)`, which the release workflow overrides from the git tag.
    private static let version = string(for: "CFBundleShortVersionString")
    private static let build = string(for: "CFBundleVersion")

    private static func string(for key: String) -> String {
        Bundle.main.infoDictionary?[key] as? String ?? "—"
    }
}
