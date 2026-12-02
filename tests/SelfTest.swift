// Headless check of the app's engine (installer, analysis, downloads, HDR).
// Build: see scripts/selftest.sh
import CryptoKit
import Foundation

@main
struct SelfTest {
    @MainActor
    static func wait(_ cond: @MainActor () -> Bool, timeout: Double = 600) async {
        let start = Date()
        while !cond() && Date().timeIntervalSince(start) < timeout {
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
    }

    @MainActor
    static func runDownload(_ m: AppModel, label: String) async -> DownloadTask? {
        m.startDownload()
        guard let t = m.downloads.tasks.first else { print("  ✗ \(label): task yaratilmadi"); return nil }
        var lastStage = ""
        let start = Date()
        while !t.isFinished && Date().timeIntervalSince(start) < 900 {
            if t.stage != lastStage { print("    · \(t.stage)"); lastStage = t.stage }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        print("  \(t.status == .done ? "✓" : "✗") \(label): \(t.status)  \(t.summary)  [\(String(format: "%.1f", Date().timeIntervalSince(start))) s, saved analysis: \(t.log.first?.contains("--load-info-json") == true ? "yes" : "no")]")
        if let e = t.errorMessage { print("    xato: \(e)") }
        if let w = t.warning { print("    ogohlantirish: \(w)") }
        for f in t.outputFiles {
            let size = (try? FileManager.default.attributesOfItem(atPath: f.path)[.size] as? NSNumber)?.int64Value ?? 0
            print("    → \(f.lastPathComponent)  (\(Fmt.bytes(size)))")
        }
        if t.status != .done { print(t.log.suffix(15).map { "    | " + $0 }.joined(separator: "\n")) }
        return t
    }

    @MainActor
    static func probeAll(_ t: DownloadTask, _ m: AppModel) async {
        for f in t.outputFiles {
            if let p = await MediaProbe.probe(f, ffprobe: m.tools.ffprobe!) {
                print("    probe \(f.lastPathComponent): \(p.codec.isEmpty ? "audio" : p.codec) \(p.width)x\(p.height) trc=\(p.transfer) \(String(format: "%.1f", p.duration))s")
            }
        }
    }

    static func sha256(_ path: String) -> String {
        guard let h = FileHandle(forReadingAtPath: path) else { return "-" }
        var hasher = SHA256()
        while let d = try? h.read(upToCount: 4 << 20), !d.isEmpty { hasher.update(data: d) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined().prefix(16).description
    }

    static func printMedia(_ m: FileMedia) {
        print("    · \(m.fileName)\n      \(m.summary)")
        for (k, v) in m.detailLines { print("      \(k): \(v)") }
    }

    static func partFiles(_ dir: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [])
            .filter { $0.contains(".part") || $0.hasSuffix(".ytdl") }
    }

    @MainActor
    static func main() async {
        let args = CommandLine.arguments
        let outDir = args.count > 1 ? args[1] : NSTemporaryDirectory() + "lumigrab-test"
        let step = args.count > 2 ? args[2] : "all"
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        let m = AppModel.shared
        m.options = DownloadOptions()
        m.options.outputPath = outDir

        print("== Vositalar")
        await m.refreshTools()
        if !m.tools.ready {
            print("  o'rnatilmoqda: \(ToolInstaller.items(for: m.tools).map(\.name))")
            await m.installTools()
            if let e = m.installError { print("  ✗ \(e)") }
        }
        let t = m.tools
        print("  yt-dlp \(t.ytdlpVersion ?? "-") @ \(t.ytdlp?.path ?? "-")")
        print("  ffmpeg \(t.ffmpegVersion ?? "-") zscale=\(t.hasZscale) hevc_vt=\(t.hasHEVCVideoToolbox) h264_vt=\(t.hasH264VideoToolbox)")
        print("  ffprobe \(t.ffprobe?.path ?? "-"), deno \(t.deno?.path ?? "-")")
        guard t.ready else { print("  ✗ vositalar tayyor emas"); exit(1) }
        if step == "tools" { exit(0) }

        if step == "inspect" {
            for path in args.dropFirst(3) {
                if let mm = await MediaInspector.inspect(URL(fileURLWithPath: path), ffprobe: t.ffprobe!) { printMedia(mm) }
                else { print("  ✗ \(path): öqilmadi") }
            }
            exit(0)
        }

        if step == "net" {
            // 3 = URL with HTTP Range, 4 = URL without Range, 5 = original file
            let source = args[5]
            let sourceHash = sha256(source)
            for (label, url) in [("Range", args[3]), ("NoRange", args[4])] {
                print("== Internet uzilişi: \(label) — \(url)")
                m.options = DownloadOptions()
                m.options.outputPath = outDir + "/" + label
                m.options.container = .mp4
                m.options.embedMetadata = false
                m.options.embedThumbnail = false
                m.options.embedChapters = false
                m.options.fragments = 1
                m.urlText = url
                m.analyze()
                await wait({ !m.isAnalyzing })
                if let e = m.analyzeError { print("  ✗ tahlil: \(e)"); continue }
                m.startDownload()
                guard let task = m.downloads.tasks.first else { continue }
                var sawWaiting = false
                var last = ""
                let start = Date()
                while !task.isFinished && Date().timeIntervalSince(start) < 400 {
                    if task.status == .waiting { sawWaiting = true }
                    let line = "\(task.status) · \(task.stage) · \(Int(task.progress * 100))%"
                    if task.stage != last { print(String(format: "    %5.1fs  ", Date().timeIntervalSince(start)) + line); last = task.stage }
                    try? await Task.sleep(nanoseconds: 250_000_000)
                }
                print("  \(task.status == .done ? "✓" : "✗") holat: \(task.status), kutiş holati böldi: \(sawWaiting)")
                if let n = task.note { print("  · izoh: \(n)") }
                if let e = task.errorMessage { print("  · xato: \(e)") }
                for l in task.log where l.contains("Resuming download at byte") || l.contains("Unable to resume") || l.hasPrefix("↻") {
                    print("  | \(l)")
                }
                if let f = task.outputFiles.first {
                    let h = sha256(f.path)
                    print("  \(h == sourceHash ? "✓" : "✗") SHA-256 \(h) (asli \(sourceHash)) — \(f.lastPathComponent)")
                }
                print("  .part qoldi: \(partFiles(outDir + "/" + label))")
            }
            exit(0)
        }

        if step == "dup" {
            m.options = DownloadOptions()
            m.options.outputPath = outDir
            m.options.mode = .videoAudio
            m.urlText = "https://www.youtube.com/watch?v=jNQXAC9IVRw"
            m.analyze()
            await wait({ !m.isAnalyzing })
            for (q, label) in [(VideoQuality.p240, "240p"), (.p144, "144p"), (.p240, "240p yana")] {
                print("== Bir xil video, \(label)")
                m.options.quality = q
                if let task = await runDownload(m, label: label) {
                    if let n = task.note { print("    izoh: \(n)") }
                    for f in task.outputFiles {
                        let d = (try? FileManager.default.attributesOfItem(atPath: f.path)[.modificationDate] as? Date) ?? Date()
                        print("    vaqt: \(d.formatted(date: .omitted, time: .standard))")
                    }
                }
            }
            print("== Papkadagi fayllar")
            for f in ((try? FileManager.default.contentsOfDirectory(atPath: outDir)) ?? []).sorted() { print("    \(f)") }
            exit(0)
        }

        if step == "subs" {
            let url = args.count > 3 ? args[3] : "https://www.youtube.com/watch?v=arj7oStGLkU"
            m.options = DownloadOptions()
            m.options.outputPath = outDir
            m.urlText = url
            m.analyze()
            await wait({ !m.isAnalyzing })
            guard let info = m.currentInfo else { print("  ✗ \(m.analyzeError ?? "")"); exit(1) }
            print("== Subtitrlar: \(info.subtitleLanguages.count) til, avto: \(info.autoCaptionLanguage ?? "yöq")")
            for (mode, container) in [(SubtitleMode.embed, VideoContainer.mkv), (.embed, .mp4), (.file, .webm)] {
                print("== Rejim: \(mode.rawValue) · \(container.rawValue)")
                m.options.quality = .p144
                m.options.container = container
                m.options.subtitles = true
                m.options.subtitleLangs = "en"
                m.options.autoSubtitles = false
                m.options.subtitleMode = mode
                m.options.embedThumbnail = false
                print("  xulosa: \(m.summary.title) | \(m.summary.detail)")
                if let task = await runDownload(m, label: mode.rawValue) {
                    task.media.forEach { print("    \($0.fileName): subtitr oqimlari=\($0.subtitles) · \($0.summary)") }
                }
                let dir = (try? FileManager.default.contentsOfDirectory(atPath: outDir)) ?? []
                print("  papkada: " + dir.sorted().joined(separator: " | "))
            }
            exit(0)
        }

        if step == "media" {
            for url in [args.count > 3 ? args[3] : "", "https://www.youtube.com/watch?v=jNQXAC9IVRw"] where !url.isEmpty {
                print("== Media tahlili: \(url)")
                m.options = DownloadOptions()
                m.options.outputPath = outDir
                m.urlText = url
                m.analyze()
                await wait({ !m.isAnalyzing })
                guard let info = m.currentInfo else { print("  ✗ \(m.analyzeError ?? "")"); continue }
                print("  HDR: \(info.hasHDR) \(info.hdrTypes) · kodeklar: \(info.videoCodecs)")
                for (i, tr) in info.audioTracks.enumerated() { print("  Audio \(i + 1): \(tr.line)") }
                m.options.quality = .p144
                m.options.container = .mkv
                print("  xulosa: \(m.summary.title) | \(m.summary.detail)")
                if let task = await runDownload(m, label: "yuklaş") {
                    print("  kutilgan HDR: \(String(describing: task.expect.hdr)), tasdiqlangan HDR: \(task.hdrVerified ?? "yöq")")
                    task.media.forEach(printMedia)
                }
            }
            exit(0)
        }

        print("== Tahlil: qisqa SDR video")
        m.urlText = "https://www.youtube.com/watch?v=jNQXAC9IVRw"
        m.analyze()
        await wait({ !m.isAnalyzing })
        if let e = m.analyzeError { print("  ✗ \(e)"); exit(1) }
        guard let info = m.currentInfo else { print("  ✗ info yo'q"); exit(1) }
        print("  ✓ \(info.title) · \(info.formats.count) format · max \(info.maxRes ?? 0)p · HDR=\(info.hasHDR)")
        print("  xulosa: \(m.summary.title) | \(m.summary.detail)")

        if step == "all" || step == "sdr" {
            print("== Yuklash: video+audio MP4")
            m.options.mode = .videoAudio
            m.options.container = .mp4
            _ = await runDownload(m, label: "MP4")

            print("== Yuklash: faqat audio MP3 320k")
            m.options.mode = .audioOnly
            m.options.audioFormat = .mp3
            m.options.audioQuality = .k320
            _ = await runDownload(m, label: "MP3")

            print("== Yuklash: qo'lda format (eng kichik video + audio)")
            if let v = info.formats.filter({ $0.hasVideo && !$0.hasAudio }).min(by: { ($0.res ?? 0) < ($1.res ?? 0) }),
               let a = info.formats.filter({ $0.hasAudio && !$0.hasVideo }).first {
                m.options.mode = .manual
                m.options.container = .mkv
                m.manualSpec = "\(v.id)+\(a.id)"
                _ = await runDownload(m, label: "Qo'lda \(m.manualSpec)")
            }
        }

        if step == "all" || step == "convert" {
            print("== Yuklash + qayta kodlash: MOV · HEVC (apparat) + AAC")
            m.options = DownloadOptions()
            m.options.outputPath = outDir
            m.options.mode = .videoAudio
            m.options.reencode = true
            m.options.outContainer = .mov
            m.options.outVideo = .hevc
            m.options.outAudio = .aac
            m.options.hwAccel = true
            m.options.keepOriginal = true
            print("  xulosa: \(m.summary.title) | \(m.summary.detail)")
            if let t = await runDownload(m, label: "MOV HEVC") { await probeAll(t, m) }

            print("== Yuklash + qayta kodlash: WebM · AV1 + Opus, 240p gacha")
            m.options.outContainer = .webm
            m.options.outVideo = .av1
            m.options.outAudio = .opus
            m.options.outHeight = 240
            if let t = await runDownload(m, label: "WebM AV1") { await probeAll(t, m) }

            for f in [AudioFormat.m4r, .aiff, .wma] {
                print("== Faqat audio: \(f.rawValue.uppercased())")
                m.options.mode = .audioOnly
                m.options.audioFormat = f
                m.options.audioQuality = .k192
                if let t = await runDownload(m, label: f.rawValue.uppercased()) { await probeAll(t, m) }
            }
        }

        if step == "pause" {
            let url = args.count > 3 ? args[3] : ""
            guard !url.isEmpty else { print("havola berilmadi"); exit(1) }
            m.options = DownloadOptions()
            m.options.outputPath = outDir
            m.options.mode = .videoAudio
            m.options.quality = .p720
            m.options.container = .mkv
            m.options.fragments = 1
            m.urlText = url
            m.analyze()
            await wait({ !m.isAnalyzing })
            guard m.currentInfo != nil else { print("  ✗ tahlil: \(m.analyzeError ?? "")"); exit(1) }

            print("== Pauza va davom ettiriş")
            m.startDownload()
            guard let t = m.downloads.tasks.first else { exit(1) }
            await wait({ t.status == .downloading && !t.indeterminate && t.progress > 0.15 && t.progress < 0.8 || t.isFinished }, timeout: 120)
            guard !t.isFinished else { print("  ✗ juda tez tugadi, pauzani sinab bölmadi"); exit(1) }
            print("  · \(Int(t.progress * 100))% da pauza bosildi (\(t.stage))")
            m.downloads.pause(t)
            await wait({ t.status == .paused || t.isFinished }, timeout: 20)
            let partsAfterPause = partFiles(outDir)
            print("  \(t.status == .paused ? "✓" : "✗") holat: \(t.status), \(Int(t.progress * 100))%, .part fayllar: \(partsAfterPause)")
            let pausedAt = t.progress
            try? await Task.sleep(nanoseconds: 2_000_000_000)

            print("  · davom ettiriş")
            m.downloads.resume(t)
            await wait({ !t.indeterminate && t.status == .downloading || t.isFinished }, timeout: 60)
            print("  · birinçi progress davomida: \(Int(t.progress * 100))% (pauzadan oldin \(Int(pausedAt * 100))%)")
            let resumedLine = t.log.first { $0.contains("Resuming download at byte") }
            print("  \(resumedLine != nil ? "✓" : "✗") \(resumedLine ?? "yuklaş boşidan boşlandi")")
            await wait({ t.isFinished }, timeout: 600)
            print("  \(t.status == .done ? "✓" : "✗") \(t.status)")
            await probeAll(t, m)
            print("  .part qoldi: \(partFiles(outDir))")

            print("== Pauza → bekor qiliş (.part fayllar öçiriladi)")
            for f in t.outputFiles { try? FileManager.default.removeItem(at: f) }
            m.startDownload()
            guard let t2 = m.downloads.tasks.first, t2 !== t else { exit(1) }
            await wait({ t2.status == .downloading && !t2.indeterminate && t2.progress > 0.1 || t2.isFinished }, timeout: 120)
            m.downloads.pause(t2)
            await wait({ t2.status == .paused || t2.isFinished }, timeout: 20)
            print("  · pauzada .part: \(partFiles(outDir))")
            m.downloads.cancel(t2)
            print("  \(partFiles(outDir).isEmpty ? "✓" : "✗") bekor qilingandan keyin .part: \(partFiles(outDir)), holat: \(t2.status)")
        }

        if step == "all" || step == "hdr" {
            let hdrURL = args.count > 3 ? args[3] : ""
            guard !hdrURL.isEmpty else { print("HDR havola berilmadi"); exit(0) }
            print("== Tahlil: HDR video")
            m.options = DownloadOptions()
            m.options.outputPath = outDir
            m.urlText = hdrURL
            m.analyze()
            await wait({ !m.isAnalyzing })
            if let e = m.analyzeError { print("  ✗ \(e)"); exit(1) }
            guard let hi = m.currentInfo else { exit(1) }
            print("  ✓ \(hi.title) · HDR=\(hi.hasHDR) \(hi.hdrTypes) · HDR o'lchamlari: \(hi.hdrRes.sorted())")

            m.options.mode = .videoAudio
            m.options.quality = .p144
            m.options.hdrMode = .hdrOnly
            m.options.container = .mkv
            m.options.hdrConversion = .appleHDR
            m.options.keepOriginal = true
            print("  xulosa: \(m.summary.title) | \(m.summary.detail)")
            print("== Yuklash: HDR 144p → Apple HDR (asli saqlanadi)")
            if let task = await runDownload(m, label: "Apple HDR") {
                for f in task.outputFiles {
                    if let p = await MediaProbe.probe(f, ffprobe: m.tools.ffprobe!) {
                        print("    probe \(f.lastPathComponent): \(p.codec) \(p.width)x\(p.height) trc=\(p.transfer) prim=\(p.primaries) \(String(format: "%.1f", p.duration))s")
                    }
                }
            }
            m.options.hdrConversion = .toneMapSDR
            m.options.keepOriginal = false
            print("== Yuklash: HDR 144p → SDR")
            if let task = await runDownload(m, label: "HDR→SDR") {
                for f in task.outputFiles {
                    if let p = await MediaProbe.probe(f, ffprobe: m.tools.ffprobe!) {
                        print("    probe \(f.lastPathComponent): \(p.codec) \(p.width)x\(p.height) trc=\(p.transfer) prim=\(p.primaries)")
                    }
                }
            }
        }
        exit(0)
    }
}
