// The first launch: a download that breaks off goes on, one part that fails does not hold up the others,
// and the window fits in every language. Run by scripts/setuptest.sh with a home folder of its own.
import AppKit
import SwiftUI

@main struct SetupTest {
    final class Outside: NSWindow { override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r } }
    @MainActor static var failures = 0
    @MainActor static func check(_ ok: Bool, _ what: String) { print("  \(ok ? "✓" : "✗") \(what)"); if !ok { failures += 1 } }

    @MainActor static func host() -> NSHostingView<AnyView> {
        let h = NSHostingView(rootView: AnyView(SetupView().environment(AppModel.shared).environment(\.locale, Localizer.shared.locale)
            .environment(\.layoutDirection, Localizer.shared.isRTL ? .rightToLeft : .leftToRight).background(Theme.background)))
        h.safeAreaRegions = []
        return h
    }

    @MainActor static func shot(_ path: String, dark: Bool) async {
        let h = host(), size = CGSize(width: 680, height: 600)
        let win = Outside(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        win.titlebarAppearsTransparent = true; win.titleVisibility = .hidden; win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        win.contentView = h; win.setFrameOrigin(NSPoint(x: -20000, y: -20000)); win.orderFrontRegardless()
        for _ in 0..<5 { h.layoutSubtreeIfNeeded(); try? await Task.sleep(nanoseconds: 150_000_000) }
        let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds)!
        h.cacheDisplay(in: h.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        win.orderOut(nil)
    }

    @MainActor static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
        Localizer.savesChoice = false
        let out = CommandLine.arguments[1], site = CommandLine.arguments[2], m = AppModel.shared
        // Never the components of whoever runs this.
        guard ToolLocator.binDir.resolvingSymlinksInPath().path.hasPrefix(URL(fileURLWithPath: out).resolvingSymlinksInPath().path + "/home/") else { print("  ✗ not a home of its own: \(ToolLocator.binDir.path)"); exit(1) }
        func item(_ name: String, _ program: String, _ file: String, folder: String? = nil) -> ToolInstaller.Item {
            .init(name: name, urls: [URL(string: site + "/" + file)!], isZip: true, binaryName: program, folderName: folder)
        }

        print("== Installing")
        Localizer.shared.override = "en"
        let parts = [item("engine", "yt-dlp_macos", "engine.zip", folder: "yt-dlp-engine"), item("probe", "ffprobe", "missing.zip"), item("scripts", "deno", "deno.zip")]
        var seen: [AppModel.PartState] = []
        let watch = Task { while !Task.isCancelled { if let s = m.parts["yt-dlp_macos"], seen.last != s { seen.append(s) }; try? await Task.sleep(for: .milliseconds(5)) } }
        await m.installTools(parts)
        watch.cancel()
        let fm = FileManager.default
        check(fm.isExecutableFile(atPath: ToolLocator.engineExe.path) && m.parts["yt-dlp_macos"] == .done, "broken off in the middle, and there all the same: \(seen.count) steps seen")
        check(m.parts["ffprobe"] == .failed, "the one that is not there is marked")
        check(m.parts["deno"] == .done && fm.isExecutableFile(atPath: ToolLocator.binDir.appendingPathComponent("deno").path), "the one after it came")
        check(m.installError == L("e.http", "404") && !m.installing, "said: \(m.installError ?? "-")")
        let asked = ((try? String(contentsOfFile: out + "/site.log", encoding: .utf8)) ?? "").split(separator: "\n").filter { $0.hasPrefix("engine") }
        check(asked.count == 2 && asked[0] == "engine.zip 0" && !asked[1].hasSuffix(" 0"), "went on from where it stopped: \(asked)")

        print("== Words")
        let broke = ToolInstaller.words(URLError(.timedOut, userInfo: [NSURLErrorFailingURLErrorKey: URL(string: "https://github.com/x")!]))
        check(broke == L("yt.net") + " (github.com, -1001)", broke)

        print("== The window, 680×600 at the smallest")
        var high: [(String, CGFloat)] = [], wide: [String] = []
        for lang in Localizer.languages.map(\.code) {
            Localizer.shared.override = lang
            for state in 0..<3 {
                var t = Tools(); t.checked = true; t.ffmpeg = URL(fileURLWithPath: "/usr/local/bin/ffmpeg"); m.tools = t
                m.showSetup(state)
                let s = host().fittingSize
                high.append(("\(lang) \(state)", s.height)); if s.width > 680 { wide.append(lang) }
            }
        }
        let most = high.max { $0.1 < $1.1 }!
        check(high.count == 37 * 3 && most.1 <= 600 && wide.isEmpty, "\(high.count) windows, the highest \(most)")
        for (lang, state, dark) in [("ru", 0, false), ("ru", 1, true), ("ru", 2, false), (most.0.split(separator: " ").map(String.init)[0], 2, true), ("ar", 1, false)] {
            Localizer.shared.override = lang; m.showSetup(state)
            await shot("\(out)/\(lang)-\(state).png", dark: dark)
        }
        print(failures == 0 ? "ALL OK" : "FAILED: \(failures)")
        exit(failures == 0 ? 0 : 1)
    }
}

extension AppModel {
    /// Before the button, in the middle, and after a part that did not come: the three looks of the window.
    func showSetup(_ state: Int) {
        installing = state == 1; installError = nil; parts = [:]
        if state == 1 {
            parts = ["yt-dlp_macos": .loads(45), "ffprobe": .waits, "deno": .waits]
            installProgress = 0.15; installStatus = L("setup.downloading", L("c.engine"), "1", "3")
        }
        if state == 2 {
            parts = ["yt-dlp_macos": .failed, "ffprobe": .done, "deno": .failed]
            installError = ToolInstaller.words(URLError(.timedOut, userInfo: [NSURLErrorFailingURLErrorKey: URL(string: "https://release-assets.githubusercontent.com/x")!]))
        }
    }
}
