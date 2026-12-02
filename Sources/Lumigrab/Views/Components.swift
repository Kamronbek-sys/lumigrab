import ImageIO
import SwiftUI

struct HDRBadge: View {
    var text = "HDR"
    var size: CGFloat = 10
    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, size * 0.6)
            .padding(.vertical, size * 0.2)
            .background(LinearGradient(colors: [Color(red: 1, green: 0.62, blue: 0.1), Color(red: 0.98, green: 0.2, blue: 0.45), Color(red: 0.55, green: 0.25, blue: 0.95)],
                                       startPoint: .leading, endPoint: .trailing),
                        in: Capsule())
            .fixedSize()
    }
}

struct Pill: View {
    let text: String
    var systemImage: String? = nil
    var color: Color = .secondary
    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.14), in: Capsule())
        .foregroundStyle(color)
        .fixedSize()
    }
}

/// Video thumbnails decoded at the size they're shown (not 1280×720), kept in a small cache.
@MainActor
final class ThumbnailStore {
    static let shared = ThumbnailStore()
    private let cache = NSCache<NSString, NSImage>()

    init() {
        cache.countLimit = 150
        cache.totalCostLimit = 48 << 20
    }

    func cached(_ url: URL, maxPixel: Int) -> NSImage? {
        cache.object(forKey: "\(maxPixel)|\(url.absoluteString)" as NSString)
    }

    func load(_ url: URL, maxPixel: Int) async -> NSImage? {
        if let hit = cached(url, maxPixel: maxPixel) { return hit }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        let cg = await Task.detached(priority: .utility) { Self.downsample(data, maxPixel: maxPixel) }.value
        guard let cg else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(image, forKey: "\(maxPixel)|\(url.absoluteString)" as NSString, cost: cg.width * cg.height * 4)
        return image
    }

    nonisolated private static func downsample(_ data: Data, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }
}

struct Thumbnail: View {
    let url: URL?
    var cornerRadius: CGFloat = 8
    /// Longest side in pixels to decode (about twice the shown size for Retina).
    var maxPixel = 480
    @State private var image: NSImage?

    var body: some View {
        // The rectangle takes the given frame; the picture fills it and is cut to it (4:3 covers stay inside).
        Rectangle().fill(.quaternary)
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "play.rectangle.fill").font(.title2).foregroundStyle(.tertiary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: url) {
                guard let url else { image = nil; return }
                image = ThumbnailStore.shared.cached(url, maxPixel: maxPixel)
                if image == nil { image = await ThumbnailStore.shared.load(url, maxPixel: maxPixel) }
            }
    }
}

/// Wraps children onto new lines when they don't fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, width: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > maxWidth, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}
