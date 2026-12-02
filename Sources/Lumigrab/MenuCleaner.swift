import AppKit

/// Keeps the menu bar to the app menu (About, Quit) and the app's own "Download" menu.
/// macOS adds Edit, Window, Help, Services and Hide items by itself; they are removed here,
/// and the usual editing shortcuts keep working through a key monitor.
@MainActor
enum MenuCleaner {
    private static var installed = false
    private static var cleaning = false

    /// Call before the app finishes launching: stops AppKit from adding its automatic items.
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            "NSDisabledDictationMenuItem": true,
            "NSDisabledCharacterPaletteMenuItem": true,
            "NSFullScreenMenuItemEverywhere": false,
        ])
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    static func install() {
        guard !installed else { return }
        installed = true
        clean()
        // SwiftUI and AppKit may rebuild parts of the menu later.
        for name in [NSMenu.didAddItemNotification, NSApplication.didBecomeActiveNotification,
                     NSWindow.didBecomeKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { scheduleClean() }
            }
        }
        installShortcuts()
    }

    private static var pending = false
    private static func scheduleClean() {
        guard !pending, !cleaning else { return }
        pending = true
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                pending = false
                clean()
            }
        }
    }

    static func clean() {
        guard let main = NSApp.mainMenu, !cleaning else { return }
        cleaning = true
        defer { cleaning = false }

        // Keep the app menu (first) and the app's own "Download" menu; everything else
        // (Edit with AutoFill, Window, Help, View…) is added by the system and goes.
        let ours = L("menu.download")
        for item in main.items.dropFirst().reversed() where (item.submenu?.title ?? item.title) != ours {
            main.removeItem(item)
        }

        if let appMenu = main.items.first?.submenu {
            let hideActions: Set<String> = ["hide:", "hideOtherApplications:", "unhideAllApplications:"]
            for item in appMenu.items.reversed() {
                let action = item.action.map(NSStringFromSelector) ?? ""
                if hideActions.contains(action) || (item.submenu != nil && item.submenu === NSApp.servicesMenu) {
                    appMenu.removeItem(item)
                }
            }
            tidySeparators(appMenu)
        }
    }

    /// No separators at the ends or next to each other.
    private static func tidySeparators(_ menu: NSMenu) {
        var previousWasSeparator = true
        for item in menu.items {
            if item.isSeparatorItem {
                if previousWasSeparator { menu.removeItem(item) } else { previousWasSeparator = true }
            } else {
                previousWasSeparator = false
            }
        }
        while let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
    }

    /// ⌘X ⌘C ⌘V ⌘A ⌘Z ⇧⌘Z for text fields, ⌘W to close and ⌘M to minimize — without the Edit and Window menus.
    private static func installShortcuts() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option),
                  let key = event.charactersIgnoringModifiers?.lowercased() else { return event }
            let shift = flags.contains(.shift)
            var action: Selector?
            switch key {
            case "x" where !shift: action = #selector(NSText.cut(_:))
            case "c" where !shift: action = #selector(NSText.copy(_:))
            case "v" where !shift: action = #selector(NSText.paste(_:))   // ⇧⌘V stays "paste link and analyze"
            case "a" where !shift: action = #selector(NSText.selectAll(_:))
            case "z": action = shift ? Selector(("redo:")) : Selector(("undo:"))
            case "w" where !shift:
                if let w = NSApp.keyWindow { w.performClose(nil); return nil }
            case "m" where !shift:
                if let w = NSApp.keyWindow { w.miniaturize(nil); return nil }
            default: break
            }
            if let action, NSApp.sendAction(action, to: nil, from: nil) { return nil }
            return event
        }
    }

}
