// Renders feature screenshots for release pages offscreen (no screen access needed): real videos are
// analysed by the app; the queue shows downloads in different stages.
// Usage: scripts/showcase.sh <out-dir> [language, default ru] [few|about|pages [rest] [free]]
// With "pages" every page of the app is shown once. $SHOW_FOLDER holds files that the app has downloaded before: they are
// the finished ones and the library; three more start downloading there. "rest" leaves out the first page and the player;
// "free" shows only videos by NASA and Blender Studio and starts one download.
// With "few" YouTube is asked only twice (one search, one video): five pictures, and nothing in them is made up.
import AppKit
import SwiftUI

@main
struct Showcase {
    /// A window that stays beside every screen; an ordinary one is brought back by the system.
    final class Outside: NSWindow { override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r } }

    static let hdrURL = "https://www.youtube.com/watch?v=FcEVbVrNIyg"       // 4K60 HDR10
    static let dolbyURL = "https://www.youtube.com/watch?v=7PvIPoPy34s"     // 8K60 HDR
    static let dubbedURL = "https://www.youtube.com/watch?v=0e3GPea1Tyg"    // many audio languages
    static let talkURL = "https://www.youtube.com/watch?v=arj7oStGLkU"      // subtitles
    static let musicURL = "https://www.youtube.com/watch?v=kXYiU_JCYtU"     // music video
    static let natureURL = "https://www.youtube.com/watch?v=DUxafByOGSY"    // 8K60 HDR

    @MainActor
    static func render<V: View>(_ view: V, size: CGSize, to path: String, dark: Bool) async {
        let host = NSHostingView(rootView: view.environment(AppModel.shared).environment(\.locale, Localizer.shared.locale))
        host.safeAreaRegions = []
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let win = Outside(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.appearance = host.appearance
        win.contentView = host
        win.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        win.orderFrontRegardless()
        for _ in 0..<14 {
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        win.orderOut(nil)
        print("saved \(path)")
    }

    @MainActor
    static func analyze(_ url: String) async -> VideoInfo {
        let m = AppModel.shared
        m.clearInfo()
        m.open(url)
        while m.isAnalyzing { try? await Task.sleep(nanoseconds: 200_000_000) }
        guard let info = m.currentInfo else { print("analysis failed: \(url)"); exit(1) }
        print("analysed \(info.title)")
        return info
    }

    /// The other analysed videos stand beside the one that is shown.
    @MainActor static var others: [FoundVideo] = []

    /// Shows an already analysed video, as if its link had just been analysed.
    @MainActor
    static func show(_ info: VideoInfo, _ url: String) {
        let m = AppModel.shared
        let v = FoundVideo(info: info, link: url)
        m.go(.home)
        m.urlText = url
        m.subject = v
        m.listing = .init(kind: .link, videos: [v], others: others.filter { $0.key != v.key })
        m.info = info
        m.analyzedURL = m.targetURL
    }

    @MainActor
    static func task(_ info: VideoInfo, _ url: String, _ o: DownloadOptions, manual: String = "") -> DownloadTask {
        let s = FormatPredictor.summary(info: info, o: o, manual: manual, includeFolder: false)
        return DownloadTask(url: url, title: info.title, thumbnail: info.thumbnail, summary: s.title + " · " + s.detail,
                            options: o, manualSpec: manual.isEmpty ? nil : manual, isPlaylist: false, formatKinds: [:])
    }

    /// Best video stream + the audio stream in `lang` (for dubbed videos).
    static func dubSpec(_ info: VideoInfo, lang: String) -> String {
        let video = info.formats.filter { $0.vcodec != nil && $0.vcodec != "none" && ($0.acodec == nil || $0.acodec == "none") }
            .filter { ($0.height ?? 0) <= 1080 && ($0.filesize ?? $0.filesizeApprox) != nil }
            .max { (($0.height ?? 0), ($0.tbr ?? 0)) < (($1.height ?? 0), ($1.tbr ?? 0)) }
        let audio = info.formats.filter { ($0.vcodec == nil || $0.vcodec == "none") && $0.acodec != nil && $0.acodec != "none" }
            .filter { ($0.language ?? "").hasPrefix(lang) && ($0.filesize ?? $0.filesizeApprox) != nil }
            .max { ($0.abr ?? $0.tbr ?? 0) < ($1.abr ?? $1.tbr ?? 0) }
        return [video?.id, audio?.id].compactMap { $0 }.joined(separator: "+")
    }

    /// The size the app predicted for a download ("≈ 280 MB" at the end of its summary).
    static func predictedSize(_ t: DownloadTask) -> String {
        t.summary.components(separatedBy: "≈ ").last ?? ""
    }

    /// A picture with the window's own buttons.
    @MainActor
    static func shot<V: View>(_ view: V, size: CGSize?, sheet: Bool = false, to path: String) async {
        let host = NSHostingView(rootView: view.environment(AppModel.shared).environment(\.locale, Localizer.shared.locale))
        host.safeAreaRegions = []
        let size = size ?? host.fittingSize
        let win = Outside(contentRect: NSRect(origin: .zero, size: size), styleMask: sheet ? [.borderless] : [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.appearance = NSAppearance(named: .darkAqua)
        win.contentView = host
        win.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        win.orderFrontRegardless()
        for _ in 0..<20 { host.layoutSubtreeIfNeeded(); try? await Task.sleep(nanoseconds: 300_000_000) }
        let whole = host.superview ?? host
        let rep = whole.bitmapImageRepForCachingDisplay(in: whole.bounds)!
        whole.cacheDisplay(in: whole.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        win.orderOut(nil)
        print("saved \(path) \(rep.pixelsWide)×\(rep.pixelsHigh)")
    }

    @MainActor
    static func few(_ out: String) async {
        let m = AppModel.shared, size = CGSize(width: 1440, height: 860)
        m.go(.home)
        m.urlText = "4K HDR nature"; m.find()
        for _ in 0..<60 { if !m.isSearching, (m.listing?.videos.count ?? 0) > 11 { break }; try? await Task.sleep(nanoseconds: 250_000_000) }
        guard m.listing?.videos.isEmpty == false else { print("nothing found: \(m.analyzeError ?? "-")"); exit(1) }
        await shot(MainView(), size: size, to: "\(out)/1-search.png")
        _ = await analyze(hdrURL)
        m.tab = .custom; m.options = DownloadOptions()
        // The other videos of its channel, which the app brings by itself.
        for _ in 0..<60 where (m.listing?.videos.count ?? 0) < 8 { try? await Task.sleep(nanoseconds: 250_000_000) }
        print("beside it: \(m.listing?.videos.count ?? 0)")
        await shot(MainView(), size: size, to: "\(out)/2-video.png")
        await shot(FormatsSheet(), size: CGSize(width: 880, height: 600), sheet: true, to: "\(out)/3-formats.png")
        m.go(.settings)
        await shot(MainView(), size: size, to: "\(out)/4-settings.png")
        await shot(AboutView(), size: nil, to: "\(out)/5-about.png")
        exit(0)
    }

    /// One picture of each page. Nothing is made up: the videos are played and downloaded here.
    @MainActor
    static func pages(_ out: String) async {
        guard let folder = ProcessInfo.processInfo.environment["SHOW_FOLDER"] else { print("SHOW_FOLDER is missing"); exit(1) }
        let m = AppModel.shared, size = CGSize(width: 1440, height: 860)
        let spring = "https://www.youtube.com/watch?v=WhWc3b3KhnY", nature = "https://www.youtube.com/watch?v=LXb3EKWsInQ"
        func wait(_ seconds: Double, _ done: () -> Bool) async { for _ in 0..<Int(seconds * 5) where !done() { try? await Task.sleep(for: .milliseconds(200)) } }
        m.options.outputPath = folder
        // For pages that anybody may copy: only NASA and Blender Studio, whose videos are free to show, and one download instead of three.
        let free = CommandLine.arguments.contains("free")

        // Found the way the user finds them: the app keeps the lasting address of a channel, not its @name.
        for link in ["https://www.youtube.com/@BlenderStudio", "https://www.youtube.com/@NASA", "https://www.youtube.com/channel/UCYq-iAOSZBvoUxvfzwKIZWA"].prefix(free ? 2 : 3) {
            do { for c in try await m.picker.find(link).prefix(1) { m.channels.follow(c) } } catch { print("no channel \(link): \(error)") }
        }
        await m.refreshChannels(olderThan: 0)
        let news = m.news.videos
        print("news: \(news.count), " + m.channels.all.map { "\($0.name) \($0.videos.count)" }.joined(separator: ", "))
        if !CommandLine.arguments.contains("rest") {
        // 1. The first page with what is new in three channels.
        m.go(.home)
        await shot(MainView(), size: size, to: "\(out)/1-home.png")

        // 2. A video that is being watched, with the real picture of that moment.
        let film = await analyze(spring), filmVideo = FoundVideo(info: film, link: spring), w = m.watch
        w.habits = .init(); w.habits.muted = true
        m.watch(filmVideo, in: [filmVideo] + news.filter { $0.key != filmVideo.key })
        await wait(40) { w.phase == .ready && w.time > 0.5 }
        print("plays: \(w.phase) \(w.time)")
        for t in [72.0] {
            w.jump(to: t); w.play()
            await wait(25) { w.time > t + 7 }
            w.pause()
            guard let picture = await w.still() else { print("no picture at \(t)"); continue }
            print("picture \(picture.width)×\(picture.height)")
            w.habits.muted = false   // it stands still, so nothing is heard
            w.screen.still = NSImage(cgImage: picture, size: .zero)
            await shot(MainView(), size: size, to: "\(out)/2-watch.png")
            w.screen.still = nil
            w.habits.muted = true
        }
        w.close()

        }

        // 3. Downloads: two run, one waits, and behind them what is done.
        func files() -> [(path: String, key: String?)] {
            ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { ["mkv", "mp4", "mp3", "webm"].contains(($0 as NSString).pathExtension) }.map { (path: folder + "/" + $0, key: nil) }
        }
        guard let ffprobe = m.tools.ffprobe else { print("no ffprobe"); exit(1) }
        let saved = files().compactMap { SavedFile(path: $0.path, key: nil) }.sorted { $0.date > $1.date }, natureKey = "youtube LXb3EKWsInQ"
        var done: [DownloadTask] = []
        for f in saved {
            guard let link = f.link, let media = await MediaInspector.inspect(f.url, ffprobe: ffprobe) else { continue }
            let t = DownloadTask(url: link, title: f.title, thumbnail: f.cover, summary: f.quality ?? "", options: DownloadOptions(), manualSpec: nil, isPlaylist: false, formatKinds: [:])
            t.status = .done; t.progress = 1; t.sizeText = Fmt.bytes(f.size); t.outputFiles = [f.url]; t.media = [media]
            done.append(t)
        }
        var seen: Set<String> = [natureKey]
        m.downloads.tasks = zip(saved.filter { $0.link != nil }, done).filter { f, _ in seen.insert(f.key ?? f.path).inserted && !(f.quality ?? "").hasPrefix("144p") }.map(\.1)
        m.downloads.speedLimit = 9_000_000; m.downloads.maxConcurrent = 2
        var costa = FoundVideo(link: nature); costa.title = "COSTA RICA IN 4K 60fps HDR (ULTRA HD)"
        costa.cover = URL(string: "https://i.ytimg.com/vi/LXb3EKWsInQ/hq720.jpg")
        let fresh = news.filter { v in v.key != costa.key && !saved.contains { $0.key == v.historyKey } }
        for v in free ? Array(fresh.prefix(1)) : [costa] + fresh.prefix(2) { m.quick(v, to: .computer) }
        await wait(120) { m.downloads.tasks.filter { $0.status == .downloading && $0.progress > 0.15 && !$0.speed.isEmpty }.count > (free ? 0 : 1) }
        m.go(.downloads)
        await shot(MainView(), size: size, to: "\(out)/3-downloads.png")
        for t in m.downloads.tasks where !t.isFinished { m.downloads.cancel(t) }
        try? await Task.sleep(for: .seconds(3))

        // 4. The library.
        m.library.reload(files())
        m.go(.library)
        await shot(MainView(), size: size, to: "\(out)/4-library.png")
        print("library: \(m.library.files.count)")

        // 5. What is inside a file.
        if let t = done.first(where: { $0.media.contains { $0.video?.hdr != nil } }) ?? done.first { await shot(MediaSheet(task: t), size: CGSize(width: 620, height: 520), sheet: true, to: "\(out)/5-info.png") }
        // 6. The settings, with the folder that the app has at first.
        m.options.outputPath = DownloadOptions().outputPath
        m.go(.settings)
        await shot(MainView(), size: size, to: "\(out)/6-settings.png")
        m.downloads.tasks = []
        exit(0)
    }

    @MainActor
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        Localizer.savesChoice = false   // never touch a saved language
        let out = CommandLine.arguments[1]
        Localizer.shared.override = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "ru"
        let m = AppModel.shared
        m.options = DownloadOptions()
        await m.refreshTools()
        if CommandLine.arguments.contains("about") { await shot(AboutView(), size: nil, to: "\(out)/5-about.png"); exit(0) }
        if CommandLine.arguments.contains("few") { await few(out) }
        if CommandLine.arguments.contains("pages") { await pages(out) }

        // Real videos.
        let talk = await analyze(talkURL)
        let music = await analyze(musicURL)
        let nature = await analyze(natureURL)
        let dolby = await analyze(dolbyURL)
        let dubbed = await analyze(dubbedURL)
        let hdr = await analyze(hdrURL)

        others = [(hdr, hdrURL), (dolby, dolbyURL), (nature, natureURL), (dubbed, dubbedURL), (talk, talkURL), (music, musicURL)].map { FoundVideo(info: $0, link: $1) }

        // The queue: six downloads in different stages.
        var o = DownloadOptions()
        o.hdrConversion = .none
        let tHDR = task(hdr, hdrURL, o)
        tHDR.status = .downloading; tHDR.indeterminate = false; tHDR.progress = 0.58
        tHDR.stage = L("st.video"); tHDR.sizeText = predictedSize(tHDR); tHDR.speed = "24.6 MB/s"; tHDR.eta = "0:31"

        var oDub = DownloadOptions(); oDub.mode = .manual; oDub.container = .mp4
        let spec = dubSpec(dubbed, lang: "ru")
        let tDub = task(dubbed, dubbedURL, oDub, manual: spec)
        tDub.status = .downloading; tDub.indeterminate = false; tDub.progress = 0.34
        tDub.stage = L("st.audioStream"); tDub.sizeText = predictedSize(tDub); tDub.speed = "17.9 MB/s"; tDub.eta = "0:22"

        var oApple = DownloadOptions(); oApple.hdrConversion = .appleHDR
        let tApple = task(dolby, dolbyURL, oApple)
        tApple.status = .converting; tApple.indeterminate = false; tApple.progress = 0.64
        tApple.stage = L("st.toApple"); tApple.speed = L("st.speed", "2.4x"); tApple.eta = "1:12"

        var oSubs = DownloadOptions(); oSubs.subtitles = true; oSubs.subtitleLangs = "ru"; oSubs.quality = .p1080
        let tTalk = task(talk, talkURL, oSubs)
        tTalk.status = .waiting; tTalk.indeterminate = false; tTalk.progress = 0.47; tTalk.stage = L("st.waitNet")
        tTalk.retryAt = Date().addingTimeInterval(25); tTalk.note = L("n.resumed", "96 MB")

        let tNature = task(nature, natureURL, o)
        tNature.status = .done; tNature.progress = 1; tNature.sizeText = "3,7 GB"; tNature.hdrVerified = "HDR10"
        tNature.outputFiles = [URL(fileURLWithPath: "/tmp/nature.mkv")]
        tNature.media = [FileMedia(
            path: "/Users/me/Downloads/\(nature.title) [\(nature.id)] [4320p60 HDR10 AV1].mkv", duration: nature.duration ?? 602,
            size: 3_700_000_000, container: "MKV (Matroska)",
            video: .init(codec: "av1", profile: "Main", width: 7680, height: 4320, fps: 59.94, bitDepth: 10,
                         transfer: "smpte2084", primaries: "bt2020", hdr: "HDR10", mastering: true,
                         maxCLL: 1000, maxFALL: 400, masterNits: 1000, bitrate: 49_000),
            audio: [.init(codec: "opus", profile: nil, channels: 2, layout: "stereo", sampleRate: 48000,
                          bitrate: 130, language: "eng", title: nil, atmos: false)],
            subtitles: 0)]

        var oMP3 = DownloadOptions(); oMP3.mode = .audioOnly; oMP3.audioFormat = .mp3; oMP3.audioQuality = .k320
        let tMusic = task(music, musicURL, oMP3)
        tMusic.status = .done; tMusic.progress = 1; tMusic.sizeText = "7,4 MB"
        tMusic.outputFiles = [URL(fileURLWithPath: "/tmp/numb.mp3")]

        m.downloads.tasks = [tHDR, tDub, tApple, tTalk, tNature, tMusic]

        let size = CGSize(width: 1600, height: 900)
        // 1. An HDR video with its devices, others beside it.
        m.tab = .fast; m.last = .computer
        show(hdr, hdrURL)
        await render(MainView(), size: size, to: "\(out)/01-one-click.png", dark: true)

        // 2. Six downloads in the queue.
        m.go(.downloads)
        await render(MainView(), size: size, to: "\(out)/02-queue.png", dark: false)

        // 3. Dubbed video: every audio language in the format table.
        show(dubbed, dubbedURL)
        await render(FormatsSheet(), size: CGSize(width: 880, height: 600), to: "\(out)/03-multilang-formats.png", dark: false)

        // 4. What is inside a finished file: HDR10 metadata, languages.
        await render(MediaSheet(task: tNature), size: CGSize(width: 640, height: 420), to: "\(out)/04-file-info.png", dark: true)

        // 5. Subtitles as a separate track.
        m.tab = .custom
        show(talk, talkURL)
        m.options = DownloadOptions(); m.options.subtitles = true; m.options.subtitleLangs = "ru"
        await render(MainView(), size: size, to: "\(out)/05-subtitles.png", dark: false)

        // 6. Audio only: MP3 320 kbit/s.
        show(music, musicURL)
        m.options = DownloadOptions(); m.options.mode = .audioOnly; m.options.audioFormat = .mp3; m.options.audioQuality = .k320
        await render(MainView(), size: size, to: "\(out)/06-audio-mp3.png", dark: true)

        // 7. Converter: HDR → Apple HDR in MOV / HEVC.
        show(hdr, hdrURL)
        m.options = DownloadOptions(); m.options.reencode = true; m.options.outContainer = .mov
        m.options.outVideo = .hevc; m.options.outAudio = .aac
        await render(MainView(), size: size, to: "\(out)/07-converter.png", dark: false)

        m.tab = .fast
        m.downloads.tasks = []
        exit(0)
    }
}
