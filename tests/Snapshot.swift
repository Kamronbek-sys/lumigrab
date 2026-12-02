// Renders the app's SwiftUI screens offscreen to PNG files (no screen access needed).
import AppKit
import SwiftUI

@main
struct Snapshot {
    @MainActor
    static func render<V: View>(_ view: V, size: CGSize, to path: String, dark: Bool = false) async {
        let host = NSHostingView(rootView: view.environment(AppModel.shared))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable],
                           backing: .buffered, defer: false)
        win.appearance = host.appearance
        win.contentView = host
        win.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        win.orderFrontRegardless()
        for _ in 0..<12 {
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
    static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let out = CommandLine.arguments[1]
        let url = CommandLine.arguments[2]
        if CommandLine.arguments.count > 3 { Localizer.shared.override = CommandLine.arguments[3] }
        let lang = Localizer.shared.code
        let m = AppModel.shared
        m.options = DownloadOptions()

        // 1. Setup screen (tools pretend-missing)
        var none = Tools(); none.checked = true
        m.tools = none
        await render(ContentView().task {}, size: CGSize(width: 1100, height: 820), to: "\(out)/\(lang)-1-setup.png")

        // 2. Main screen with an analysed HDR video
        await m.refreshTools()
        await render(MainView(), size: CGSize(width: 1280, height: 700), to: "\(out)/\(lang)-0-empty.png", dark: true)
        m.urlText = url
        m.analyze()
        while m.isAnalyzing { try? await Task.sleep(nanoseconds: 200_000_000) }
        let info = m.currentInfo!
        let t1 = DownloadTask(url: url, title: info.title, thumbnail: info.thumbnail,
                              summary: "2160p60 · HDR10 · VP9 10-bit + Opus 135k → MKV → Apple HDR (HEVC)",
                              options: m.options, manualSpec: nil, isPlaylist: false, formatKinds: [:])
        t1.status = .downloading; t1.indeterminate = false; t1.progress = 0.42
        t1.stage = "Video oqimi yuklanmoqda…"; t1.sizeText = "612 MB"; t1.speed = "18.4 MB/s"; t1.eta = "0:19"
        let t2 = DownloadTask(url: url, title: "Me at the zoo", thumbnail: nil, summary: "Audio · MP3 320k",
                              options: m.options, manualSpec: nil, isPlaylist: false, formatKinds: [:])
        t2.status = .done; t2.sizeText = "4,1 GB"; t2.outputFiles = [URL(fileURLWithPath: "/tmp/x.mkv")]
        t2.hdrVerified = "HDR10"
        t2.media = [FileMedia(path: "/tmp/Movie trailer [abc] [2160p HDR10 HEVC].mkv", duration: 151, size: 4_100_000_000,
                              container: "MKV (Matroska)",
                              video: .init(codec: "hevc", profile: "Main 10", width: 3840, height: 2160, fps: 23.976, bitDepth: 10,
                                           transfer: "smpte2084", primaries: "bt2020", hdr: "HDR10", mastering: true,
                                           maxCLL: 1000, maxFALL: 400, masterNits: 1000, bitrate: 52_000),
                              audio: [.init(codec: "eac3", profile: "Dolby Digital Plus + Dolby Atmos", channels: 6, layout: "5.1(side)",
                                            sampleRate: 48000, bitrate: 768, language: "eng", title: nil, atmos: true),
                                      .init(codec: "aac", profile: "LC", channels: 2, layout: "stereo", sampleRate: 48000,
                                            bitrate: 128, language: "uzb", title: nil, atmos: false)],
                              subtitles: 2)]
        t2.note = L("n.resumed", "1,2 GB")
        let t3 = DownloadTask(url: url, title: "Yopiq video", thumbnail: nil, summary: "Eng yuqori sifat · HDR avto",
                              options: m.options, manualSpec: nil, isPlaylist: false, formatKinds: [:])
        t3.status = .failed; t3.errorMessage = "Bu video yopiq (private)."
        let t4 = DownloadTask(url: url, title: "Real 4K HDR 60fps: Sony Food Fizzle", thumbnail: info.thumbnail,
                              summary: "1080p60 · HDR10 → HEVC + AAC · MOV",
                              options: m.options, manualSpec: nil, isPlaylist: false, formatKinds: [:])
        t4.status = .paused; t4.progress = 0.37; t4.indeterminate = false; t4.stage = L("paused"); t4.sizeText = "212 MB"
        let t5 = DownloadTask(url: url, title: "Me at the zoo", thumbnail: nil, summary: "240p → AV1 + Opus · WEBM",
                              options: m.options, manualSpec: nil, isPlaylist: false, formatKinds: [:])
        t5.status = .converting; t5.progress = 0.64; t5.indeterminate = false
        t5.stage = L("st.encoding", "AV1 + Opus · WEBM"); t5.speed = L("st.speed", "3.2x"); t5.eta = "0:07"
        let t6 = DownloadTask(url: url, title: "Konsert (jonli yozuv)", thumbnail: info.thumbnail,
                              summary: "1080p60 · VP9 + Opus → MKV",
                              options: m.options, manualSpec: nil, isPlaylist: false, formatKinds: [:])
        t6.status = .waiting; t6.progress = 0.27; t6.indeterminate = false; t6.stage = L("st.waitNet")
        t6.retryAt = Date().addingTimeInterval(25); t6.note = L("n.resumed", "212 MB")
        m.downloads.tasks = [t1, t6, t5, t4, t2, t3]
        await render(MainView(), size: CGSize(width: 1280, height: 900), to: "\(out)/\(lang)-2-main.png")
        await render(MainView(), size: CGSize(width: 1280, height: 900), to: "\(out)/\(lang)-2-main-dark.png", dark: true)
        await render(FormatsView().frame(width: 900, height: 600), size: CGSize(width: 900, height: 600), to: "\(out)/\(lang)-3-formats.png")
        m.options.mode = .audioOnly
        m.options.audioFormat = .mp3
        m.options.audioQuality = .k320
        await render(VStack(spacing: 0) { OptionsView(); DownloadBar() }, size: CGSize(width: 760, height: 560), to: "\(out)/\(lang)-4-audio.png")
        m.options.mode = .videoAudio
        m.options.reencode = true
        m.options.outContainer = .mov
        m.options.outVideo = .hevc
        m.options.outAudio = .aac
        await render(VStack(spacing: 0) { OptionsView(); DownloadBar() }, size: CGSize(width: 760, height: 1500), to: "\(out)/\(lang)-5-convert.png")
        m.options.outContainer = .mkv
        m.options.outVideo = .h264
        m.options.outAudio = .copy
        await render(VStack(spacing: 0) { OptionsView(); DownloadBar() }, size: CGSize(width: 760, height: 1500), to: "\(out)/\(lang)-6-convert-h264.png", dark: true)
        await render(MediaSheet(task: t2), size: CGSize(width: 620, height: 520), to: "\(out)/\(lang)-7-fileinfo.png")

        // An SDR video: no HDR tab, no HDR settings.
        m.options = DownloadOptions()
        m.urlText = "https://www.youtube.com/watch?v=jNQXAC9IVRw"
        m.analyze()
        while m.isAnalyzing { try? await Task.sleep(nanoseconds: 200_000_000) }
        await render(VStack(spacing: 0) { InfoArea().padding(16); FormatsView() }, size: CGSize(width: 1000, height: 760),
                     to: "\(out)/\(lang)-8-sdr-formats.png")
        await render(VStack(spacing: 0) { InfoArea().padding(16); OptionsView(); DownloadBar() },
                     size: CGSize(width: 900, height: 1300), to: "\(out)/\(lang)-9-sdr-options.png")
        await render(AboutView(), size: CGSize(width: 500, height: 560), to: "\(out)/\(lang)-10-about.png", dark: true)
        await render(AboutView(showCredits: true), size: CGSize(width: 500, height: 700), to: "\(out)/\(lang)-11-about-credits.png")

        // A video with subtitles.
        m.options = DownloadOptions()
        m.options.subtitles = true
        m.options.subtitleLangs = "en"
        m.urlText = "https://www.youtube.com/watch?v=arj7oStGLkU"
        m.analyze()
        while m.isAnalyzing { try? await Task.sleep(nanoseconds: 200_000_000) }
        await render(VStack(spacing: 0) { InfoArea().padding(16); OptionsView(); DownloadBar() },
                     size: CGSize(width: 900, height: 1700), to: "\(out)/\(lang)-12-subs.png", dark: true)
        // A dubbed video with many audio languages.
        m.options = DownloadOptions()
        m.urlText = "https://www.youtube.com/watch?v=0e3GPea1Tyg"
        m.analyze()
        while m.isAnalyzing { try? await Task.sleep(nanoseconds: 200_000_000) }
        m.manualSpec = "278+249-8"
        m.options.mode = .manual
        await render(VStack(spacing: 0) { InfoArea().padding(16); FormatsView() }, size: CGSize(width: 1100, height: 1000),
                     to: "\(out)/\(lang)-13-multilang.png")
        m.options.mode = .videoAudio
        await render(VStack(spacing: 0) { InfoArea().padding(16); OptionsView() }, size: CGSize(width: 900, height: 700),
                     to: "\(out)/\(lang)-14-multilang-settings.png")
        m.downloads.tasks = []
        exit(0)
    }
}
