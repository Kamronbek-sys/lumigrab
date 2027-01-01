import AppKit
import SwiftUI

@main
struct LumigrabApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window("Lumigrab", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 680, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 820)
        .commands {
            CommandGroup(replacing: .appInfo) { AboutMenuButton() }
            // Only About, Quit and the "Download" menu: no Services, Hide, Edit, Window or Help.
            CommandGroup(replacing: .systemServices) {}
            CommandGroup(replacing: .appVisibility) {}
            CommandGroup(replacing: .appTermination) {
                Button(L("quit")) { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .undoRedo) {}
            CommandGroup(replacing: .pasteboard) {}
            CommandGroup(replacing: .textEditing) {}
            CommandGroup(replacing: .toolbar) {}
            CommandGroup(replacing: .sidebar) {}
            CommandGroup(replacing: .windowSize) {}
            CommandGroup(replacing: .windowList) {}
            CommandGroup(replacing: .singleWindowList) {}
            CommandGroup(replacing: .windowArrangement) {}
            CommandGroup(replacing: .help) {}
            CommandMenu(L("menu.download")) {
                Button(L("menu.pasteAnalyze")) { model.pasteAndAnalyze() }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                Button(L("menu.analyze")) { model.reload() }
                    .keyboardShortcut("r", modifiers: .command)
                Button(L("download")) { model.fetch(model.tab == .fast ? model.last : nil) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!model.canDownload)
                Divider()
                Button(L("pauseAll")) { model.downloads.pauseAll() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(!model.downloads.hasPausable)
                Button(L("resumeAll")) { model.downloads.resumeAll() }
                    .keyboardShortcut("p", modifiers: [.command, .option])
                    .disabled(!model.downloads.hasPaused)
                Divider()
                Button(L("menu.openFolder")) { NSWorkspace.shared.open(model.options.outputURL) }
                Divider()
                Button(L("tools.update")) { Task { await model.updateYtDlp() } }
                Button(L("tools.recheck")) { Task { await model.refreshTools() } }
                Button(L("menu.clearFinished")) { model.downloads.clearFinished() }
            }
        }

        Window(L("menu.about"), id: "about") {
            AboutView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
    }
}

struct AboutMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button(L("menu.about")) { openWindow(id: "about") }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // A video in its small window goes on without the large one.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { MainActor.assumeIsolated { !AppModel.shared.watch.out } }

    func applicationWillFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            Traces.begin()
            #if FIRST_LAUNCH_EVERY_TIME
            ToolLocator.forget()   // after a crash something may be left
            #endif
            MenuCleaner.registerDefaults()
            Notices.shared.onAnswer = { button, info in
                // The Mac brings the app to the front, but leaves a window in the Dock where it is.
                if ["open", "play", "signIn"].contains(button), let w = NSApp.windows.first(where: { $0.isMiniaturized }) { w.deminiaturize(nil) }
                AppModel.shared.answer(button, info)
            }
            Notices.shared.start()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            MenuCleaner.install()
            DockIcon.shared.follow(AppModel.shared)
            SmallWindow.shared.allClosed = { NSApp.terminate(nil) }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppModel.shared.looked()
            Notices.shared.look()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let active = MainActor.assumeIsolated { AppModel.shared.downloads.activeCount }
        guard active > 0 else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = L("quit.title", "\(active)")
        alert.informativeText = L("quit.pauseText")
        alert.addButton(withTitle: L("quit"))
        alert.addButton(withTitle: L("cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        // Pause (not cancel) so the downloads continue next time the app opens.
        MainActor.assumeIsolated {
            AppModel.shared.downloads.suspendAll { sender.reply(toApplicationShouldTerminate: true) }
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared.downloads.save(); AppModel.shared.account.takeBackAll() }
        // All that was fetched, and nothing that was downloaded.
        Traces.end()
        #if FIRST_LAUNCH_EVERY_TIME
        ToolLocator.forget()
        #endif
    }
}
