import AppKit
import SwiftUI

/// How long the main thread is kept busy while the app's window is used: every pause longer than a frame can be seen.
/// The window stands outside the screen, nothing is asked from the internet.
///   speed [scroll] [append] [progress] [news] [start]
@main
struct SpeedTest {
    @MainActor static var window: NSWindow!
    @MainActor static let m = AppModel()

    /// The stretches between two rests of the run loop.
    final class Meter {
        private(set) var busy: [Double] = []
        private var since: CFAbsoluteTime?
        private var observer: CFRunLoopObserver?
        func start() {
            busy = []; since = CFAbsoluteTimeGetCurrent()
            observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.afterWaiting.rawValue, true, 10_000_000) { [weak self] _, what in
                guard let self else { return }
                let now = CFAbsoluteTimeGetCurrent()
                if what == .afterWaiting { since = now } else if let s = since { busy.append((now - s) * 1000); since = nil }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
        func stop(_ name: String) {
            if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
            let s = busy.sorted()
            guard !s.isEmpty else { print("\(name): nothing"); return }
            func at(_ p: Double) -> Double { s[min(s.count - 1, Int(Double(s.count) * p))] }
            print(String(format: "%@: busy %.0f ms in all, longest %.1f, 95%% %.1f, longer than 16 ms: %d, longer than 50 ms: %d", name, s.reduce(0, +), s.last!, at(0.95),
                         s.filter { $0 > 16.7 }.count, s.filter { $0 > 50 }.count))
        }
    }

    @MainActor static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }

    @MainActor static func show(_ w: CGFloat = 1240, _ h: CGFloat = 820) async {
        window = Outside(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: MainView().environment(m))
        host.safeAreaRegions = []
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        await wait(1)
    }

