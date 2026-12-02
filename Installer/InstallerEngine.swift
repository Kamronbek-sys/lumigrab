import AppKit
import Foundation

/// Copies Lumigrab into the Applications folder, sets its language and opens it.
enum InstallerEngine {
    static let appBundleID = "com.lumigrab.mac"
    static let appName = "Lumigrab.app"

    enum Failure: LocalizedError {
        case missingPayload
        case stillRunning
        var errorDescription: String? {
            switch self {
            case .missingPayload: "Lumigrab.app is missing from the installer."
            case .stillRunning: L("ins.stillRunning")
            }
        }
    }

    /// The app carried inside the installer bundle.
    static var payload: URL? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent(appName),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// /Applications when it can be written to (admin accounts), otherwise ~/Applications.
    static func destinationFolder() -> URL {
        let system = URL(fileURLWithPath: "/Applications", isDirectory: true)
        if FileManager.default.isWritableFile(atPath: system.path) { return system }
        let user = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        try? FileManager.default.createDirectory(at: user, withIntermediateDirectories: true)
        return user
    }

    /// Asks a running Lumigrab to quit (it pauses its downloads) and waits for it.
    static func quitRunningApp(timeout: TimeInterval = 10) async -> Bool {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID)
        guard !running.isEmpty else { return true }
        running.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID).isEmpty { return true }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID).isEmpty
    }

    /// Copies `source` into `folder`, replacing an older version only once the new copy is complete.
    @discardableResult
    static func install(from source: URL, into folder: URL) throws -> URL {
        let fm = FileManager.default
        let dest = folder.appendingPathComponent(appName)
        let temp = folder.appendingPathComponent(".Lumigrab-installing-\(UUID().uuidString.prefix(8)).app")
        try fm.copyItem(at: source, to: temp)
        do {
            if fm.fileExists(atPath: dest.path) {
                _ = try fm.replaceItemAt(dest, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: dest)
            }
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
        clearQuarantine(dest)
        return dest
    }

    /// The copy inherits the download's quarantine flag; the person already chose to open this installer,
    /// so the installed app shouldn't ask a second time.
    static func clearQuarantine(_ url: URL) {
        removexattr(url.path, "com.apple.quarantine", XATTR_NOFOLLOW)
        let items = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        for item in items { removexattr(item.path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }

    /// Makes Lumigrab open in `code` (the same setting as Settings → App → Language).
    /// nil = follow the Mac's language, so a later change of the system language still reaches the app.
    static func setLanguage(_ code: String?, domain: String = appBundleID) {
        guard let d = UserDefaults(suiteName: domain) else { return }
        if let code {
            d.set(code, forKey: "appLanguage")
            d.set([code], forKey: "AppleLanguages")
        } else {
            d.removeObject(forKey: "appLanguage")
            d.removeObject(forKey: "AppleLanguages")
        }
        d.synchronize()
    }

    /// The language picked earlier in Lumigrab's settings, if any.
    static func savedLanguage(domain: String = appBundleID) -> String? {
        guard let code = UserDefaults.standard.persistentDomain(forName: domain)?["appLanguage"] as? String,
              Localizer.languages.contains(where: { $0.code == code }) else { return nil }
        return code
    }

    static func open(_ app: URL) async {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: config)
    }
}
