import AppKit
import SwiftUI

/// The app's icon in the Dock with what has happened on it. With nothing to tell, the Dock shows the plain icon.
@MainActor
final class DockIcon {
    static let shared = DockIcon()
    private var drawn = DockSign()
    private weak var icon: NSImage?

    /// Follows the model from now on. Costs nothing while nothing changes, and draws at most twice a second.
    func follow(_ model: AppModel) {
        withObservationTracking {
            let icon = AppIcon.shared.image
            show(model.dockSign, on: icon)
        } onChange: {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                DockIcon.shared.follow(model)
            }
        }
    }

    private func show(_ sign: DockSign, on icon: NSImage) {
        guard let tile = NSApp?.dockTile, sign != drawn || (icon !== self.icon && !sign.isEmpty) else { return }
        drawn = sign
        self.icon = icon
        if sign.isEmpty {
            tile.contentView = nil
        } else {
            let view = tile.contentView as? NSImageView ?? NSImageView(frame: NSRect(origin: .zero, size: tile.size))
            view.imageScaling = .scaleProportionallyUpOrDown
            view.image = Self.picture(sign, on: icon)
            tile.contentView = view
        }
        tile.display()
    }

    static func picture(_ sign: DockSign, on icon: NSImage) -> NSImage? {
        let r = ImageRenderer(content: DockFace(icon: icon, sign: sign))
        r.scale = 2
        return r.nsImage
    }
}

/// Drawn for 128 points and still readable at 32.
struct DockFace: View {
    let icon: NSImage
    let sign: DockSign

    var body: some View {
        ZStack {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: 128, height: 128)
            if let p = sign.progress { bar(p).offset(y: 43) }
        }
        .frame(width: 128, height: 128)
        .overlay(alignment: .topTrailing) { if sign.count > 0 { badge } }
    }

    /// Madder red with a thread of gold around it, like an embroidered edge.
    private var badge: some View {
        Text(sign.count > 99 ? "99+" : "\(sign.count)")
            .font(.system(size: sign.count > 99 ? 24 : 31, weight: .heavy, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, sign.count > 9 ? 11 : 0)
            .frame(minWidth: 46, minHeight: 46)
            .background {
                Capsule().fill(LinearGradient(colors: [Color(hex: 0xE8296B), Color(hex: 0xA50A41)], startPoint: .top, endPoint: .bottom))
                    .overlay(Capsule().inset(by: 1.5).strokeBorder(Theme.gold, lineWidth: 3))
                    .shadow(color: .black.opacity(0.45), radius: 3.5, y: 2)
            }
    }

    private func bar(_ part: Double) -> some View {
        Capsule().fill(Color(hex: 0x1B1820).opacity(0.72))
            .overlay(alignment: .leading) { Capsule().fill(Color(hex: 0xE8296B)).frame(width: max(9, 82 * min(max(part, 0), 1))).padding(2.5) }
            .overlay(Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
            .frame(width: 87, height: 14)
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
    }
}
