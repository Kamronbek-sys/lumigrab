import AppKit
import Observation

/// The app icon exactly as macOS shows it right now: Default, Dark, Clear or Tinted,
/// following the light/dark appearance. Refreshed whenever any of these change.
@MainActor @Observable
final class AppIcon: NSObject {
    static let shared = AppIcon()

    private(set) var image: NSImage

    @ObservationIgnored private var appearanceObservation: NSKeyValueObservation?
    @ObservationIgnored private var started = false

    override init() {
        image = Self.load()
        super.init()
    }

    /// Bundle path of the app; the command-line preview tools fall back to the built app next to them.
    private static var appPath: String {
        let main = Bundle.main.bundlePath
        if main.hasSuffix(".app") { return main }
        let built = FileManager.default.currentDirectoryPath + "/build/Lumigrab.app"
        return FileManager.default.fileExists(atPath: built) ? built : main
    }

    private static func load() -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: appPath)
        icon.size = NSSize(width: 512, height: 512)
        return icon
    }

    func refresh() { image = Self.load() }

    /// Starts listening for appearance and icon-style changes (once).
    func startObserving() {
        guard !started, let app = NSApp else { return }
        started = true
        // Light ↔ dark.
        appearanceObservation = app.observe(\.effectiveAppearance) { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { AppIcon.shared.refresh() } }
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(changed), name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
        // Icon style (Default / Dark / Clear / Tinted) is a system-wide setting.
        UserDefaults.standard.addObserver(self, forKeyPath: "AppleIconAppearanceTheme", options: [.new], context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: "AppleIconAppearanceTintColor", options: [.new], context: nil)
        // Coming back from System Settings.
        NotificationCenter.default.addObserver(
            self, selector: #selector(changed), name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    @objc nonisolated private func changed() {
        // Give the system a moment to re-render the icon in the new style.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MainActor.assumeIsolated { AppIcon.shared.refresh() } }
    }

    nonisolated override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                           change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        changed()
    }
}
