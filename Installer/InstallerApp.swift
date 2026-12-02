import AppKit
import SwiftUI

@main
struct LumigrabInstallerApp: App {
    @NSApplicationDelegateAdaptor(InstallerDelegate.self) private var delegate

    init() {
        // Picking a language here only changes the installer's texts; the choice is saved for Lumigrab at the end.
        Localizer.savesChoice = false
        InstallerView.systemLanguage = Localizer.systemLanguage()
        // First install: the Mac's language. Reinstall or update: the language Lumigrab already uses,
        // so pressing Continue never changes it.
        if let saved = InstallerEngine.savedLanguage() { Localizer.shared.override = saved }
    }

    var body: some Scene {
        Window("Lumigrab", id: "installer") {
            InstallerView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .appInfo) {}
            CommandGroup(replacing: .systemServices) {}
            CommandGroup(replacing: .appVisibility) {}
            CommandGroup(replacing: .appTermination) {
                Button(L("quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .help) {}
        }
    }
}

final class InstallerDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { MenuCleaner.registerDefaults() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { MenuCleaner.install() }
    }
}
