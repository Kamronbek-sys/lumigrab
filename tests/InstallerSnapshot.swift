// Renders the installer's screens offscreen to PNG files (no screen access needed).
// Usage: scripts/installer_snapshot.sh <out-dir> [language codes…]
import AppKit
import SwiftUI

@main
struct InstallerSnapshot {
    @MainActor
    static func render<V: View>(_ view: V, to path: String, dark: Bool) async {
        let size = CGSize(width: 720, height: 480)
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView],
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
            let dark = n % 2 == 0
            await render(InstallerView(), to: "\(out)/\(lang)-1-language.png", dark: dark)
            await render(InstallerView(step: .ready), to: "\(out)/\(lang)-2-ready.png", dark: !dark)
            await render(InstallerView(step: .installing, status: L("ins.installing")), to: "\(out)/\(lang)-3-installing.png", dark: dark)
            await render(InstallerView(step: .done), to: "\(out)/\(lang)-4-done.png", dark: !dark)
            await render(InstallerView(step: .failed(L("ins.stillRunning"))), to: "\(out)/\(lang)-5-failed.png", dark: dark)
        }
    }
}
