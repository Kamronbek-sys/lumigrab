import AppKit
import SwiftUI

/// The player in a small window of its own, over all other apps and on every desktop.
@MainActor
final class SmallWindow: NSObject, NSWindowDelegate {
    static let shared = SmallWindow()
    /// Neither the app's window nor this one is open any more.
    var allClosed: () -> Void = {}
    private(set) var panel: NSPanel?
    private var follows = false
    private static let key = "smallWindow.v1"
    /// For the tests: where it opens, away from the screen.
    static var spot: NSPoint?

    /// Opens and closes with `watch.out` from now on, also when the app's own window is closed.
    func follow(_ model: AppModel) {
        guard !follows else { return }
        follows = true
        look(model)
    }

    private func look(_ model: AppModel) {
        withObservationTracking {
            let w = model.watch
            if w.out, w.item != nil { open(model); fit(w.shape) } else { close(w) }
        } onChange: {
            Task { @MainActor in SmallWindow.shared.look(model) }
        }
    }

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }
    private final class Host<V: View>: NSHostingView<V> {
        // The first click already means what is under it.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private func open(_ model: AppModel) {
        guard panel == nil else { return }
        let p = Panel(contentRect: frame(model.watch), styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.animationBehavior = .utilityWindow
        p.title = L("watch.small")
        p.minSize = NSSize(width: 300, height: 169)
        let host = Host(rootView: PlayerBox(mode: .small).environment(model))
        host.sizingOptions = []
        p.contentView = host
        p.delegate = self
        panel = p
        p.orderFrontRegardless()
    }

    private func close(_ w: Watch) {
        guard let p = panel else { return }
        keep()
        panel = nil
        p.delegate = nil
        p.orderOut(nil)
        p.contentView = nil
        if w.item == nil, let home = w.screen.home, !home.isVisible, !home.isMiniaturized { allClosed() }
    }

    /// As it was left, or in the lower corner of the screen the app is on.
    private func frame(_ w: Watch) -> NSRect {
        let all = NSScreen.screens.map(\.visibleFrame), first = (w.screen.home?.screen ?? .main)?.visibleFrame ?? .zero
        if let p = Self.spot { return NSRect(x: p.x, y: p.y, width: 420, height: 236) }
        if DownloadManager.persistenceAvailable, let s = UserDefaults.standard.string(forKey: Self.key) {
            let old = NSRectFromString(s)
            if old.width >= 300, all.contains(where: { $0.intersection(old).width > 150 && $0.intersection(old).height > 100 }) { return old }
        }
        return NSRect(x: first.maxX - 420 - 20, y: first.minY + 20, width: 420, height: 236)
    }

    private func keep() {
        guard DownloadManager.persistenceAvailable, let p = panel else { return }
        UserDefaults.standard.set(NSStringFromRect(p.frame), forKey: Self.key)
    }

    /// As wide and high as the video is: the area stays, and so does the corner it lies in.
    private func fit(_ shape: Double?) {
        guard let p = panel, let shape = shape.map({ min(max($0, 0.5), 2.4) }) else { return }
        p.contentAspectRatio = NSSize(width: shape, height: 1)
        p.minSize = shape >= 1 ? NSSize(width: 300, height: 300 / shape) : NSSize(width: 230, height: 230 / shape)
        let old = p.frame
        guard abs(old.width / old.height - shape) > 0.02 else { return }
        var size = NSSize(width: (old.width * old.height * shape).squareRoot().rounded(), height: 0)
        size.width = max(size.width, p.minSize.width)
        size.height = (size.width / shape).rounded()
        let room = p.screen?.visibleFrame ?? old
        let right = old.midX > room.midX, up = old.midY > room.midY
        p.setFrame(NSRect(x: right ? old.maxX - size.width : old.minX, y: up ? old.maxY - size.height : old.minY, width: size.width, height: size.height), display: true)
    }
}

/// The picture of the small window: it is moved by it, and two clicks lead back into the app.
struct MoveArea: NSViewRepresentable {
    let twice: () -> Void

    final class Handle: NSView {
        var twice: () -> Void = {}
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { twice() } else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> Handle { let v = Handle(); v.twice = twice; return v }
    func updateNSView(_ v: Handle, context: Context) { v.twice = twice }
}
