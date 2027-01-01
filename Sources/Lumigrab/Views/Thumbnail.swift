import AppKit
import ImageIO
import SwiftUI

/// How fast the internet is, learned from the pictures that come. The app does less at once on a poor connection, and everything on a good one.
@MainActor final class Pace {
    static let shared = Pace()
    /// Bytes in a second; nil: nothing is known yet.
    private(set) var rate: Double?
    private var active = 0, bytes = 0, since = Date()

    /// Below 2 Mbit/s. As long as nothing is known, it is better to be careful.
    var isSlow: Bool { rate.map { $0 < 250_000 } ?? true }

    func began() {
        if active == 0 { since = Date(); bytes = 0 }
        active += 1
    }

    func ended(_ n: Int) {
        active -= 1
        bytes += n
        let time = Date().timeIntervalSince(since)
        // A single small picture tells how far away the site is, not how much comes through.
        guard bytes > 60_000, time > 0.02, active == 0 || time > 1 else { return }
        learn(Double(bytes) / time)
        since = Date(); bytes = 0
    }

    func learn(_ now: Double) { rate = rate.map { $0 * 0.4 + now * 0.6 } ?? now }
    func forget() { rate = nil }
}

/// The pictures on the cards. Each is fetched once and stays on the disk; what has left the screen isn't waited for any more.
@MainActor final class ThumbnailStore {
    static let shared = ThumbnailStore()
    private let cache = NSCache<NSString, NSImage>()

    init() {
        cache.countLimit = 200
        cache.totalCostLimit = 64 << 20
    }

    private func key(_ url: URL, _ maxPixel: Int) -> NSString { "\(maxPixel)|\(url.absoluteString)" as NSString }
    func cached(_ url: URL, maxPixel: Int) -> NSImage? { cache.object(forKey: key(url, maxPixel)) }

    // MARK: One after another

    /// A picture that is on its way, and how many cards wait for it.
    private final class Load { var task: Task<NSImage?, Never>!; var waiting = 0 }
    private var loads: [NSString: Load] = [:]
    private var running = 0
    private var line: [(id: UUID, first: Bool, go: CheckedContinuation<Bool, Never>)] = []

    /// On a poor connection four whole pictures are better than twelve halves.
    private var most: Int { Pace.shared.isSlow ? 4 : 12 }