    final class Outside: NSWindow { override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r } }

    static let covers: [URL] = (0..<24).map { n in
        let to = FileManager.default.temporaryDirectory.appendingPathComponent("lumigrab-speed-\(n).png")
        if !FileManager.default.fileExists(atPath: to.path) {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 720, pixelsHigh: 404, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            for i in 0..<40 { NSColor(hue: CGFloat((i * 7 + n * 11) % 40) / 40, saturation: 0.6, brightness: 0.8, alpha: 1).setFill(); NSRect(x: i * 18, y: 0, width: 18, height: 404).fill() }
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])!.write(to: to)
        }
        return to
    }

    static func video(_ n: Int, channel c: Int = 0, age: Double? = nil) -> FoundVideo {
        var v = FoundVideo(link: "https://www.youtube.com/watch?v=" + String(format: "s%03dpeed%03d", c, n).padding(toLength: 11, withPad: "x", startingAt: 0))
        v.title = "A video with a name that is as long as names usually are, number \(n) of \(c)"
        v.channel = "Channel \(c)"; v.channelLink = "https://www.youtube.com/channel/UCspeed\(c)"
        v.duration = Double(60 + n); v.cover = covers[(n + c) % covers.count]
        v.date = Date().addingTimeInterval(-(age ?? Double(n)) * 86400)
        return v
    }

    /// The list on the page; the largest thing that scrolls.
    @MainActor static var list: NSScrollView? {
        func all(_ v: NSView) -> [NSScrollView] { (v as? NSScrollView).map { [$0] } ?? v.subviews.flatMap(all) }
        return window.contentView.map(all)?.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    @MainActor static func scroll(_ name: String, _ meter: Meter, by step: CGFloat = 90, times: Int = 200) async {
        guard let list else { print("\(name): no list"); return }
        list.contentView.scroll(to: .zero); list.reflectScrolledClipView(list.contentView)
        await wait(0.5)
        meter.start()
        for _ in 0..<times {
            let c = list.contentView
            // Nobody gets past the end.
            c.scroll(to: NSPoint(x: 0, y: min(c.bounds.minY + step, max((list.documentView?.frame.height ?? 0) - c.bounds.height, 0))))
            list.reflectScrolledClipView(c)
            await wait(0.012)
        }
        meter.stop(name)
    }

    /// A whole window of new cards at once: how long until it can be drawn.
    @MainActor static func jump(_ name: String) async {
        guard let list else { print("\(name): no list"); return }
        list.contentView.scroll(to: .zero); list.reflectScrolledClipView(list.contentView)
        await wait(0.5)
        var all: [Double] = []
        for _ in 0..<16 {
            let c = list.contentView, t = CFAbsoluteTimeGetCurrent()
            c.scroll(to: NSPoint(x: 0, y: c.bounds.minY + c.bounds.height))
            list.reflectScrolledClipView(c)
            window.contentView?.layoutSubtreeIfNeeded()
            CATransaction.flush()
            all.append((CFAbsoluteTimeGetCurrent() - t) * 1000)
            await wait(0.15)
        }
        let s = all.sorted()
        print(String(format: "%@: middle %.1f ms, longest %.1f", name, s[s.count / 2], s.last!))
    }

    /// The engine tells every 0.4 s how far a download is.
    @MainActor static func load(_ name: String, _ all: [DownloadTask], _ meter: Meter) async {
        for t in all.prefix(3) { t.progress = 0 }
        await wait(0.6)
        meter.start()
        for k in 0..<45 {
            let t = all[k % 3]
            t.progress = Double(k) / 45; t.speed = "\(k) MB/s"; t.eta = "\(k)"; t.sizeText = "\(k) MB"; t.appendLog("line \(k)")
            await wait(0.133)
        }
        meter.stop(name)
    }

    @MainActor static func task(_ n: Int) -> DownloadTask {
        let t = DownloadTask(url: video(n).link, title: video(n).title, thumbnail: video(n).cover, summary: "1080p", options: DownloadOptions(), manualSpec: nil, isPlaylist: false, formatKinds: [:])
        t.status = .downloading; t.indeterminate = false
        return t
    }

    @MainActor static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Localizer.savesChoice = false
        Localizer.shared.override = "en"
        Titles.shared.ask = nil
        m.handOver = { _ in true }
        Task { @MainActor in await run() }
        app.run()
    }

    @MainActor static func run() async {
        let wanted = CommandLine.arguments.dropFirst(), meter = Meter()
        func has(_ g: String) -> Bool { wanted.isEmpty || wanted.contains(g) }

        for c in 1...14 {
            var ch = Channel(link: "https://www.youtube.com/channel/UCspeed\(c)", name: "Channel \(c)", picture: covers[c], followers: 1000 * c)
            ch.videos = (1...30).map { video($0, channel: c, age: Double($0) + Double(c) / 20) }
            m.channels.follow(ch)
        }
        if has("news") {
            var n = 0
            let t = CFAbsoluteTimeGetCurrent()
            for _ in 0..<50 { n += m.news.videos.count }
            print(String(format: "news of 14 channels (%d videos): %.2f ms each time", n / 50, (CFAbsoluteTimeGetCurrent() - t) * 20))
        }
        if has("start") {
            meter.start()
            await show()
            meter.stop("the window with the news opens")
        } else { await show() }
        if has("scroll") {
            await scroll("scrolling through the news", meter)
        }
        m.go(.home)
        m.listing = .init(kind: .search("something"), videos: (1...600).map { video($0) })
        await wait(1)
        if has("scroll") {
            await scroll("scrolling through 600 results", meter)
            await scroll("the same, fast", meter, by: 900, times: 24)
        }
        if has("jump") { await jump("a whole window of other cards") }
        if has("parts") {
            // What one card asks for.
            let all = m.listing?.videos ?? []
            func time(_ name: String, _ f: (FoundVideo) -> Void) {
                let t = CFAbsoluteTimeGetCurrent()
                for v in all { f(v) }
                print(String(format: "%@: %.1f µs for one card", name, (CFAbsoluteTimeGetCurrent() - t) * 1e6 / Double(max(all.count, 1))))
            }
            time("saved") { _ = m.saved($0) }
            time("job") { _ = m.downloads.job($0.key) }
            time("picked") { _ = m.isPicked($0) }
            time("makers") { _ = MakerNames.lines(Makers.shared.of($0)) }
            time("ago") { _ = $0.date.map(Fmt.ago) }
            time("duration") { _ = Fmt.duration($0.duration) }
            time("place") { _ = Watch.Item.video($0).place }
            time("seen") { _ = m.seen(Watch.Item.video($0).place) }
            time("name") { _ = $0.name }
            time("near") { Titles.shared.want(near: $0, in: all) }
        }
        if has("append") {
            meter.start()
            for k in 0..<10 { m.listing?.videos += (1...24).map { video(1000 + k * 24 + $0) }; await wait(0.15) }
            meter.stop("10 pages more at the end of 600")
        }
        if has("progress") {
            let all = (1...3).map { task($0) } + (900...1000).map { n in let t = task(n); t.status = .done; return t }
            m.downloads.tasks = all
            if let c = list?.contentView { c.scroll(to: .zero) }
            await wait(1)
            await load("3 downloads for 6 s, results on the page", all, meter)
            m.go(.downloads)
            await wait(1)
            await load("the same on the page of downloads", all, meter)
            m.go(.settings)
            await wait(1)
            await load("the same on the page of settings", all, meter)
            m.downloads.tasks = []
        }
        if has("pages") {
            for round in 1...2 {
                for (name, place) in [("library", AppModel.Place.library), ("settings", .settings), ("downloads", .downloads), ("channel", .channel("https://www.youtube.com/channel/UCspeed3")), ("home", .home)] {
                    meter.start()
                    m.go(place)
                    await wait(0.5)
                    meter.stop("page \(round) \(name)")
                }
            }
        }
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        print("largest memory: \(u.ru_maxrss >> 20) MB, processor time: \(u.ru_utime.tv_sec + u.ru_stime.tv_sec) s")
        exit(0)
    }
}
