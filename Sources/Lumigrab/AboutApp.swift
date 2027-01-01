import Foundation

/// What Info.plist says about the app; the preview tools, which have none of their own, read the one in the project.
enum AboutApp {
    static let version = told("CFBundleShortVersionString")
    static let copyright = told("NSHumanReadableCopyright")

    private static func told(_ key: String) -> String {
        (Bundle.main.infoDictionary?[key] ?? NSDictionary(contentsOfFile: "Resources/Info.plist")?[key]) as? String ?? ""
    }
}
