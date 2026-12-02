// Renders feature screenshots for release pages offscreen (no screen access needed): real videos are
// analysed by the app; the queue shows downloads in different stages.
// Usage: scripts/showcase.sh <out-dir> [language, default ru]
import AppKit
import SwiftUI

@main
struct Showcase {
    static let hdrURL = "https://www.youtube.com/watch?v=FcEVbVrNIyg"       // 4K60 HDR10
    static let dolbyURL = "https://www.youtube.com/watch?v=7PvIPoPy34s"     // 8K60 HDR
    static let dubbedURL = "https://www.youtube.com/watch?v=0e3GPea1Tyg"    // many audio languages
    static let talkURL = "https://www.youtube.com/watch?v=arj7oStGLkU"      // subtitles
    static let musicURL = "https://www.youtube.com/watch?v=kXYiU_JCYtU"     // music video
    static let natureURL = "https://www.youtube.com/watch?v=DUxafByOGSY"    // 8K60 HDR

    @MainActor
    static func render<V: View>(_ view: V, size: CGSize, to path: String, dark: Bool,
                                steps: [(at: Int, run: (NSWindow) -> Void)] = []) async {
        let host = NSHostingView(rootView: view.environment(AppModel.shared))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable],
                           backing: .buffered, defer: false)
        win.appearance = host.appearance
        win.contentView = host
        win.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        win.orderFrontRegardless()
        for i in 0..<14 {
            host.layoutSubtreeIfNeeded()
            for step in steps where step.at == i { step.run(win) }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        win.orderOut(nil)
        print("saved \(path)")
    }

    /// A click at a point given in window points from the top-left corner.
    @MainActor
    static func click(_ win: NSWindow, _ x: CGFloat, _ y: CGFloat) {
        let loc = NSPoint(x: x, y: win.contentLayoutRect.height - y)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: loc, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                win.sendEvent(e)
            }
        }
    }

    /// Scrolls the settings column (the tallest scroll view on the left) down by `dy` points.
    @MainActor
    static func scrollLeft(_ win: NSWindow, _ dy: CGFloat) {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        let candidates = all(win.contentView!).compactMap { $0 as? NSScrollView }
            .filter { $0.convert($0.bounds, to: nil).minX < 300 && $0.bounds.height > 300 }
        guard let sv = candidates.max(by: { $0.bounds.height < $1.bounds.height }), let doc = sv.documentView else {
            print("no scroll view"); return
        }
        let clip = sv.contentView
        let maxY = max(0, doc.frame.height - clip.bounds.height)
        var p = clip.bounds.origin
        p.y = doc.isFlipped ? min(maxY, p.y + dy) : max(0, p.y - dy)
        clip.scroll(to: p)
        sv.reflectScrolledClipView(clip)
    }

    @MainActor
    static func analyze(_ url: String) async -> VideoInfo {
        let m = AppModel.shared
        m.urlText = url
        m.analyze()
        while m.isAnalyzing { try? await Task.sleep(nanoseconds: 200_000_000) }
        guard let info = m.currentInfo else { print("analysis failed: \(url)"); exit(1) }
        return info
    }

    /// Shows an already analysed video, as if its link had just been analysed.
    @MainActor
    static func show(_ info: VideoInfo, _ url: String) {
        let m = AppModel.shared
        m.urlText = url
        m.info = info
        m.analyzedURL = m.normalizedURL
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

    @MainActor
    static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        Localizer.savesChoice = false   // never touch a saved language
        let out = CommandLine.arguments[1]
        Localizer.shared.override = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "ru"
        let m = AppModel.shared
        m.options = DownloadOptions()
        await m.refreshTools()

        // Real videos.
        let talk = await analyze(talkURL)
        let music = await analyze(musicURL)
        let nature = await analyze(natureURL)
        let dolby = await analyze(dolbyURL)
        let dubbed = await analyze(dubbedURL)
        let hdr = await analyze(hdrURL)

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
        // 1. HDR video analysed, six downloads in the queue.
        m.options = DownloadOptions(); m.options.hdrConversion = .appleHDR
        await render(MainView(), size: size, to: "\(out)/01-hdr-queue.png", dark: true)

        // 2. Dubbed video: every audio language in the format table.
        show(dubbed, dubbedURL)
        m.options = DownloadOptions()
        await render(MainView(), size: size, to: "\(out)/02-multilang-formats.png", dark: false,
                     steps: [(2, { _ in m.formatsTabRequest += 1 }), (5, { click($0, size.width - 671, 338) })])   // then "Show audio tracks" in the banner

        // 3. Dubbed video: the settings tell how many languages there are.
        await render(MainView(), size: size, to: "\(out)/03-multilang-settings.png", dark: true)

        // 4. What is inside a finished file: HDR10 metadata, Dolby Atmos, languages.
        await render(MediaSheet(task: tNature), size: CGSize(width: 640, height: 420), to: "\(out)/04-file-info.png", dark: true)

        // 5. Subtitles as a separate track.
        show(talk, talkURL)
        m.options = DownloadOptions(); m.options.subtitles = true; m.options.subtitleLangs = "ru"
        await render(MainView(), size: size, to: "\(out)/05-subtitles.png", dark: false, steps: [(4, { scrollLeft($0, 470) })])

        // 6. Audio only: MP3 320 kbit/s.
        show(music, musicURL)
        m.options = DownloadOptions(); m.options.mode = .audioOnly; m.options.audioFormat = .mp3; m.options.audioQuality = .k320
        await render(MainView(), size: size, to: "\(out)/06-audio-mp3.png", dark: true)

        // 7. Converter: HDR → Apple HDR in MOV / HEVC.
        show(hdr, hdrURL)
        m.options = DownloadOptions(); m.options.reencode = true; m.options.outContainer = .mov
        m.options.outVideo = .hevc; m.options.outAudio = .aac
        await render(MainView(), size: size, to: "\(out)/07-converter.png", dark: false, steps: [(4, { scrollLeft($0, 420) })])

        m.downloads.tasks = []
        exit(0)
    }
}
