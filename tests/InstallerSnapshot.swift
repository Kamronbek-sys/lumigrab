// Renders the installer's screens offscreen to PNG files (no screen access needed).
// Usage: scripts/installer_snapshot.sh <out-dir> [language codes…]
import AppKit
import SwiftUI

@main
struct InstallerSnapshot {
    /// A window that stays beside every screen; an ordinary one is brought back by the system.
    final class Outside: NSWindow { override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r } }

    @MainActor
    static func render<V: View>(_ view: V, to path: String, dark: Bool) async {
        let size = CGSize(width: 720, height: 592)   // with the title bar
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let win = Outside(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        win.titlebarAppearsTransparent = true
        win.appearance = host.appearance
        win.contentView = host
        win.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        win.orderFrontRegardless()
        for _ in 0..<6 {
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        win.orderOut(nil)
        print("saved \(path)")
    }

    @MainActor
    static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        Localizer.savesChoice = false
        let args = CommandLine.arguments
        let out = args[1]
        if let icon = NSImage(contentsOfFile: "docs/icon-1024.png") { NSApp.applicationIconImage = icon }
        let langs = args.count > 2 ? Array(args[2...]) : ["uz"]
        for (n, lang) in langs.enumerated() {
            Localizer.shared.override = lang
            let dark = n % 2 == 0, only = ProcessInfo.processInfo.environment["LOOK"]   // "dark" or "light": all of them that way
            await render(InstallerView(), to: "\(out)/\(lang)-1-language.png", dark: only.map { $0 == "dark" } ?? dark)
            await render(InstallerView(step: .installing, status: L("ins.installing")), to: "\(out)/\(lang)-2-installing.png", dark: only.map { $0 == "dark" } ?? dark)
            await render(InstallerView(step: .done), to: "\(out)/\(lang)-3-done.png", dark: only.map { $0 == "dark" } ?? !dark)
            await render(InstallerView(step: .failed(L("ins.stillRunning"))), to: "\(out)/\(lang)-4-failed.png", dark: only.map { $0 == "dark" } ?? dark)
        }
    }
}
