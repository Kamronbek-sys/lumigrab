// Checks the installer: copying, replacing, the language it leaves for Lumigrab, and its steps, clicked in a window nobody sees.
// Nothing is put into Applications and the user's own settings are not touched: scripts/installertest.sh
import AppKit
import SwiftUI

@main
struct InstallerTest {
    nonisolated(unsafe) static var failed = 0
    static func ok(_ what: String, _ good: Bool, _ more: @autoclosure () -> String = "") {
        print((good ? "✓ " : "✗ ") + what + (good ? "" : ": " + more()))
        if !good { failed += 1 }
    }

    static func copying() throws {
        let fm = FileManager.default
        let room = fm.temporaryDirectory.appending(path: "lumigrab-installertest-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: room) }
        let apps = room.appending(path: "Applications"), from = room.appending(path: "disk/Lumigrab.app")
        func pack(_ version: String) throws {
            try? fm.removeItem(at: from)
            try fm.createDirectory(at: from.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
            try version.write(to: from.appending(path: "Contents/version"), atomically: true, encoding: .utf8)
            if version == "1" { try "x".write(to: from.appending(path: "Contents/old"), atomically: true, encoding: .utf8) }
            for f in ["", "Contents/version"] { _ = "0081;0;Safari;".withCString { setxattr(from.appending(path: f).path, "com.apple.quarantine", $0, 14, 0, 0) } }
        }
        func version() -> String? { try? String(contentsOf: apps.appending(path: "Lumigrab.app/Contents/version"), encoding: .utf8) }
        try fm.createDirectory(at: apps, withIntermediateDirectories: true)
        try pack("1")
        let there = try InstallerEngine.install(from: from, into: apps)
        ok("a first install puts the app in the folder", version() == "1" && there.lastPathComponent == "Lumigrab.app")
        ok("and it won't be asked about a second time", getxattr(there.path, "com.apple.quarantine", nil, 0, 0, 0) < 0 && getxattr(there.appending(path: "Contents/version").path, "com.apple.quarantine", nil, 0, 0, 0) < 0)
        try pack("2")
        try InstallerEngine.install(from: from, into: apps)
        ok("a newer one takes the place of the old one, whole", version() == "2" && !fm.fileExists(atPath: apps.appending(path: "Lumigrab.app/Contents/old").path))
        try fm.removeItem(at: from)
        ok("if copying fails, the old one stays", (try? InstallerEngine.install(from: from, into: apps)) == nil && version() == "2")
        ok("nothing half done is left behind", try fm.contentsOfDirectory(atPath: apps.path) == ["Lumigrab.app"])

        let domain = "com.lumigrab.installertest.\(ProcessInfo.processInfo.processIdentifier)"
        defer { UserDefaults.standard.removePersistentDomain(forName: domain) }
        InstallerEngine.setLanguage("uz", domain: domain)
        ok("the language chosen here is the one Lumigrab opens in", InstallerEngine.savedLanguage(domain: domain) == "uz")
        InstallerEngine.setLanguage(nil, domain: domain)
        ok("with the Mac's own language it follows the Mac", InstallerEngine.savedLanguage(domain: domain) == nil)
    }

    // MARK: The window

    /// A window that stays beside every screen; an ordinary one is brought back by the system.
    final class Outside: NSWindow { override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r } }
    @MainActor static var window: NSWindow!
    struct Thing { let label: String; let button: Bool; let frame: NSRect; let chosen: Bool }

    @MainActor static func things() -> [Thing] {
        var out: [Thing] = []
        func words(_ e: NSObject, _ q: String) -> String? {
            let s = NSSelectorFromString(q)
            guard e.responds(to: s), let a = e.perform(s)?.takeUnretainedValue() else { return nil }
            let t = (a as? NSAttributedString)?.string ?? a as? String
            return t?.isEmpty == false ? t : nil
        }
        func walk(_ e: AnyObject, _ depth: Int) {
            guard depth < 40, let o = e as? NSObject else { return }
            out.append(Thing(label: words(o, "accessibilityLabel") ?? words(o, "accessibilityTitle") ?? words(o, "accessibilityValue") ?? "", button: e.accessibilityRole?() == .button,
                             frame: window.convertFromScreen(e.accessibilityFrame?() ?? .zero), chosen: e.isAccessibilitySelected?() ?? false))
            (e.accessibilityChildren?() ?? []).forEach { walk($0 as AnyObject, depth + 1) }
        }
        walk(window.contentView!, 0)
        return out
    }

    @MainActor static func find(_ label: String) -> Thing? { things().first { $0.label == label && $0.frame.width > 0 } }

    @MainActor static func press(_ label: String) async {
        guard let t = find(label) else { ok("“\(label)” is there", false, things().filter(\.button).map(\.label).joined(separator: " | ")); return }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            NSApp.postEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: t.frame.midX, y: t.frame.midY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!, atStart: false)
            try? await Task.sleep(for: .milliseconds(60))
        }
        try? await Task.sleep(for: .milliseconds(600))
    }

    @MainActor static func steps() async {
        Localizer.shared.override = "en"
        InstallerView.systemLanguage = "en"
        let host = NSHostingView(rootView: InstallerView())
        window = Outside(contentRect: NSRect(x: 0, y: 0, width: 720, height: 592), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(1))
        func inside(_ all: [Thing]) -> Bool { all.allSatisfy { $0.frame.minX > 0 && $0.frame.maxX < 720 && $0.frame.minY > 0 && $0.frame.maxY < 592 } }
        let names = Localizer.languages.compactMap { find($0.name) }
        ok("all \(Localizer.languages.count) languages are in sight, without scrolling", names.count == Localizer.languages.count && inside(names) && Set(names.map { "\($0.frame)" }).count == names.count, "\(names.count)")
        ok("the one of the Mac is chosen already", find("English")?.chosen == true && names.filter(\.chosen).count == 1)
        ok("the version is told", find("Lumigrab " + AboutApp.version) != nil && !AboutApp.version.isEmpty)
        var wrong: [String] = []
        for l in Localizer.languages {
            Localizer.shared.override = l.code
            try? await Task.sleep(for: .milliseconds(40))
            let button = find(L("ins.install")), place = find(L("ins.readyText")), note = find(L("ins.langNote")), last = find("繁體中文")
            if button == nil || place == nil || note == nil || !inside([button!, place!, note!]) || place!.frame.maxX > button!.frame.minX && !Localizer.shared.isRTL || last == nil || last!.frame.minY < max(button!.frame.maxY, place!.frame.maxY) + 4 { wrong.append(l.code) }
        }
        ok("the words of every language fit under the list", wrong.isEmpty, "\(wrong)")
        Localizer.shared.override = "en"
        try? await Task.sleep(for: .milliseconds(200))
        await press("Türkçe")
        ok("a click on a language turns the words into it", Localizer.shared.code == "tr" && find(L("ins.install")) != nil)
        await press("Özbekça")
        ok("the same window tells where it goes", find("Özbekça")?.chosen == true && things().contains { $0.label.contains("Applications") })
        // There is no app inside this test, so nothing can be installed or quit.
        await press("Örnatiş")
        ok("one click installs; without the app inside it says so and can be tried again", InstallerEngine.payload == nil && find("Qayta uriniş") != nil, things().map(\.label).joined(separator: "|"))
        await press("Qayta uriniş")
        ok("which tries at once and asks nothing again", find("Qayta uriniş") != nil && find("Özbekça") == nil)
        window.orderOut(nil)
    }

    @MainActor static func main() {
        setvbuf(stdout, nil, _IONBF, 0)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Localizer.savesChoice = false
        app.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface" as NSString)
        Task { @MainActor in
            do { try copying() } catch { ok("copying", false, "\(error)") }
            await steps()
            print(failed == 0 ? "ALL OK" : "\(failed) FAILED")
            exit(failed == 0 ? 0 : 1)
        }
        app.run()
    }
}