    /// Waits for its turn; false: nobody wants the picture any more.
    private func turn(first: Bool) async -> Bool {
        if running < most { running += 1; return true }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { go in
                if Task.isCancelled { go.resume(returning: false) } else { line.append((id, first, go)) }
            }
        } onCancel: {
            Task { @MainActor in
                if let i = self.line.firstIndex(where: { $0.id == id }) { self.line.remove(at: i).go.resume(returning: false) }
            }
        }
    }

    private func done() {
        running -= 1
        while running < most, !line.isEmpty {
            // The small ones come before the sharp ones.
            let i = line.firstIndex(where: \.first) ?? 0
            running += 1
            line.remove(at: i).go.resume(returning: true)
        }
    }

    private final class Way: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private(set) var wasKept = false
        func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) { wasKept = metrics.transactionMetrics.last?.resourceFetchType == .localCache }
    }

    /// `first`: something to look at until the sharp one comes.
    func load(_ url: URL, maxPixel: Int, first: Bool = false) async -> NSImage? {
        if let hit = cached(url, maxPixel: maxPixel) { return hit }
        let key = key(url, maxPixel)
        let load = loads[key] ?? Load()
        if load.task == nil {
            loads[key] = load
            load.task = Task {
                let image = await fetch(Self.fitting(url, maxPixel), maxPixel, first)
                if let image { cache.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height) * 4) }
                if loads[key] === load { loads[key] = nil }
                return image
            }
        }
        load.waiting += 1
        return await withTaskCancellationHandler { await load.task.value } onCancel: {
            Task { @MainActor in
                load.waiting -= 1
                if load.waiting == 0 { load.task.cancel(); if self.loads[key] === load { self.loads[key] = nil } }
            }
        }
    }

    private func fetch(_ url: URL, _ maxPixel: Int, _ first: Bool) async -> NSImage? {
        guard await turn(first: first) else { return nil }
        defer { done() }
        var data = Data(), got = 0
        Pace.shared.began()
        defer { Pace.shared.ended(got) }
        // Lost on the way: once more, a little later.
        for pause in [0.0, 1.5] {
            if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }
            if Task.isCancelled { return nil }
            let way = Way()
            guard var (d, answer) = try? await Pictures.session.data(from: url, delegate: way) else { continue }
            // What lay on the disk says nothing about the internet.
            if !way.wasKept { got += d.count }
            // Not every video has the large cover; the small one without black bars is always there.
            if (answer as? HTTPURLResponse)?.statusCode == 404, let other = Self.small(url), other != url, let (e, a) = try? await Pictures.session.data(from: other) { (d, answer) = (e, a); got += e.count }
            data = d
            break
        }
        guard !data.isEmpty, !Task.isCancelled else { return nil }
        let bytes = data
        let cg = await Task.detached(priority: .userInitiated) { Self.downsample(bytes, maxPixel: maxPixel) }.value
        return cg.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
    }

    /// The small cover of a YouTube video, 320 points wide: 12 KB instead of 73.
    nonisolated static func small(_ url: URL) -> URL? {
        guard url.host == "i.ytimg.com", url.pathComponents.count > 3, url.pathComponents[1] == "vi" else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(url.pathComponents[2])/mqdefault.jpg")
    }

    /// The address of a picture no larger than it is shown: a channel's sign of 24 points would otherwise come with 900.
    nonisolated static func fitting(_ url: URL, _ maxPixel: Int) -> URL {
        if maxPixel <= 320, ["hq720.jpg", "maxresdefault.jpg", "hqdefault.jpg", "sddefault.jpg"].contains(url.lastPathComponent), let small = small(url) { return small }
        if maxPixel <= 176, let host = url.host, host.hasPrefix("yt3."), let r = url.absoluteString.range(of: "=s[0-9]{3,4}-", options: .regularExpression) {
            return URL(string: url.absoluteString.replacingCharacters(in: r, with: "=s176-")) ?? url
        }
        return url
    }

    private var sheets: [URL: Task<CGImage?, Never>] = [:]

    /// One of the many little pictures on a sheet; the sheet itself is fetched once.
    func piece(_ f: FilmStrip.Frame, of strip: FilmStrip) async -> NSImage? {
        let key = "\(f.sheet.absoluteString)#\(f.id)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        if sheets.count > 8 { sheets = [:] }
        let load = sheets[f.sheet] ?? Task.detached(priority: .utility) {
            guard let (data, _) = try? await Pictures.session.data(from: f.sheet), let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(src, 0, nil)
        }
        sheets[f.sheet] = load
        guard let sheet = await load.value else { return nil }
        // The last sheet of a video may have fewer rows; its little pictures are as large as the others.
        let w = sheet.width / strip.columns, h = strip.height > 0 ? strip.height : sheet.height / strip.rows
        guard let cut = sheet.cropping(to: CGRect(x: f.column * w, y: min(f.row * h, max(sheet.height - h, 0)), width: w, height: h)) else { return nil }
        let image = NSImage(cgImage: cut, size: NSSize(width: w, height: h))
        cache.setObject(image, forKey: key, cost: w * h * 4)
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
    /// Nothing at all until the picture is there.
    var blank = false
    /// What has been fetched, and for which address: a card may get another video.
    @State private var got: (url: URL, image: NSImage)?

    var body: some View {
        // One that has been on the screen is there from the first moment.
        let image = url.flatMap { u in got.flatMap { $0.url == u ? $0.image : nil } ?? ThumbnailStore.shared.cached(u, maxPixel: maxPixel) }
        // The rectangle takes the given frame; the picture fills it and is cut to it (4:3 covers stay inside).
        Rectangle().fill(blank ? AnyShapeStyle(.clear) : AnyShapeStyle(Theme.raised))
            .overlay {
                if let image {
                    // What is cut off isn't seen, but would still take clicks beside the picture.
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).allowsHitTesting(false)
                } else if !blank {
                    Image(systemName: "play.rectangle.fill").font(.title2).foregroundStyle(.tertiary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: url) {
                guard let url, got?.url != url else { return }
                let store = ThumbnailStore.shared
                if let hit = store.cached(url, maxPixel: maxPixel) { got = (url, hit); return }
                // On a poor connection the small one comes first, and the sharp one takes its place.
                if Pace.shared.isSlow, maxPixel > 320, let small = ThumbnailStore.small(url), let first = await store.load(small, maxPixel: 320, first: true), !Task.isCancelled { got = (url, first) }
                if let sharp = await store.load(url, maxPixel: maxPixel), !Task.isCancelled { got = (url, sharp) }
            }
    }
}
