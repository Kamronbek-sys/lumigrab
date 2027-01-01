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

    // MARK: Playlist choice, download history, speed limit, sleep

    @MainActor static var failures = 0

    @MainActor
    static func check(_ ok: Bool, _ what: String) {
        print("  \(ok ? "✓" : "✗") \(what)")
        if !ok { failures += 1 }
    }

    static func files(_ dir: String) -> [String] {
        ((FileManager.default.enumerator(atPath: dir)?.allObjects as? [String]) ?? [])
            .filter { ["mkv", "mp4", "webm", "mp3", "aiff"].contains(($0 as NSString).pathExtension) }.sorted()
    }

    /// What macOS itself reports about this process keeping the Mac awake.
    static func awakeInSystem() async -> Bool {
        let r = try? await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/pmset"), ["-g", "assertions"])
        return (r?.stdoutString ?? "").split(separator: "\n").contains {
            $0.contains("pid \(getpid())(") && $0.contains("PreventUserIdleSystemSleep")
        }
    }

    @MainActor
    static func checkWatch() async {
        print("== Pleyer: röyxat, subtitr, manba")
        let master = """
        #EXTM3U
        #EXT-X-INDEPENDENT-SEGMENTS
        #EXT-X-MEDIA:URI="a/en.m3u8",TYPE=AUDIO,GROUP-ID="234",NAME="English, original",DEFAULT=YES,LANGUAGE="en"
        #EXT-X-MEDIA:URI="a/ru.m3u8",TYPE=AUDIO,GROUP-ID="234",NAME="Russian",DEFAULT=NO,LANGUAGE="ru"
        #EXT-X-MEDIA:URI="a/ru2.m3u8",TYPE=AUDIO,GROUP-ID="233",NAME="Russian",DEFAULT=NO,LANGUAGE="ru"
        #EXT-X-MEDIA:URI="s/en.m3u8",TYPE=SUBTITLES,GROUP-ID="vtt",NAME="English",LANGUAGE="en"
        #EXT-X-STREAM-INF:BANDWIDTH=1000000,CODECS="avc1.4D401F,mp4a.40.2",RESOLUTION=640x360,FRAME-RATE=30,VIDEO-RANGE=SDR,AUDIO="234",SUBTITLES="vtt"
        v/360.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=5000000,CODECS="avc1.4D402A,mp4a.40.2",RESOLUTION=1920x1080,FRAME-RATE=60,VIDEO-RANGE=SDR,AUDIO="234",SUBTITLES="vtt"
        v/1080.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=7000000,CODECS="fine",RESOLUTION=1080x1920,FRAME-RATE=60,VIDEO-RANGE=PQ,AUDIO="234",SUBTITLES="vtt"
        v/1080hdr.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=20000000,CODECS="unknown",RESOLUTION=3840x2160,FRAME-RATE=60,VIDEO-RANGE=PQ,AUDIO="234",SUBTITLES="vtt"
        v/2160.m3u8
        """
        let base = URL(string: "https://e.x/list/master.m3u8")!
        guard let l = StreamList(master, base: base, canPlay: { !$0.contains("unknown") }) else { check(false, "röyxat öqilmadi"); return }
        check(l.sizes.map(\.name) == ["1080p60", "360p"] && l.sizes[0].hdr && !l.sizes[1].hdr, "ölçamlar: \(l.sizes.map(\.name)), Mac köra olmaydigani yöq")
        check(l.voices.map(\.language) == ["en", "ru"] && l.voices[0].original && !l.voices[1].original, "tillar: \(l.voices.map(\.name))")
        check(l.nearest(720) == 360 && l.nearest(2160) == 1080 && l.nearest(144) == 360, "eng yaqin ölçam")
        func first(_ speed: Double, _ height: Int = .max) -> String? { l.text(speed: speed, height: height).split(separator: "\n").first { $0.contains("/v/") }.map(String.init) }
        check(first(100_000_000)?.hasSuffix("1080hdr.m3u8") == true && first(2_000_000)?.hasSuffix("360.m3u8") == true && first(100_000, 100)?.hasSuffix("360.m3u8") == true
              && first(100_000_000, 720)?.hasSuffix("360.m3u8") == true, "tezlik va oynaga qarab birinçi ölçam")
        let whole = l.text(speed: 2_000_000), one = l.text(only: 360, speed: 100_000_000)
        check(["360", "1080", "1080hdr"].allSatisfy { whole.contains("https://e.x/list/v/\($0).m3u8") } && !whole.contains("2160"), "avtomatikda hamma ölçam qoladi, manzillar töliq")
        check(one.contains("360.m3u8") && !one.contains("1080") && one.contains("https://e.x/list/a/ru.m3u8"), "bitta ölçam tanlansa faqat öşa, tillar bilan")
        check(!whole.contains("SUBTITLES"), "subtitrni ilova özi çizadi")
        check(StreamList("#EXTM3U\n#EXTINF:5,\na.ts\n", base: base) == nil && StreamList("<html>", base: base) == nil, "bölaklar röyxati va begona matn — röyxat emas")

        let vtt = Cues(Data("WEBVTT\n\n1\n00:01.000 --> 00:03.500 align:start\n<c>Hello</c> &amp; hi\nthere\n\n00:00:04.000 --> 00:00:05.000\nBye\n".utf8), ext: "vtt")
        check(vtt.text(at: 2) == "Hello & hi\nthere" && vtt.text(at: 3.7) == nil && vtt.text(at: 4.5) == "Bye" && vtt.text(at: 0) == nil && vtt.text(at: 99) == nil, "VTT vaqtida çiqadi")
        let srt = Cues(Data("1\r\n01:00:01,500 --> 01:00:02,000\r\nBir\r\n\r\n2\r\n01:00:03,000 --> 01:00:04,000\r\nIkki".utf8), ext: "srt")
        check(srt.all.count == 2 && srt.text(at: 3601.6) == "Bir" && srt.text(at: 3603.5) == "Ikki", "SRT")
        let json = Cues(Data(#"{"events":[{"tStartMs":0,"dDurationMs":9000},{"tStartMs":1000,"dDurationMs":4000,"segs":[{"utf8":"one "},{"utf8":"two"}]},{"tStartMs":2000,"dDurationMs":10,"aAppend":1,"segs":[{"utf8":"\n"}]},{"tStartMs":3000,"dDurationMs":2000,"segs":[{"utf8":"three"}]}]}"#.utf8), ext: "json3")
        check(json.text(at: 1.5) == "one two" && json.text(at: 3.5) == "one two\nthree" && json.text(at: 6) == nil, "json3: oldingi qator bir oz qoladi")
        check(Cues(Data("buzuq".utf8), ext: "json3").all.isEmpty && Cues(Data(), ext: "vtt").all.isEmpty, "buzuq subtitr — bösh, qulamaydi")

        func source(_ d: [String: Any]) -> WatchSource? { WatchSource(analysis: try! JSONSerialization.data(withJSONObject: d)) }
        let sound: (String, String, Int) -> [String: Any] = { ["protocol": "https", "ext": "m4a", "vcodec": "none", "acodec": "mp4a.40.2", "format_id": $0, "language": $1, "language_preference": $2, "audio_channels": 2, "url": "https://e.x/\($0)"] }
        let tube = source(["extractor_key": "Youtube", "duration": 90, "language": "en", "formats": [
            ["protocol": "m3u8_native", "vcodec": "avc1", "acodec": "none", "url": "https://e.x/one.m3u8", "manifest_url": "https://e.x/master.m3u8"],
            sound("140-0", "ru", -1), sound("140-1", "en-US", 10), sound("140-drc", "en-US", 10)],
            "subtitles": ["en": [["ext": "vtt", "url": "https://e.x/en.vtt"]], "live_chat": [["ext": "json", "url": "https://e.x/chat"]]],
            "automatic_captions": ["en-orig": [["ext": "json3", "url": "https://e.x/a"]], "en": [["ext": "json3", "url": "https://e.x/b"]], "ru": [["ext": "json3", "url": "https://e.x/c"]]]])
        check(tube?.way == .list(URL(string: "https://e.x/master.m3u8")!) && tube?.length == 90, "YouTube: hamma ölçamlar röyxati")
        check(tube?.sounds.count == 2 && tube?.sound("ru")?.lastPathComponent == "140-0" && tube?.sound("en")?.lastPathComponent == "140-1" && tube?.sound("fr") == nil && tube?.sound(nil)?.lastPathComponent == "140-1", "til böyiça ovoz")
        // As YouTube answers when it is asked with an account: the lines are its own, the addresses are not.
        let inside = """
            #EXTM3U
            #EXT-X-INDEPENDENT-SEGMENTS
            #EXT-X-MEDIA:URI="https://e.x/ar.vtt",TYPE=SUBTITLES,GROUP-ID="vtt",LANGUAGE="ar",NAME="Arabic"
            #EXT-X-STREAM-INF:BANDWIDTH=171209,CODECS="mp4a.40.5,avc1.4D400C",RESOLUTION=256x144,FRAME-RATE=24,VIDEO-RANGE=SDR,SUBTITLES="vtt",CLOSED-CAPTIONS=NONE
            https://e.x/144.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=171227,CODECS="mp4a.40.5,avc1.4D400C",RESOLUTION=256x144,FRAME-RATE=24,YT-EXT-XTAGS="Cg8KBWFjb250EgZkdWJiZWQKCgoEbGFuZxICYXI",YT-EXT-AUDIO-CONTENT-ID="ar.3",VIDEO-RANGE=SDR,SUBTITLES="vtt",CLOSED-CAPTIONS=NONE
            https://e.x/144-ar.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=4699787,CODECS="mp4a.40.2,avc1.640028",RESOLUTION=1920x1080,FRAME-RATE=24,YT-EXT-XTAGS="Cg8KBWFjb250EgZkdWJiZWQKCgoEbGFuZxICYXI",YT-EXT-AUDIO-CONTENT-ID="ar.3",VIDEO-RANGE=SDR,SUBTITLES="vtt",CLOSED-CAPTIONS=NONE
            https://e.x/1080-ar.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=4699794,CODECS="mp4a.40.2,avc1.640028",RESOLUTION=1920x1080,FRAME-RATE=24,YT-EXT-XTAGS="ChEKBWFjb250EghvcmlnaW5hbAoNCgRsYW5nEgVlbi1VUw",YT-EXT-AUDIO-CONTENT-ID="en-US.4",VIDEO-RANGE=SDR,SUBTITLES="vtt",CLOSED-CAPTIONS=NONE
            https://e.x/1080-en.m3u8
            """
        let mixed = StreamList(inside.replacingOccurrences(of: "            #", with: "#"), base: URL(string: "https://e.x/")!) { _ in true }
        check(mixed?.isMixed == true && mixed?.voices.map(\.language) == ["ar", "en-US"] && mixed?.voices.map(\.original) == [false, true], "tillar oqim içida: \(mixed?.voices.map(\.language) ?? []), asl nusxasi topildi")
        let arabic = mixed?.text(language: "ar", speed: 9_000_000) ?? "", own = mixed?.text(speed: 9_000_000) ?? ""
        check(arabic.contains("1080-ar") && arabic.contains("144-ar") && !arabic.contains("-en") && !arabic.contains("144.m3u8") && own.contains("1080-en") && !own.contains("-ar"), "röyxatda faqat bitta til, tanlanmasa asl nusxasi")
        check(mixed?.sizes.map(\.res) == [1080, 144] && !arabic.contains("SUBTITLES"), "ölçamlar takrorlanmaydi")
        for (l, names) in [("ru-UZ", ["ru-UZ", "ru"]), ("en", ["en"]), ("zh-TW", ["zh-TW", "zh-Hant", "zh-HK"]), ("zh-Hans-CN", ["zh-Hans-CN", "zh-Hans", "zh-CN"]), ("sr-Latn-RS", ["sr-Latn-RS", "sr-Latn", "sr"]), ("he-IL", ["he-IL", "he", "iw"])] {
            check(MacLanguages.names(l) == names, "\(l) saytlarda: \(MacLanguages.names(l))")
        }
        check(MacLanguages.first("ru-UZ", in: ["en", "ru-RU"], { $0 }) == "ru-RU" && MacLanguages.first("pt-BR", in: ["pt-PT", "pt-BR"], { $0 }) == "pt-BR"
              && MacLanguages.first("zh-Hans-CN", in: ["zh-Hant", "zh-TW"], { $0 }) == nil && MacLanguages.first("uz", in: ["ru", "en"], { $0 }) == nil, "til boşqa mamlakat uçun yozilgan bölsa ham topiladi")
        check(["ru-UZ", "uz", "zh-Hans-CN", "zh-Hant-TW", "pt-BR", "es-MX", "he-IL", "nb-NO", "sr-Latn-RS", "tt"].map(Titles.code) == ["ru", "uz", "zh-CN", "zh-TW", "pt", "es", "iw", "no", "sr-Latn", nil], "tillar YouTube uçun")
        check(Titles.listID("https://www.youtube.com/watch?v=0e3GPea1Tyg&list=TLGGcjMVnDlCCfczMTEyMjAyNg") == "TLGGcjMVnDlCCfczMTEyMjAyNg" && Titles.listID("https://consent.youtube.com/m?continue=x") == nil && Titles.listID("https://e.x/?list=a%20--exec") == nil, "vaqtinça röyxat manzili")
        check(Titles.read(Data("{\"id\":\"a\",\"title\":\"Видео\"}\nWARNING\n{\"id\":\"b\"}\n".utf8)) == ["a": "Видео"], "sarlavhalar öqiladi")
        check({ MacLanguages.told = nil; defer { MacLanguages.told = [] }; return !MacLanguages.near.isEmpty }(), "bu Mac'ning tillari öqiladi")
        check(tube?.captions.map(\.id) == ["en", "auto en"] && tube?.translations.map(\.language) == ["ru"], "subtitrlar, avtomatik va tarjima; çat emas")
        let plain = source(["extractor_key": "Generic", "formats": [["protocol": "https", "ext": "mp4", "vcodec": "avc1.4D401F", "acodec": "mp4a.40.2", "height": 360, "url": "https://e.x/s.mp4"],
                                                                      ["protocol": "https", "ext": "mp4", "vcodec": "avc1.4D401F", "acodec": "mp4a.40.2", "height": 720, "url": "https://e.x/b.mp4", "http_headers": ["Referer": "https://e.x"]]]])
        check(plain?.way == .file(URL(string: "https://e.x/b.mp4")!) && plain?.headers["Referer"] == "https://e.x", "oddiy sayt: eng katta tayyor fayl")
        check(source(["formats": [["protocol": "https", "ext": "mp4", "vcodec": "avc1", "acodec": "none", "url": "https://e.x/v"], ["protocol": "https", "ext": "webm", "vcodec": "none", "acodec": "opus", "url": "https://e.x/a"]]]) == nil
              && source(["_type": "playlist", "entries": []]) == nil && WatchSource(analysis: Data()) == nil, "köriş mumkin bölmasa — yöq deydi")
        check(WatchSource.same("en-US", "en") && WatchSource.same("EN", "en") && !WatchSource.same("pt-BR", "pt-PT") && !WatchSource.same("es", "en"), "til kodlari")
        let box = Repack.streams(Data(#"{"streams":[{"index":0,"codec_type":"video","codec_name":"mjpeg","disposition":{"attached_pic":1}},{"index":1,"codec_type":"video","codec_name":"hevc","disposition":{"attached_pic":0}},{"index":2,"codec_type":"audio","codec_name":"dts"},{"index":3,"codec_type":"audio","codec_name":"opus"},{"index":4,"codec_type":"subtitle","codec_name":"subrip"},{"index":5,"codec_type":"subtitle","codec_name":"hdmv_pgs_subtitle"}]}"#.utf8))
        check(Repack.args(box, from: "a b.mkv", to: "c.mp4") { _ in true } == ["-v", "error", "-nostdin", "-y", "-i", "a b.mkv", "-map", "0:1", "-map", "0:2", "-map", "0:3", "-map", "0:4", "-c:v", "copy", "-tag:v", "hvc1",
              "-c:a:0", "aac", "-b:a:0", "256k", "-c:a:1", "copy", "-c:s", "mov_text", "-strict", "-2", "c.mp4"], "MKV: tasvir kodlanmaydi, muqova va rasm-subtitr olinmaydi")
        check(Repack.args(box, from: "a", to: "b") { _ in false } == nil && Repack.args([], from: "a", to: "b") == nil && Repack.streams(Data()).isEmpty, "MKV: Mac köra olmasa — yöq")
        func clock(_ v: String?) -> Bool { var t = Tools(); t.ffmpegVersion = v; return !t.chapterClock.isEmpty }
        check(clock("9.1") && clock("5.0.1") && clock("N-123456-gabc") && clock(nil) && !clock("4.4.6"), "boblar subtitr yonida yöqolmaydi: ffmpeg 5 dan boşlab aytiladi")
        check(Repack.args(box, from: "a", to: "c.mp4", clock: ["-movie_timescale", "1000"]) { _ in true }?.suffix(3) == ["-movie_timescale", "1000", "c.mp4"], "MKV: soat birligi fayl nomidan oldin")
        var h = Watch.Habits(); h.volume = 0.4; h.voice = "ru"; h.work.steady = true
        check((try? JSONDecoder().decode(Watch.Habits.self, from: JSONEncoder().encode(h))) == h, "odatlar saqlanib, qaytib öqiladi")

        print("== Pleyer: töxtagan joy, fayllar tartibi, yondagi subtitr")
        let mem = Places(key: nil)
        mem.put("a", 5, of: 1000)
        check(mem.share("a") == nil, "bir qarab qöyilgan video eslab qolinmaydi")
        mem.put("a", 400, of: 1000)
        check(mem.second("a") == 400 && mem.share("a") == 0.4, "töxtagan joyi")
        mem.put("a", 990, of: 1000)
        check(mem.second("a") == 0 && mem.share("a") == 1, "oxirigaça körilgani boşidan boşlanadi")
        mem.put("a", 3, of: 1000)
        check(mem.share("a") == 1, "körilgani körilgan bölib qoladi")
        mem.put("b", 300, of: 1000); mem.put("b", 2, of: 1000)
        check(mem.share("b") == nil, "boşiga qaytarilgani unutiladi")
        for i in 0..<450 { mem.put("n\(i)", 100, of: 1000) }
        check(mem.all.count == 400 && mem.all["n449"] != nil && mem.all["a"] == nil, "eng eskilari özi ketadi (\(mem.all.count))")
        let old = try? JSONDecoder().decode(Watch.Habits.self, from: Data(#"{"volume":0.3,"muted":true,"next":false,"wide":true,"work":{"steady":true,"voice":false},"voice":"ru","speed":9000000}"#.utf8))
        check(old?.volume == 0.3 && old?.next == false && old?.voice == "ru" && old?.work.steady == true && old?.letters == 1 && old?.left == false, "eski nusxadan qolgan sozlamalar yöqolmaydi")
        let dir = FileManager.default.temporaryDirectory.appending(path: "row-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for n in ["010 - Ön.mp4", "002 - Ikki.mp4", "001 - Bir.mp4", "Yolğiz.mp4", "003 - Qöşiq.mp3", "Yolğiz.en.srt", "Yolğiz.vtt", "Yolğiz 2.srt", "Yolğiz.part.en.srt"] { try? Data("x".utf8).write(to: dir.appending(path: n)) }
        func file(_ n: String) -> SavedFile { SavedFile(path: dir.path + "/" + n, key: nil)! }
        let near = CaptionTrack.beside(dir.appending(path: "Yolğiz.mp4"))
        check(near.map(\.language) == ["", "en"], "yonidagi subtitrlar: \(near.map(\.id))")
        let videos = ["Yolğiz.mp4", "010 - Ön.mp4", "001 - Bir.mp4", "002 - Ikki.mp4"].map(file), song = file("003 - Qöşiq.mp3")
        let lib = Library()
        lib.reload((videos + [song]).map { (path: $0.path, key: nil) })
        for _ in 0..<60 where !lib.ready { try? await Task.sleep(for: .milliseconds(50)) }
        check(lib.row(videos[1]).map(\.title) == ["Bir", "Ikki", "Ön"], "pleylist fayllari öz tartibida: \(lib.row(videos[1]).map(\.title))")
        check(lib.row(videos[0], among: [videos[0], song, videos[2]]) == [videos[0], videos[2]], "boşqa fayl: sahifadagi tartib, qöşiqlarsiz")
        check(lib.row(song).isEmpty, "yolğiz qöşiqqa hamroh yöq")
    }

    // MARK: Nothing stays behind

    /// A run of the app that fetches, keeps and then ends in one way or another.
    static func leaveTraces(_ how: String, _ site: String) async {
        Traces.begin()
        let lists = KeptLists(folder: Traces.file("Lists"))
        lists.keep("search|cats", [FoundVideo(link: "https://e.x/1")]); lists.settle()
        for n in 0..<30 { _ = try? await Pictures.session.data(from: URL(string: "\(site)/cover.jpg?\(n)")!) }
        // The engine: it has helpers, and writes as long as nobody stops it.
        let busy = "(while true; do mkdir -p \"$XDG_CACHE_HOME\"; date > \"$XDG_CACHE_HOME/$RANDOM\"; sleep 0.01; done) & wait"
        Task.detached { _ = try? await ProcessRunner.run(URL(fileURLWithPath: "/bin/sh"), ["-c", busy], environment: ToolLocator.environment) }
        try? await Task.sleep(for: .seconds(0.6))
        let size = (FileManager.default.enumerator(at: Traces.folder, includingPropertiesForKeys: [.fileSizeKey])?.allObjects as? [URL] ?? []).reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        // As an app with a name of its own: the Mac notes down whom it talks to, whoever asks.
        if let id = Bundle.main.bundleIdentifier {
            _ = try? await URLSession.shared.data(from: URL(string: "\(site)/cover.jpg")!)
            HTTPCookieStorage.shared.setCookie(HTTPCookie(properties: [.name: "a", .value: "b", .domain: "e.x", .path: "/", .expires: Date().addingTimeInterval(9e6)])!)
            for _ in 0..<80 where notes(id).count < 2 { try? await Task.sleep(for: .milliseconds(100)) }
            print("NOTES \(notes(id).joined(separator: " "))")
        }
        let t = Date()
        if how == "quit" { Traces.end() }
        print("\(Traces.folder.path)|\(size)|\(-t.timeIntervalSinceNow)")
        fflush(stdout)
        if how == "crash" { kill(getpid(), SIGKILL); while true { sleep(1) } }
        exit(0)
    }

    /// The Mac's own notes about this app.
    static func notes(_ id: String) -> [String] {
        let place = URL.libraryDirectory.appending(path: "HTTPStorages")
        return ["\(id).binarycookies", "\(id)/httpstorages.sqlite"].filter { FileManager.default.fileExists(atPath: place.appending(path: $0).path) }
    }

    @MainActor static func checkTraces(_ outDir: String) async {
        let fm = FileManager.default, me = URL(fileURLWithPath: CommandLine.arguments[0]), dir = URL(fileURLWithPath: outDir).appending(path: "site")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? Data((0..<60_000).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: dir.appending(path: "cover.jpg"))
        let port = 20_000 + Int(getpid()) % 20_000
        let site = Process()
        site.executableURL = URL(fileURLWithPath: "/usr/bin/python3"); site.arguments = ["-m", "http.server", "\(port)", "--bind", "127.0.0.1", "--directory", dir.path]
        site.standardOutput = FileHandle.nullDevice; site.standardError = FileHandle.nullDevice
        try? site.run()
        defer { site.terminate() }
        for _ in 0..<50 { if (try? await Traces.session.data(from: URL(string: "http://127.0.0.1:\(port)/")!)) != nil { break }; try? await Task.sleep(for: .milliseconds(100)) }

        func run(_ how: String) async -> (folder: URL, size: Int, time: Double)? {
            let r = try? await ProcessRunner.run(me, [outDir, "traces-run", how, "http://127.0.0.1:\(port)"])
            let p = (r?.stdoutString.trimmed ?? "").split(separator: "\n").last?.split(separator: "|") ?? []
            return p.count == 3 && p[0].hasPrefix("/") && p[0].contains("lumigrab-run-") ? (URL(fileURLWithPath: String(p[0])), Int(p[1]) ?? 0, Double(p[2]) ?? 9) : nil
        }
        func writers(_ f: URL) async -> Int {
            let r = try? await ProcessRunner.run(URL(fileURLWithPath: "/bin/ps"), ["-axEo", "command"])
            return (r?.stdoutString ?? "").split(separator: "\n").filter { $0.contains("XDG_CACHE_HOME=" + f.path) }.count
        }
        for how in ["quit", "exit"] {
            let r = await run(how)
            try? await Task.sleep(for: .seconds(0.5))
            check(r != nil && r!.size > 1_000_000 && !fm.fileExists(atPath: r!.folder.path), "\(how): ilova bilan birga hammasi ketdi (\(r?.size ?? 0) bayt, \(Int((r?.time ?? 0) * 1000)) ms)")
            if let r { let n = await writers(r.folder); check(n == 0, "\(how): orqada yozayotgan dastur qolmadi: \(n)") }
        }
        let r = await run("crash")
        check(r != nil && fm.fileExists(atPath: r!.folder.path), "öldirilgan dasturdan papka qoladi")
        if let r {
            _ = try? await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/pkill"), ["-f", "XDG_CACHE_HOME.*RANDOM"])
            try? await Task.sleep(for: .seconds(0.2))
            let mine = Traces.file("here")
            try? Data("x".utf8).write(to: mine)
            let other = fm.temporaryDirectory.appending(path: "lumigrab-notice-test.jpg"), strange = fm.temporaryDirectory.appending(path: "somebody-else-\(getpid())")
            try? Data("x".utf8).write(to: other); try? Data("x".utf8).write(to: strange)
            Traces.clear(fm.temporaryDirectory)
            check(!fm.fileExists(atPath: r.folder.path) && !fm.fileExists(atPath: other.path), "keyingi oçilişda u ham, eski versiyaning fayllari ham tozalanadi")
            check(fm.fileExists(atPath: mine.path) && fm.fileExists(atPath: strange.path), "işlab turgan dasturniki va begona fayllar tegilmaydi")
            try? fm.removeItem(at: strange)
        }
        check((try? fm.attributesOfItem(atPath: Traces.folder.path)[.posixPermissions] as? Int) == 0o700, "papkani faqat egasi köradi")

        let caches = URL(fileURLWithPath: outDir).appending(path: "caches")
        for name in ["Pictures/a", "Lists/b", "fsCachedData/c", "WebKit/d"] { let f = caches.appending(path: name); try? fm.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try? Data("x".utf8).write(to: f) }
        try? Data("x".utf8).write(to: caches.appending(path: "Cache.db"))
        Traces.clearOld(caches)
        check((try? fm.contentsOfDirectory(atPath: caches.path)) == ["WebKit"], "eski joydagi keşlar öçadi, boşqasi qoladi")

        // The Mac's notes: first with made-up files, then in an app that really has them.
        let net = URL(fileURLWithPath: outDir).appending(path: "net")
        for name in ["com.a.b/httpstorages.sqlite", "com.a.b/httpstorages.sqlite-wal", "com.a.b.binarycookies", "com.a.bc.binarycookies", "com.a.bc/httpstorages.sqlite"] { let f = net.appending(path: name); try? fm.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try? Data("x".utf8).write(to: f) }
        Traces.clearNotes(net, of: "com.a.b")
        check((try? fm.contentsOfDirectory(atPath: net.path).sorted()) == ["com.a.bc", "com.a.bc.binarycookies"], "Mac'ning shu ilova haqidagi yozuvlari öçadi, boşqasiniki qoladi")
        let id = "com.lumigrab.traces-test", app = URL(fileURLWithPath: outDir).appending(path: "T.app/Contents"), exe = app.appending(path: "MacOS/t")
        try? fm.createDirectory(at: exe.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: me, to: exe)
        try? Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>\(id)</string><key>CFBundleExecutable</key><string>t</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>".utf8).write(to: app.appending(path: "Info.plist"))
        for how in ["quit", "exit", "crash"] {
            let r = try? await ProcessRunner.run(exe, [outDir, "traces-run", how, "http://127.0.0.1:\(port)"]), had = (r?.stdoutString ?? "").split(separator: "\n").first { $0.hasPrefix("NOTES") } ?? "-"
            try? await Task.sleep(for: .seconds(1))
            let left = notes(id)
            if how == "crash" {
                _ = try? await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/pkill"), ["-f", "XDG_CACHE_HOME.*RANDOM"])
                check(!left.isEmpty, "öldirilgandan keyin qoladi: \(left)")
                _ = try? await ProcessRunner.run(exe, [outDir, "traces-run", "quit", "http://127.0.0.1:\(port)"])
                check(notes(id).isEmpty, "keyingi yurgizişdan keyin yöq: \(notes(id))")
            } else { check(had.contains("httpstorages") && left.isEmpty, "\(how): saytlar nomi va cookie ham ketdi; bor edi: \(had), qoldi: \(left)") }
        }

        // The real engine keeps what it remembers in the same folder.
        if fm.isExecutableFile(atPath: ToolLocator.engineExe.path) {
            let f = Traces.file("engine-cache"), r = try? await ProcessRunner.run(ToolLocator.engineExe, ["--rm-cache-dir"], environment: ToolLocator.environment)
            let said = (r?.stdoutString ?? "-") + (r?.stderr ?? "-")
            check(said.contains(f.path), "dvigatel ham şu papkaga yozadi: \(said.trimmed)")
        }
    }

    // MARK: The app's own questions to YouTube

    /// Answers instead of YouTube; nothing leaves the Mac.
    final class Fake: URLProtocol {
        nonisolated(unsafe) static var answer: (URLRequest, [String: Any]) -> (Int, String) = { _, _ in (404, "") }
        nonisolated(unsafe) static var asked: [String] = []
        static let lock = NSLock()
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            var body = Data()
            if let s = request.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 4096); while case let n = s.read(&b, maxLength: 4096), n > 0 { body.append(contentsOf: b[0..<n]) }; s.close() }
            let d = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
            Self.lock.lock(); Self.asked.append(request.url!.path + " " + ((d["query"] ?? d["continuation"] ?? d["browseId"] ?? d["url"]) as? String ?? "")); let (code, text) = Self.answer(request, d); Self.lock.unlock()
            if code == 0 { client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost)); return }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(text.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    static func videoItem(_ id: String, _ title: String, _ age: String?, by: String = "Somebody", channel: String? = "UCsomebody", length: String? = "1:02:03", style: String = "DEFAULT", starts: String? = nil) -> String {
        var v: [String: Any] = ["videoId": id, "title": ["runs": [["text": title]]], "thumbnail": ["thumbnails": [["url": "https://i.ytimg.com/vi/\(id)/hq720.jpg?small", "width": 360], ["url": "https://i.ytimg.com/vi/\(id)/hq720.jpg?large", "width": 720]]],
                                "ownerText": ["runs": [["text": by, "navigationEndpoint": channel.map { ["browseEndpoint": ["browseId": $0]] } ?? [:]]]], "thumbnailOverlays": [[:], ["thumbnailOverlayTimeStatusRenderer": ["style": style]]]]
        if let age { v["publishedTimeText"] = ["simpleText": age] }
        if let length { v["lengthText"] = ["simpleText": length] }
        if let starts { v["upcomingEventData"] = ["startTime": starts] }
        return String(decoding: try! JSONSerialization.data(withJSONObject: ["videoRenderer": v]), as: UTF8.self)
    }
    static func found(_ items: [String], next: String? = nil, first: Bool = true) -> String {
        let parts = "[{\"itemSectionRenderer\":{\"contents\":[" + items.joined(separator: ",") + "]}}" + (next.map { ",{\"continuationItemRenderer\":{\"continuationEndpoint\":{\"continuationCommand\":{\"token\":\"\($0)\"}}}}" } ?? "") + "]"
        return first ? "{\"contents\":{\"twoColumnSearchResultsRenderer\":{\"primaryContents\":{\"sectionListRenderer\":{\"contents\":\(parts)}}}}}"
            : "{\"onResponseReceivedCommands\":[{\"clickTrackingParams\":\"x\"},{\"appendContinuationItemsAction\":{\"continuationItems\":\(parts)}}]}"
    }

    @MainActor static func checkLine() async {
        let now = Date(timeIntervalSince1970: 1_798_800_000)
        func ago(_ t: String) -> Double? { YouTubeLine.date(t, now).map { now.timeIntervalSince($0) / 86400 } }
        check(ago("3 days ago").map { $0 >= 3 && $0 < 3.02 } == true && ago("Streamed 2 weeks ago").map { $0 >= 14 && $0 < 14.02 } == true && ago("1 year ago").map { $0 >= 365 && $0 < 365.1 } == true
              && ago("5 minutes ago").map { $0 < 0.005 } == true && ago("yesterday") == nil && ago("20K views") == nil, "videoning yoşi sözdan sanaga aylanadi")
        check(["1 day ago", "6 days ago", "1 month ago", "11 months ago", "1 year ago", "7 years ago"].allSatisfy { t in YouTubeLine.date(t, Date()).map { Fmt.ago($0).contains(t.split(separator: " ")[0]) || t.hasPrefix("1 ") } == true }, "va ekranda öşa son qaytadi")
        check(YouTubeLine.seconds("7:45") == 465 && YouTubeLine.seconds("1:02:03") == 3723 && YouTubeLine.seconds("LIVE") == nil && YouTubeLine.seconds("12") == nil, "uzunlik soniyaga aylanadi")

        let page = try? YouTubeLine.results(Data(found([videoItem("aaaaaaaaaaa", "One", "2 days ago"), videoItem("bbbbbbbbbbb", "Two", nil, by: "A and B", channel: nil, length: nil, style: "LIVE"),
                                                        videoItem("ccccccccccc", "Three", nil, length: nil, style: "UPCOMING", starts: "1798900000"), videoItem("ddddddddddd", "Short", "1 hour ago", style: "SHORTS"), "{\"adSlotRenderer\":{}}", videoItem("aaaaaaaaaaa", "One", nil)], next: "T2").utf8))
        let v = page?.videos ?? []
        check(v.map(\.title) == ["One", "Two", "Three", "Short"] && page?.next == "T2", "sahifadagi videolar tartibi bilan, takrorsiz, reklamasiz öqiladi")
        check(v.first?.link == "https://www.youtube.com/watch?v=aaaaaaaaaaa" && v.first?.key == "youtube aaaaaaaaaaa" && v.first?.historyKey == v.first?.key && v.first?.duration == 3723 && v.first?.channelLink == "https://www.youtube.com/channel/UCsomebody"
              && v.first?.cover?.query == "large", "har bir maydon dvigatel bergani bilan bir xil")
        check(v.count == 4 && v[1].channelLink == nil && Makers.shared.of(v[1]).channels.map(\.name) == ["A", "B"] && page?.live == ["youtube bbbbbbbbbbb"] && v[2].upcoming && v[2].date?.timeIntervalSince1970 == 1_798_900_000 && v[3].link.contains("/shorts/"), "jonli efir, kutilayotgan, qisqa va ikki muallifli video taniladi")
        check((try? YouTubeLine.results(Data("<html>".utf8))) == nil && (try? YouTubeLine.results(Data("{\"contents\":{}}".utf8))) == nil, "tuşunarsiz javob tan olinmaydi")

        func card(_ id: String, _ rows: String, _ badge: String, _ style: String = "THUMBNAIL_OVERLAY_BADGE_STYLE_DEFAULT") -> String {
            "{\"richItemRenderer\":{\"content\":{\"lockupViewModel\":{\"contentId\":\"\(id)\",\"contentType\":\"LOCKUP_CONTENT_TYPE_VIDEO\",\"contentImage\":{\"thumbnailViewModel\":{\"image\":{\"sources\":[{\"url\":\"https://i.ytimg.com/x.jpg\",\"width\":720}]},\"overlays\":[{\"thumbnailBottomOverlayViewModel\":{\"badges\":[{\"thumbnailBadgeViewModel\":{\"text\":\"\(badge)\",\"badgeStyle\":\"\(style)\"}}]}}]}},\"metadata\":{\"lockupMetadataViewModel\":{\"title\":{\"content\":\"Title \(id)\"},\"metadata\":{\"contentMetadataViewModel\":{\"metadataRows\":[\(rows)]}}}}}}}}"
        }
        func row(_ p: String...) -> String { "{\"metadataParts\":[" + p.map { "{\"text\":{\"content\":\"\($0)\"}}" }.joined(separator: ",") + "]}" }
        let channel = "{\"contents\":{\"twoColumnBrowseResultsRenderer\":{\"tabs\":[{\"tabRenderer\":{}},{\"tabRenderer\":{\"content\":{\"richGridRenderer\":{\"contents\":[" + [card("aaaaaaaaaaa", row("20K views", "10 days ago"), "10:31"), card("bbbbbbbbbbb", row("Me and You") + "," + row("5K views", "1 year ago"), "0:25"),
            card("ccccccccccc", row("12 watching"), "LIVE", "THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE"), card("ddddddddddd", row("3 waiting", "Scheduled for 1/5/27, 6:00 PM"), "UPCOMING")].joined(separator: ",") + "]}}}}]}},\"metadata\":{\"channelMetadataRenderer\":{\"title\":\"Me\",\"externalId\":\"UCme\",\"avatar\":{\"thumbnails\":[{\"url\":\"https://yt3.googleusercontent.com/a=s900-c\",\"width\":900}]}}},\"header\":{\"pageHeaderRenderer\":{\"content\":{\"pageHeaderViewModel\":{\"metadata\":{\"contentMetadataViewModel\":{\"metadataRows\":["
            + row("@me") + "," + row("579K subscribers", "300 videos") + "]}}}}}}}"
        let c = try? YouTubeLine.videos(Data(channel.utf8), of: nil), w = c?.videos ?? []
        check(c?.owner?.name == "Me" && c?.owner?.followers == 579_000 && c?.owner?.link == "https://www.youtube.com/channel/UCme" && c?.owner?.picture != nil, "kanalning nomi, rasmi va kuzatuvçilari birinçi sahifadan olinadi")
        check(w.count == 4 && w[0].duration == 631 && w[0].channel == "Me" && w[0].channelLink != nil && w[1].channel == "Me and You" && w[1].channelLink == nil && c?.live == ["youtube ccccccccccc"] && w[3].upcoming && !w[0].upcoming, "kanal sahifasidagi kartalar ham öqiladi")

        // The questions themselves.
        YouTubeLine.isOn = true
        let was = YouTubeLine.session, pauses = YouTubeLine.pauses
        YouTubeLine.session = YouTubeLine.make { $0.protocolClasses = [Fake.self] }
        YouTubeLine.pauses = [0.05, 0.05]
        defer { YouTubeLine.isOn = false; YouTubeLine.session = was; YouTubeLine.pauses = pauses }
        func ids(_ n: Int, _ from: Int = 0) -> [String] { (from..<from + n).map { String(format: "v%010d", $0) } }
        var calls = 0
        Fake.answer = { r, d in
            calls += 1
            if d["continuation"] as? String == "T2" { return (200, found(ids(20, 20).map { videoItem($0, $0, "3 days ago") }, first: false)) }
            return (200, found(ids(20).map { videoItem($0, $0, "2 days ago") }, next: "T2"))
        }
        let pages = YouTubeLine.Pages(Finder.search("soz"))!
        let one = try? await pages.more(), two = try? await pages.more(), three = try? await pages.more()
        check(one?.videos.count == 20 && two?.videos.first?.key == "youtube v0000000020" && three == nil && calls == 2, "qidiruv sahifama-sahifa boradi va oxirida töxtaydi")

        calls = 0
        Fake.answer = { _, _ in calls += 1; return calls < 3 ? (0, "") : (200, found([videoItem("aaaaaaaaaaa", "One", nil)])) }
        check((try? await YouTubeLine.Pages(Finder.search("x"))!.more())?.videos.count == 1 && calls == 3, "uzilgan sörov özi qaytariladi")
        calls = 0
        Fake.answer = { _, _ in calls += 1; return (0, "") }
        var said = ""
        do { _ = try await YouTubeLine.Pages(Finder.search("x"))!.more() } catch { said = error.localizedDescription }
        check(calls == 3 && said.hasPrefix(L("yt.net")), "uç marta ham bölmasa, internet aybdorligi aytiladi")
        calls = 0
        Fake.answer = { r, _ in calls += 1; return r.value(forHTTPHeaderField: "X-Goog-FieldMask") != nil ? (400, "") : (200, found([videoItem("aaaaaaaaaaa", "One", nil)])) }
        check((try? await YouTubeLine.Pages(Finder.search("x"))!.more())?.videos.count == 1 && calls == 2, "niqob rad etilsa, butun javob söraladi")

        // Another shape: the engine goes on where the line has ended.
        Fake.answer = { _, d in d["continuation"] == nil ? (200, found(ids(20).map { videoItem($0, $0, nil) }, next: "T2")) : (200, "<html>") }
        var opened = -1
        let p = YouTubeLine.Pages(Finder.search("x"))!
        let list = LongList<FoundVideo>(read: { Finder.video($0, channel: (nil, nil)) }, straight: { try await p.more()?.videos }, open: { from in opened = from; throw AppModel.EngineError(text: "engine") })
        func rest() async { for _ in 0..<100 where list.isBusy { try? await Task.sleep(for: .milliseconds(20)) } }
        list.more(); await rest()
        let got = list.items.count
        list.more(); await rest()
        check(got == 20 && opened == 17 && list.items.count == 20 && list.error == "engine", "javob tuşunarsiz bölsa, dvigatel öşa joydan davom etadi: \(got) \(opened)")

        // A topic: many questions at once, and one that never answers holds nobody up.
        Fake.asked = []
        Fake.answer = { _, d in
            let q = d["query"] as? String ?? ""
            return q == "w3" ? (404, "") : (200, found((0..<3).map { videoItem(String(format: "%@%08d", q + "x", $0), q, "\($0 + 1) days ago") }))
        }
        let straight = TopicFeed.Straight(), words = (0..<14).map { "w\($0)" }.filter { $0.count == 2 }
        let all = (try? await straight.look(words.map { Finder.results($0, "EgQIAxAB") }, 1...40)) ?? []
        check(Set(all.map(\.order)) == Set(0..<words.count).subtracting([3]) && all.filter { $0.order == 0 }.map(\.place) == [1, 2, 3], "mavzuning hamma tillari birga söraladi, yiqilgani qolganini töxtatmaydi")
        _ = try? await straight.look([Finder.results("w0", "EgQIAxAB")], 41...80)
        check(Fake.asked.filter { $0.hasSuffix(" w0") }.count == 1, "bir sahifa ikki marta söralmaydi")
        Fake.answer = { _, _ in (200, "<html>") }
        var strange = false
        do { _ = try await TopicFeed.Straight().look([Finder.results("z", "EgQIAxAB")], 1...20) } catch { strange = error is YouTubeLine.Strange }
        check(strange, "hammasi tuşunarsiz bölsa, iş dvigatelga qoladi")

        // A channel by its handle, and the names in another language.
        Fake.answer = { r, d in r.url!.path.hasSuffix("resolve_url") ? (200, "{\"endpoint\":{\"browseEndpoint\":{\"browseId\":\"UCme\"}}}") : d["browseId"] as? String == "UCme" ? (200, channel) : (404, "") }
        let me = try? await YouTubeLine.channel("https://www.youtube.com/@me")
        check(me?.name == "Me" && me?.videos.count == 4, "@nomli kanal ham topiladi")
        Fake.answer = { _, _ in (200, "{\"contents\":{\"a\":[{\"lockupViewModel\":{\"contentId\":\"x1\",\"metadata\":{\"lockupMetadataViewModel\":{\"title\":{\"content\":\"Nomi\"}}}}},{\"playlistVideoRenderer\":{\"videoId\":\"x2\",\"title\":{\"runs\":[{\"text\":\"Ikki\"}]}}}]}}") }
        check((try? await YouTubeLine.names(inList: "TL", "uz")) == ["x1": "Nomi", "x2": "Ikki"], "tarjima nomlari öqiladi")

        // The engine learns what the app adds to it, and only the app's own engine does.
        var tools = Tools(); tools.ytdlp = ToolLocator.engineExe; tools.ytdlpVersion = "2026.11.23"
        let added = URL(fileURLWithPath: "/app/engine-plugins")
        func extra() -> Bool { YTDLP.commonArgs(DownloadOptions(), tools: tools, session: nil, plugins: added).contains(added.path) }
        let own = extra()
        tools.ytdlpVersion = "2024.12.01"; let early = extra()
        tools.ytdlpVersion = "2026.11.23"; tools.ytdlp = URL(fileURLWithPath: "/opt/homebrew/bin/yt-dlp"); let other = extra()
        check(own && !early && !other, "qöşimça faqat ilovaning öz dvigateliga beriladi")

        // What is kept for the next time.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lumigrab-kept-\(UUID().uuidString)")
        let kept = KeptLists(folder: folder)
        kept.keep("search|a", (0..<60).map { var f = FoundVideo(link: "https://www.youtube.com/watch?v=" + String(format: "k%010d", $0)); f.title = "\($0)"; return f })
        kept.keep("later", [FoundVideo(link: "https://e.x/1")], own: true)
        kept.settle()
        check(kept.read("search|a").count == KeptLists.length && kept.read("search|a").first?.title == "0" && kept.read("search|b").isEmpty && kept.read("later").isEmpty && kept.read("later", own: true).count == 1, "röyxatlar diskdan qaytadi")
        check(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).allSatisfy { !$0.contains("search") && !$0.contains("later") }, "fayl nomida nima qidirilgani körinmaydi")
        kept.forgetOwn(); kept.keep("search|a", [FoundVideo]()); kept.settle()
        check(kept.read("later", own: true).isEmpty && kept.read("search|a").isEmpty, "hisobdan çiqilsa, uniki öçadi")
        try? FileManager.default.removeItem(at: folder)
    }

    /// Who a video is by, the groups of topics, and what the account has.
    @MainActor
    static func checkMakers() async {
        print("== Video kimniki, mavzular, obunalar")
        check(Makers.names(in: "Xamdam Sobirov and Muzalar") == (["Xamdam Sobirov", "Muzalar"], 0) , "ikki kanal ikki nomga ajraladi")
        check(Makers.names(in: "DUNYO OVOZI and 2 more") == (["DUNYO OVOZI"], 2), "uçta va undan köpida sanoq aytiladi")
        check(Makers.names(in: "Rock and Roll and Blues") == (["Rock and Roll and Blues"], 0) && Makers.names(in: "Alone") == (["Alone"], 0), "qayerdan kesişni bilib bölmasa, nom butun qoladi")
        check(Makers.count("\u{200E}⁨@sauce⁩ • ⁨6.78M subscribers⁩") == 6_780_000 && Makers.count("246K subscribers") == 246_000 && Makers.count("1,234 subscribers") == 1234 && Makers.count("1 subscriber") == 1 && Makers.count("@x") == nil, "obunaçilar soni öqiladi")
        var v = FoundVideo(link: "https://www.youtube.com/watch?v=aaaaaaaaaaa")
        v.channel = "Salt and Pepper"; v.channelLink = "https://www.youtube.com/channel/UCsalt"
        check(Makers.shared.of(v).channels.map(\.name) == ["Salt and Pepper"], "havolasi bor nom — bitta kanal")
        v.channelLink = nil
        check(Makers.shared.of(v).channels.count == 2, "havolasiz nom — ikki kanal")
        v.link = "https://vimeo.com/1"
        check(Makers.shared.of(v).channels.count == 1, "boşqa saytda nom kesilmaydi")
        check(Makers.read(Data("{}".utf8)).isEmpty && Makers.read(Data("<html>".utf8)).isEmpty, "tuşunarsiz javobdan kanal çiqmaydi")
        // YouTube's own answers, when they are at hand.
        if let folder = ProcessInfo.processInfo.environment["NEXT_FOLDER"], let two = try? Data(contentsOf: URL(fileURLWithPath: folder + "/next-brhfDfLdDZ8.json")), let one = try? Data(contentsOf: URL(fileURLWithPath: folder + "/next-jNQXAC9IVRw.json")) {
            let a = Makers.read(two), b = Makers.read(one)
            check(a.map(\.link) == ["https://www.youtube.com/channel/UC2EiGVmCeD79l_vZ204DUSw", "https://www.youtube.com/channel/UCbguawtJlHjxXzdAskubQVg"] && a.map(\.name) == ["Sauce +", "William Osman 2"], "haqiqiy javob: ikki kanal \(a.map(\.name))")
            check(a.allSatisfy { $0.picture != nil && ($0.followers ?? 0) > 1000 }, "ikkalasining rasmi va obunaçilari \(a.map { $0.followers ?? 0 })")
            check(b.map(\.link) == ["https://www.youtube.com/channel/UC4QobU6STFB0P71PMvOGN5A"] && b[0].picture != nil && (b[0].followers ?? 0) > 1_000_000, "haqiqiy javob: bitta kanal \(b.map(\.name)) \(b.first?.followers ?? 0)")
        }
        let info = VideoInfo(json: ["id": "bbbbbbbbbbb", "extractor_key": "Youtube", "title": "x", "channel": "A", "channel_url": "https://www.youtube.com/channel/UCa", "creators": ["A", "B"]])
        Makers.shared.looked(info)
        var w = FoundVideo(link: "https://www.youtube.com/watch?v=bbbbbbbbbbb"); w.historyKey = info.historyKey
        check(Makers.shared.of(w).channels.map(\.name) == ["A", "B"] && Makers.shared.of(w).channels[0].link.hasSuffix("UCa"), "yaqindan körilgan videoda hammasining nomi bor")
        Makers.shared.forget()

        for g in TopicWords.groups { check(g.parts.count >= 12 && g.parts.allSatisfy { $0.words.count == TopicWords.languages.count && !$0.words.contains("") }, "\(g.id): \(g.parts.count) bölim, har biri \(TopicWords.languages.count) tilda") }
        for code in ["en", "uz"] {
            Localizer.shared.override = code
            check(Topic.all.allSatisfy { t in Set(t.parts.map(\.name)).count == t.parts.count && t.parts.allSatisfy { !$0.name.contains("tp.") && !$0.name.contains("topic.") } }, "\(code): har bölimning öz nomi bor")
        }
        Localizer.shared.override = nil
        // Every language has its country.
        for (code, here, want) in [("uz", "US", "UZ"), ("ru", "UZ", "RU"), ("tr", "UZ", "TR"), ("en", "UZ", "US"), ("en", "GB", "GB"), ("de", "AT", "AT"), ("es", "MX", "ES"), ("es-419", "UZ", "MX"), ("es-419", "AR", "AR"),
                                   ("pt-BR", "UZ", "BR"), ("pt-PT", "BR", "PT"), ("ar", "UZ", "EG"), ("ar", "SA", "SA"), ("no", "UZ", "NO"), ("zh-Hans", "UZ", "CN"), ("zh-Hant", "CN", "TW"), ("ko", "UZ", "KR"), ("uk", "RU", "UA")] {
            check(Country.region(of: code, here: here) == want, "\(code) (Mac: \(here)) → \(Country.region(of: code, here: here))")
        }
        let alone = Localizer.languages.filter { l in let n = Country.name(in: l.code); return n.count < 2 || n == Country.region(of: l.code) }
        check(alone.isEmpty && Country.name(in: "uz") == "Özbekiston" && Country.name(in: "ru") == "Россия", "37 tilning hammasida davlat nomi bor: \(Localizer.languages.prefix(9).map { Country.name(in: $0.code) })")
        let country = Topic.all[0].parts[1]
        check(country.searches(in: "uz")[0] == "O'zbekiston yangiliklari" && country.searches(in: "uz")[1] == "Uzbekistan news" && country.searches(in: "ru")[0] == "Россия новости" && country.searches(in: "ru").contains("Rossiya yangiliklari"), "davlat yangiliklari hamma tilda: \(country.searches(in: "uz").prefix(4))")
        check(Topic.all[2].parts[1].searches(in: "pt-BR").first == "espaço universo" && Topic.all[2].parts[1].searches(in: "uz").count == 12, "öz tili birinçi, keyin qolganlari")

        // The newest first, and what stands on the screen stays in its place.
        func aged(_ id: String, _ hours: Double?, _ place: Int = 1, _ order: Int = 0) -> TopicFeed.Found { var v = FoundVideo(link: "https://e.x/" + id); v.date = hours.map { Date().addingTimeInterval(-$0 * 3600 - 30) }; return .init(video: v, place: place, order: order) }
        func ids(_ v: [FoundVideo]?) -> String { v.map { $0.map { String($0.link.suffix(1)) }.joined() } ?? "nil" }
        check(ids(TopicFeed.inOrder([aged("a", nil), aged("b", 100, 2, 0), aged("c", 101, 1, 1), aged("d", 99, 1, 0), aged("e", 3.5), aged("f", 2)]).map(\.video)) == "fedcba", "yangilari tepada, bir kunliklardan har tilning eng yaxşisi oldin")
        let pages: [String: [TopicFeed.Found]] = ["EgQIAxAB": [aged("a", 50), aged("b", 5)], "EgQIBBAB": [aged("c", 400), aged("d", 30), aged("b", 5), aged("e", 200)], "EgQIBRAB": [], "EgIQAQ%3D%3D": [aged("f", 90_000), aged("a", 50)]]
        var seen: [String] = []
        let tape = TopicFeed(["x"], daily: false) { p, places in seen.append("\(places)"); return places.lowerBound > 60 ? [] : pages.first { p[0].hasSuffix($0.key) }?.value ?? [] }
        var got: [String] = []
        for _ in 0..<6 { got.append(ids(try? await tape.next())) }
        check(got.prefix(4) == ["ba", "ec", "", "bdaf"] && got[4] == "nil" && seen.prefix(5) == ["1...20", "1...40", "1...40", "1...60", "61...120"], "hafta, oy, yil, qolgani; keçikkanlar oxirida: \(got) \(seen)")
        check(Finder.results("o'zbekiston & yangilik+", "EgQIAxAB") == "https://www.youtube.com/results?search_query=o'zbekiston%20%26%20yangilik%2B&sp=EgQIAxAB" && Finder.channelsPage("a").hasSuffix("&sp=EgIQAg%3D%3D"), Finder.results("o'zbekiston & yangilik+", "EgQIAxAB"))
        check(Finder.signed(["-j", "--", "x"], URL(fileURLWithPath: "/c.txt")) == ["-j", "--cookies", "/c.txt", "--", "x"] && Finder.signed(["-j", "--", "x"], nil) == ["-j", "--", "x"], "hisob cookie'si faqat berilganda qöşiladi")
        check(Fmt.link("https://www.youtube.com/watch?v=aaaaaaaaaaa&t=5") == "youtu.be/aaaaaaaaaaa" && Fmt.link("https://www.vimeo.com/12?x=1") == "vimeo.com/12?x=1" && Fmt.link("/tmp/a.mp4") == nil, "havola qisqa körinadi")

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("lumigrab-subs-\(UUID().uuidString).json")
        let s = Subscriptions(file: file), c = Channel(link: "https://www.youtube.com/channel/UCa", name: "A")
        s.take([c]); s.take([])
        let mode = ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.posixPermissions] as? Int) ?? 0
        check(s.channels == [c] && Subscriptions(file: file).channels == [c] && mode == 0o600, "obunalar saqlanadi, faqat egasi öqiydi, böş javob ularni öçirmaydi")
        s.forget()
        check(s.channels.isEmpty && !FileManager.default.fileExists(atPath: file.path), "çiqilganda röyxat ham öçadi")

        // The account's list keeps its own order, whatever the dates look like, and a video isn't there twice.
        func video(_ n: Int, _ days: Double?) -> FoundVideo { var v = FoundVideo(link: "https://e.x/\(n)"); v.date = days.map { Date().addingTimeInterval(-$0 * 86_400) }; return v }
        let mine = News.Run(link: "a", videos: [video(1, 1), video(2, 9)], turns: [0, 0], goesOn: false)
        let feed = News.Run(link: "f", videos: [video(3, 0), video(4, nil), video(1, 1), video(5, 3), video(6, 2)], turns: [0, 0, 0, 0, 0], certain: true, goesOn: false)
        let order = News([mine, feed]).videos.compactMap { Int($0.link.suffix(1)) }
        check(order.count == 6 && Set(order).count == 6 && order.filter { [3, 4, 5, 6].contains($0) } == [3, 4, 5, 6] && order.last == 2, "obunalar tasmasi öz tartibida, takrorsiz \(order)")
    }

    @MainActor
    static func checkLogic(_ dir: String) {
        print("== Yöq video va uzilgan aloqa")
        let gone = "ERROR: [youtube] xxxxxxxxxxx: This video is unavailable"
        let t = DownloadTask(url: "https://e.x/1", title: "", thumbnail: nil, summary: "", options: DownloadOptions(), manualSpec: nil, isPlaylist: false, formatKinds: [:])
        for l in ["ERROR: timed out", "↻ retry 1 in 5 s", "▶ download --socket-timeout 20", "[youtube] x: Downloading webpage", gone] { t.appendLog(l) }
        check(Array(t.answer) == ["[youtube] x: Downloading webpage", gone], "xato dvigatelning öz gapidan öqiladi, buyruqdan emas")
        check(YTDLP.failureKind(t.answer.joined(separator: "\n")) == .permanent && YTDLP.friendlyError(gone).hasPrefix(L("yt.unavailable")), "yöq video — uzilgan aloqa emas")
        check(YTDLP.failureKind("ERROR: Unable to download webpage: <urlopen error timed out>") == .network, "uzilgan aloqa — uzilgan aloqa")
        print("== Tanlov")
        var c = PlaylistChoice(count: 5)
        check(c.chosen == [0, 1, 2, 3, 4], "boşida hammasi tanlangan")
        c.downloaded = [1, 3]
        check(c.chosen == [0, 2, 4], "avval yuklanganlar tuşib qoladi")
        c.set([1], to: true); c.set([0], to: false)
        check(c.chosen == [1, 2, 4], "qölda belgilangani ustun")
        c.downloaded = []
        check(c.chosen == [1, 2, 3, 4], "sifat özgarganda yuklanganlar qaytadi, qölda olingani olinganiça qoladi")
        c.downloaded = [1, 3]; c.skipDownloaded = false
        check(c.chosen == [1, 2, 3, 4], "ötkaziş öçiq bölsa yuklanganlar ham tanlanadi")
        c.set(0..<5, to: false); check(c.chosenCount == 0, "heç biri")
        c.skipDownloaded = true; c.set(0..<5, to: true); check(c.chosenCount == 5, "hammasi")

        print("== Röyxatdan ajratiş")
        func video(_ id: String) -> [String: Any] { ["_type": "url", "ie_key": "Youtube", "id": id, "url": "https://x/" + id, "title": id, "thumbnails": [["url": "u"]]] }
        let nested: [String: Any] = ["_type": "playlist", "title": "Kanal", "webpage_url": "https://x", "playlist_count": 2, "entries": [
            ["_type": "playlist", "title": "Kanal - Videos", "webpage_url": "https://x/videos", "requested_entries": [1, 2, 3], "entries": [video("a"), NSNull(), video("b")]] as [String: Any],
            ["_type": "playlist", "title": "Kanal - Shorts", "entries": [video("c"), video("d")]] as [String: Any]]]
        let data = try! JSONSerialization.data(withJSONObject: nested)
        let info = VideoInfo(json: nested)
        check(info.entries.map(\.title) == ["a", "b", "c", "d"] && info.entries.map(\.number) == [1, 3, 1, 2] && info.playlistCount == 4,
              "kanal bölimlari bitta röyxatga yoyiladi, raqamlar saqlanadi")
        check(info.entries[0].historyKey == "youtube a" && info.entries[2].group == "Kanal - Shorts", "kalit va bölim nomi")
        let pick = PlaylistPick(analysis: data, chosen: [1, 3])
        let root = pick.flatMap { try? JSONSerialization.jsonObject(with: Data($0.json.utf8)) as? [String: Any] }
        let lists = root?["entries"] as? [[String: Any]]
        let shape = lists?.map { ($0["entries"] as? [Any] ?? []).map { ($0 as? [String: Any])?["id"] as? String ?? "-" }.joined() }
        check(pick?.count == 2 && shape == ["--b", "-d"], "faqat tanlanganlar qoladi: \(shape ?? [])")
        check(root?["webpage_url"] == nil && lists?.allSatisfy { $0["webpage_url"] == nil && $0["requested_entries"] == nil } == true,
              "butun kanalga qaytadigan havola qolmaydi")
        check(PlaylistPick(analysis: data, chosen: []) == nil && PlaylistPick(analysis: data, chosen: [9]) == nil, "böş yoki notöğri tanlov rad etiladi")

        print("== Yuklanganlar tarixi")
        let store = URL(fileURLWithPath: dir + "/history-test.json"), film = dir + "/film.mkv"
        try? FileManager.default.removeItem(at: store)
        FileManager.default.createFile(atPath: film, contents: Data("x".utf8))
        var o = DownloadOptions(); o.quality = .p1080
        let hd = o.variant(manualSpec: nil)
        o.quality = .p2160; let uhd = o.variant(manualSpec: nil)
        o.mode = .audioOnly; let mp3 = o.variant(manualSpec: nil)
        let h = DownloadHistory(store: store)
        check(h.isNew, "tarix hali yöq")
        h.record([(key: "youtube a", path: film)], hd)
        let again = DownloadHistory(store: store)
        check(!again.isNew && again.file("youtube a", hd) == film, "diskdan qayta öqiladi")
        check(again.file("youtube a", uhd) == nil && again.file("youtube a", mp3) == nil, "1080p bor — 4K va MP3 yöq deb hisoblanadi")
        check(again.keys(hd) == ["youtube a"] && again.keys(uhd).isEmpty, "sifat böyiça röyxat")
        try? FileManager.default.removeItem(atPath: film)
        check(again.file("youtube a", hd) == nil, "fayl öçirilgan bölsa — yuklanmagan")
        check(DownloadHistory.youtubeKey(fileName: "A [B] [dQw4w9WgXcQ] [1080p H.264].mp4") == "youtube dQw4w9WgXcQ"
              && DownloadHistory.youtubeKey(fileName: "A [dQw4w9WgXcQ].mp3") == "youtube dQw4w9WgXcQ"
              && DownloadHistory.youtubeKey(fileName: "Oddiy fayl.mp4") == nil, "eski fayl nomidan id")
        try? FileManager.default.removeItem(at: store)

        print("== Tezlik")
        let f = URL(fileURLWithPath: "/tmp/x")
        func args(_ limit: Int) -> [String] {
            YTDLP.downloadArgs(url: "u", o: DownloadOptions(), manualSpec: nil, isPlaylist: false, tools: Tools(), printFile: f, speedLimit: limit)
        }
        check(args(0).contains("-N") && !args(0).contains("--limit-rate"), "çegarasiz: parallel bölaklar bor")
        check(!args(2_000_000).contains("-N") && args(2_000_000).contains("2000000"), "çegara bilan: bitta oqim")
        checkParts()
        checkLinks()
    }

    /// A part of a video and the language of the sound: what is asked from the engine and how the file is named.
    @MainActor
    static func checkParts() {
        print("== Vaqt")
        let times: [(String, Double?)] = [("90", 90), ("12:30", 750), ("12.30", 750), ("1:02:03", 3723), ("0:00", 0), ("1:75", nil), ("", nil), ("a:10", nil), ("1::2", nil), ("1:2:3:4", nil)]
        check(times.allSatisfy { ClipTime.parse($0.0) == $0.1 }, "vaqt töğri öqiladi: " + times.map { "\($0.0)=\(ClipTime.parse($0.0).map { "\(Int($0))" } ?? "-")" }.joined(separator: " "))
        let c = ClipRange(start: 750, end: 790)
        check(c.title == "12:30 – 13:10" && c.fileLabel == "12.30-13.10", "\(c.title) → [\(c.fileLabel)]")
        check(c.inside(3600) == c && c.inside(760) == ClipRange(start: 750, end: 760) && c.inside(100) == ClipRange(start: 99, end: 100), "video uzunligidan çiqmaydi")
        check(ClipRange(start: 0, end: 100).inside(100.4) == nil && ClipRange(start: 50, end: 20).inside(100) == ClipRange(start: 50, end: 100), "butun video — qism emas; boşi oxiridan keyin bölsa — oxirigaça")

        print("== Qism va til: buyruq")
        let f = URL(fileURLWithPath: "/tmp/x")
        var o = DownloadOptions()
        o.subtitles = true; o.sponsorBlock = true
        func args(list: Bool = false, from: Double? = nil) -> [String] {
            YTDLP.downloadArgs(url: "u", o: o, manualSpec: nil, isPlaylist: list, tools: Tools(), printFile: f, cutFrom: from)
        }
        func format() -> String { let a = args(); return a[a.firstIndex(of: "-f")! + 1] }
        let plain = args()
        check(format() == "bv*+ba/b/bv*+ba/b" && plain.contains("--embed-chapters") && plain.contains("--write-subs") && !plain.contains("--download-sections"), "odatda hammasi avvalgidek: \(format())")
        o.clip = c
        check(args().contains("*750.000-790.000") && args(from: 748.5).contains("*748.500-790.000"), "qism toza kadrdan boşlanadi")
        check(args().contains("--no-embed-chapters") && !args().contains("--write-subs") && !args().contains("--sponsorblock-remove"), "butun video vaqtiga boğliq narsalar qismga qöyilmaydi")
        check(!args(list: true).contains("--download-sections"), "pleylistga ta'sir qilmaydi")
        o.clip = nil; o.audioLanguage = "ru"
        check(format() == "bv+ba[language=ru]/b[language=ru]/bv*+ba/b/bv*+ba/b", "video + rusça ovoz: \(format())")
        o.hdrMode = .hdrOnly
        check(format() == "bv[dynamic_range!=SDR]+ba[language=ru]/b[dynamic_range!=SDR][language=ru]/bv*[dynamic_range!=SDR]+ba/b[dynamic_range!=SDR]", "HDR bilan birga")
        o.hdrMode = .auto; o.mode = .audioOnly
        check(format() == "ba[language=ru]/ba/b", "faqat ovoz: \(format())")
        o.audioLanguage = "ru]/x"
        check(o.wantedLanguage == nil && format() == "ba/b", "buzuq til kodi buyruqqa tuşmaydi")
        o.audioLanguage = "ru"; o.mode = .videoOnly
        check(o.wantedLanguage == nil, "ovozsiz videoda til yöq")

        print("== Yuklaşda ham tizim tili, bölmasa asl ovoz")
        o = DownloadOptions(); o.audioLanguage = ""
        MacLanguages.told = ["ru-UZ", "fr-FR"]
        let russian = ["[language=ru-UZ]", "[language~='^ru(-|$)']"]
        check(o.soundFilters == russian && format() == "bv+ba\(russian[0])/bv+ba\(russian[1])/bv*+ba/b/bv*+ba/b", "tizim tili, keyin asl: \(format())")
        check(o.variant(manualSpec: nil) == { MacLanguages.told = []; defer { MacLanguages.told = ["ru-UZ", "fr-FR"] }; return o.variant(manualSpec: nil) }(), "eski tarix öz kuçida")
        o.mode = .audioOnly
        check(format() == "ba\(russian[0])/ba\(russian[1])/ba/b", "faqat ovoz ham: \(format())")
        o.audioLanguage = DownloadOptions.original
        check(o.soundFilters.isEmpty && o.wantedLanguage == nil && format() == "ba/b", "«Asl til» tanlansa, tizim tiliga qaralmaydi")
        o.audioLanguage = "de"
        check(o.soundFilters == ["[language=de]"], "qölda tanlangan til ustun")
        o.audioLanguage = ""; o.mode = .videoOnly
        check(o.soundFilters.isEmpty, "ovozsiz videoda til qidirilmaydi")
        for (mac, want) in [("zh-Hans-CN", ["[language=zh-Hans-CN]", "[language=zh-Hans]", "[language=zh-CN]", "[language=zh]"]), ("he", ["[language~='^he(-|$)']", "[language~='^iw(-|$)']"]), ("ru]/x", [])] {
            MacLanguages.told = [mac]
            check(MacLanguages.filters == want, "\(mac): \(MacLanguages.filters)")
        }
        MacLanguages.told = []

        print("== Qism va til: fayl nomi va tarix")
        o = DownloadOptions()
        let whole = o.variant(manualSpec: nil), name = YTDLP.fileLabel(o).template
        o.clip = c
        let part = o.variant(manualSpec: nil)
        check(YTDLP.fileLabel(o).template == name + " [12.30-13.10]" && part != whole, "qism butun videoning örnini egallamaydi")
        o.clip = nil; o.audioLanguage = "ru"
        check(YTDLP.fileLabel(o).template == name + "%(language& [{}]|)s" && o.variant(manualSpec: nil) != whole, "til fayl nomida")
        let kept = try! JSONEncoder().encode(o)
        check(DownloadOptions.decodeLenient(kept) == o && DownloadOptions.decodeLenient(Data("{}".utf8)) == DownloadOptions(), "eski sozlamalar öqiladi")

        print("== Yuklovçi aytadigan progress")
        let p = ClipProgress("frame=  510 fps=0.0 q=-1.0 size=     858KiB time=00:01:14.02 bitrate= 501.3kbits/s speed=57.2x elapsed=0:00:00.24")
        check(p.map { abs($0.seconds - 74.02) < 0.01 && $0.bytes == 858 * 1024 } == true && ClipProgress("[download] time=1") == nil, "ffmpeg qatori tuşuniladi")

        print("== Taxmin")
        func fmt(_ id: String, _ v: String, _ a: String, _ h: Int?, _ lang: String?, _ size: Int) -> [String: Any] {
            var d: [String: Any] = ["format_id": id, "ext": "mp4", "vcodec": v, "acodec": a, "filesize": size, "url": "https://x/\(id)"]
            if let h { d["height"] = h; d["width"] = h * 16 / 9 }
            if let lang { d["language"] = lang; d["language_preference"] = lang == "en" ? 10 : -1 }
            return d
        }
        let info = VideoInfo(json: ["id": "a", "title": "A", "duration": 100, "chapters": [["start_time": 0, "end_time": 40, "title": "One"], ["start_time": 40, "end_time": 100]],
                                    "formats": [fmt("v", "avc1", "none", 1080, nil, 1000), fmt("m", "avc1", "mp4a", 2160, "en", 9000), fmt("en", "none", "opus", nil, "en", 100), fmt("ru", "none", "opus", nil, "ru", 100)]])
        o = DownloadOptions()
        check(FormatPredictor.choose(info, o, manual: "").video?.id == "m", "tilsiz: eng yuqorisi")
        for (mac, video, sound) in [("ru-UZ", "v", "ru"), ("en-GB", "v", "en"), ("uz-UZ", "m", "-")] {
            MacLanguages.told = [mac]
            let c = FormatPredictor.choose(info, o, manual: "")
            check(c.video?.id == video && (c.audio?.id ?? "-") == sound, "Mac \(mac): \(c.video?.id ?? "-") + \(c.audio?.id ?? "-")")
        }
        MacLanguages.told = []
        o.audioLanguage = "ru"
        let got = FormatPredictor.choose(info, o, manual: "")
        check(got.video?.id == "v" && got.audio?.id == "ru", "til bilan: \(got.video?.id ?? "-") + \(got.audio?.id ?? "-")")
        check(FormatPredictor.size(info, o, manual: "") == 1100, "butun hajm")
        o.clip = ClipRange(start: 20, end: 30)
        check(FormatPredictor.size(info, o, manual: "") == 110, "qism hajmi — ulişi")
        o.audioLanguage = "fr"
        check(FormatPredictor.choose(info, o, manual: "").audio == nil && FormatPredictor.choose(info, o, manual: "").video?.id == "m", "videoda yöq til — odatdagidek")
        check(info.chapters.map(\.title) == ["One", "2"] && info.chapters[1].start == 40, "boblar öqiladi")
        let json = try! JSONSerialization.data(withJSONObject: ["formats": [["format_id": "v", "url": "https://x/v", "http_headers": ["User-Agent": "a"]]]])
        check(StreamLink(analysis: json, format: "v")?.headers == ["User-Agent": "a"] && StreamLink(analysis: json, format: "z") == nil, "oqim manzili topiladi")
    }

    @MainActor
    static func checkLinks() {
        print("== Havolalar")
        let a = "https://youtu.be/aaaaaaaaaaa", b = "https://www.youtube.com/watch?v=bbbbbbbbbbb&t=5"
        check(YTDLP.links(in: "Buni kör: \(a), zör!") == [a], "xabar içidan havola")
        check(YTDLP.links(in: "\(a)\n\(b)\n\(a)") == [a, b] && YTDLP.links(in: a + b) == [a, b], "bir neçta, takrorlanmaydi, yopişib qolgani ajraladi")
        check(YTDLP.links(in: "https://web.archive.org/web/2020/https://a.uz/v?u=https://b.uz").count == 1, "havola içidagi havola bölinmaydi")
        check(YTDLP.links(in: "youtu.be/aaaaaaaaaaa www.a.uz/x salom a.b").count == 2 && YTDLP.links(in: "salom").isEmpty, "https'siz ham")
        let ids = [a, b, "https://m.youtube.com/shorts/aaaaaaaaaaa?x=1", "https://www.youtube.com/live/aaaaaaaaaaa"].compactMap(YTDLP.youtubeID)
        check(ids.count == 4 && ids[1] == "bbbbbbbbbbb" && YTDLP.youtubeID("https://vimeo.com/1") == nil && YTDLP.youtubeID("https://www.youtube.com/@NASA") == nil, "video raqami topiladi")

        print("== Joylaş")
        // Without the engine an analysis only shows in the field: nothing goes to the network.
        let m = AppModel()
        func change(_ new: String) { let old = m.urlText; m.urlText = new; m.textChanged(from: old, to: new) }
        change("Kör: " + a); check(m.urlText == a && m.links.isEmpty, "xabardan faqat havola qoladi")
        change(a + b); check(m.urlText == b, "eskisiga yopiştirilgan yangi havola uning örnini oladi")
        change(b + " " + a); check(m.links == [b, a] && m.summary.title == L("links.title", "2"), "boşliq bilan qöşilsa — ikkalasi: \(m.summary.title) | \(m.summary.detail)")
        change(""); change(b); change(a + "\n" + b + "\n" + "https://vimeo.com/1")
        check(m.links == [a, b, "https://vimeo.com/1"], "tanlab, uçta qator joylansa — uçalasi")
        change(""); check(m.links.isEmpty && m.urlText.isEmpty, "tozalandi")
        for ch in "https://a.uz" { change(m.urlText + String(ch)) }
        check(m.urlText == "https://a.uz", "qölda yozganda aralaşmaydi")
    }

    /// A video in two languages, downloaded for real from this Mac: the two sounds differ in their sample rate, so the file itself tells which one it got.
    @MainActor
    static func checkHeard(_ m: AppModel, _ dir: String) async {
        print("== Yuklangan videoning ovozi: tizim tili, bölmasa asl")
        guard let ffmpeg = m.tools.ffmpeg, let ffprobe = m.tools.ffprobe else { check(false, "vositalar yöq"); return }
        let site = URL(fileURLWithPath: dir).appendingPathComponent("site-\(getpid())"), port = 20000 + Int(getpid()) % 20000
        try? FileManager.default.createDirectory(at: site, withIntermediateDirectories: true)
        _ = try? await ProcessRunner.run(ffmpeg, ["-v", "error", "-f", "lavfi", "-i", "testsrc2=s=320x180:r=25:d=4", "-c:v", "libx264", "-pix_fmt", "yuv420p", site.path + "/v.mp4"])
        for (name, rate) in [("en", "44100"), ("ru", "22050")] {
            _ = try? await ProcessRunner.run(ffmpeg, ["-v", "error", "-f", "lavfi", "-i", "sine=d=4:r=\(rate)", "-c:a", "aac", "-ar", rate, site.path + "/\(name).m4a"])
        }
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = ["-I", "-m", "http.server", "\(port)", "--bind", "127.0.0.1", "--directory", site.path]
        server.standardOutput = FileHandle.nullDevice; server.standardError = FileHandle.nullDevice
        try? server.run()
        defer { server.terminate(); MacLanguages.told = [] }
        try? await Task.sleep(for: .seconds(1))

        func analysis(_ title: String, _ sounds: [[String: Any]]) -> Data {
            let page = "http://127.0.0.1:\(port)/\(title)"
            let picture: [String: Any] = ["format_id": "v", "ext": "mp4", "vcodec": "avc1.64000D", "acodec": "none", "height": 180, "width": 320, "format_note": "180p", "protocol": "http", "url": "http://127.0.0.1:\(port)/v.mp4"]
            return try! JSONSerialization.data(withJSONObject: ["id": title, "title": title, "extractor": "generic", "extractor_key": "Generic", "webpage_url": page, "original_url": page, "duration": 4, "formats": [picture] + sounds])
        }
        func sound(_ file: String, _ language: String?, _ preference: Int, _ note: String) -> [String: Any] {
            var d: [String: Any] = ["format_id": file, "ext": "m4a", "vcodec": "none", "acodec": "mp4a.40.2", "language_preference": preference, "format_note": note, "protocol": "http", "url": "http://127.0.0.1:\(port)/\(file).m4a"]
            if let language { d["language"] = language }
            return d
        }
        let dubbed = [sound("en", "en-US", 10, "English (US) original (default), medium"), sound("ru", "ru", -1, "Russian, medium")]
        let own = DownloadOptions.original
        for (title, sounds, mac, chosen, mode, rate, mark) in [
            ("Ruscha", dubbed, "ru-UZ", "", DownloadMode.videoAudio, "22050", " [ru]"), ("Tarjimasiz", dubbed, "uz-UZ", "", .videoAudio, "44100", ""),
            ("Asli", dubbed, "ru-UZ", own, .videoAudio, "44100", " [en-US]"), ("Qolda", dubbed, "uz-UZ", "ru", .videoAudio, "22050", " [ru]"),
            ("Musiqa", dubbed, "ru-UZ", "", .audioOnly, "22050", " [ru]"), ("Bittil", [sound("ru", "ru", -1, "medium")], "ru-UZ", "", .videoAudio, "22050", ""),
            ("Tilsiz", [sound("en", nil, -1, "medium")], "ru-UZ", "", .videoAudio, "44100", "")] {
            MacLanguages.told = [mac]
            m.options.mode = mode; m.options.audioLanguage = chosen; m.options.audioFormat = .m4a
            m.clearInfo()
            m.urlText = "http://127.0.0.1:\(port)/\(title)"
            try? m.accept(analysis(title, sounds), for: m.normalizedURL)
            let guess = m.currentInfo.flatMap { FormatPredictor.choose($0, m.options, manual: "").audio?.id }
            guard let t = await runDownload(m, label: title), let f = t.outputFiles.first else { check(false, "\(title): yuklanmadi"); continue }
            let r = try? await ProcessRunner.run(ffprobe, ["-v", "error", "-select_streams", "a", "-show_entries", "stream=sample_rate", "-of", "csv=p=0", f.path])
            let heard = (r?.stdoutString ?? "").trimmed, name = f.deletingPathExtension().lastPathComponent
            check(heard == rate && name.hasSuffix(mark) && (!mark.isEmpty || !name.contains("[ru]") && !name.contains("[en")) && guess == (rate == "22050" ? "ru" : "en"),
                  "Mac \(mac), tanlov «\(chosen.isEmpty ? "avtomatik" : chosen)»: \(f.lastPathComponent), \(heard) Hz, taxmin \(guess ?? "-")")
        }
    }

    /// Saves parts of videos from a server on this Mac: `clip <server> <folder with analyses>`.
    @MainActor
    static func checkClip(_ m: AppModel, _ dir: String, _ server: String, _ folder: String) async {
        func open(_ name: String) {
            m.options = DownloadOptions()
            m.options.outputPath = dir
            m.options.embedThumbnail = false
            // The page itself works too: a paused part is continued from it.
            m.clearInfo()
            m.urlText = server + "/" + name
            try! m.accept(Data(contentsOf: URL(fileURLWithPath: folder + "/" + name + ".json")), for: m.normalizedURL)
        }
        func length(_ t: DownloadTask) -> Double { t.media.first?.duration ?? 0 }
        func engines() async -> Int {
            let r = try? await ProcessRunner.run(URL(fileURLWithPath: "/bin/ps"), ["-axo", "command"])
            return (r?.stdoutString ?? "").split(separator: "\n").filter { $0.contains(server) && $0.contains("ffmpeg") && !$0.contains("selftest") }.count
        }

        print("== Qism, rusça ovoz bilan")
        open("clock")
        m.options.audioLanguage = "ru"
        m.options.clip = ClipRange(start: 33, end: 47)
        print("  xulosa: \(m.summary.title) | \(m.summary.detail)")
        if let t = await runDownload(m, label: "MKV") {
            check(t.status == .done && t.warning == nil && t.cutFrom == 30, "toza kadr: \(t.cutFrom ?? -1)")
            check(abs(length(t) - 17) < 0.3, "uzunligi \(length(t)) s")
            check(t.outputFiles.first?.lastPathComponent.hasSuffix("[ru] [0.33-0.47].mkv") == true, "fayl nomi")
            check(t.note == L("clip.note", "0:30"), "izoh: \(t.note ?? "-")")
        }
        m.options.container = .mp4
        if let t = await runDownload(m, label: "MP4") { check(t.status == .done && abs(length(t) - 17) < 0.3, "MP4 \(length(t)) s") }
        m.options.mode = .audioOnly
        if let t = await runDownload(m, label: "MP3") {
            check(t.status == .done && abs(length(t) - 14) < 0.3 && t.cutFrom == nil, "faqat ovoz: aynan \(length(t)) s")
        }
        m.options.mode = .videoAudio; m.options.reencode = true
        if let t = await runDownload(m, label: "Konvertatsiya") { check(t.status == .done && t.warning == nil && abs(length(t) - 17) < 0.3, "konvertatsiya \(length(t)) s") }
        check(files(dir).contains { $0.hasSuffix("[ru] [0.33-0.47].mkv") }, "avval saqlangan MKV konvertatsiyadan keyin ham joyida")
        // The same for sound, and what the conversion itself brought along is still cleaned up.
        m.options.reencode = false; m.options.mode = .audioOnly; m.options.audioFormat = .best
        let sound = await runDownload(m, label: "Asl ovoz")?.outputFiles.first
        m.options.audioFormat = .aiff
        _ = await runDownload(m, label: "AIFF")
        check(sound.map { FileManager.default.fileExists(atPath: $0.path) } == true, "avval saqlangan ovoz fayli joyida: \(sound?.lastPathComponent ?? "-")")
        m.options.audioLanguage = ""; m.options.clip = ClipRange(start: 33, end: 48)
        if let t = await runDownload(m, label: "AIFF, asli saqlanmagan") {
            let name = t.outputFiles.first?.deletingPathExtension().lastPathComponent ?? "-"
            let left = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasPrefix(name) }
            check(left.count == 1, "vaqtinçalik fayl esa öçirildi: \(left)")
        }

        print("== HDR qism")
        open("hdr")
        m.options.clip = ClipRange(start: 3, end: 6)
        if let t = await runDownload(m, label: "HDR") { check(t.status == .done && t.hdrVerified != nil && t.warning == nil, "HDR saqlandi: \(t.hdrVerified ?? "yöq")") }

        print("== Pauza, davom, bekor qiliş")
        open("slow-bars.mp4")
        m.options.clip = ClipRange(start: 20, end: 60)
        m.startDownload()
        let t = m.downloads.tasks[0]
        await wait({ t.progress > 0.1 && !t.indeterminate || t.isFinished }, timeout: 40)
        check(!t.isFinished && t.progress < 1, "progress körinadi: \(Int(t.progress * 100))%, \(t.sizeText)")
        m.downloads.pause(t)
        await wait({ t.status == .paused || t.isFinished }, timeout: 15)
        let left = await engines()
        check(t.status == .paused && left == 0, "pauza: \(t.status), ffmpeg toxtadi")
        m.downloads.resume(t)
        await wait({ t.isFinished }, timeout: 60)
        check(t.status == .done && abs(length(t) - 40) < 0.5, "davom etib tugadi: \(length(t)) s, \(t.note ?? "-")")
        m.options.clip = ClipRange(start: 20, end: 61)
        m.startDownload()
        let gone = m.downloads.tasks[0]
        // At once, while the clean frame is still being looked for, and then in the middle.
        m.downloads.pause(gone)
        check(gone.status == .paused, "kadr qidirilayotganda pauza")
        m.downloads.resume(gone)
        await wait({ gone.progress > 0.1 && !gone.indeterminate || gone.isFinished }, timeout: 40)
        m.downloads.cancel(gone)
        await wait({ gone.isFinished }, timeout: 15)
        let engineCount = await engines()
        check(gone.status == .cancelled && engineCount == 0 && partFiles(dir).isEmpty, "bekor qilindi, çala fayl qolmadi: \(partFiles(dir))")

        print("== Bir neça havola")
        open("clock")
        m.clearInfo()
        m.urlText = "\(server)/bars.mp4\n\(server)/clock.mp4"
        check(m.links.count == 2 && m.canDownload, m.summary.title + " | " + m.summary.detail)
        m.startDownload()
        let two = Array(m.downloads.tasks.prefix(2))
        check(m.urlText.isEmpty && two.map(\.url) == ["\(server)/clock.mp4", "\(server)/bars.mp4"], "ikkalasi navbatda, maydon böşadi")
        await wait({ two.allSatisfy(\.isFinished) }, timeout: 60)
        check(two.allSatisfy { $0.status == .done } && two.map(\.title) == ["clock", "bars"], "yuklandi, nomi özi qöyildi: \(two.map(\.title))")
        for f in files(dir) { print("    → \(f)") }
    }

    /// Looks at a real dubbed video without saving anything: `peek <link> <language>`.
    @MainActor
    static func checkPeek(_ m: AppModel, _ url: String, _ language: String) async {
        print("== Haqiqiy video: faqat tahlil, heç narsa saqlanmaydi")
        m.options = DownloadOptions()
        guard let engine = m.tools.ytdlp, let ffprobe = m.tools.ffprobe,
              let r = try? await ProcessRunner.run(engine, YTDLP.analyzeArgs(url: url, o: m.options, tools: m.tools), environment: ToolLocator.environment),
              let json = YTDLP.jsonLine(r.stdout) else { check(false, "tahlil"); return }
        // The site may answer differently each time: both sides look at the same analysis.
        let saved = FileManager.default.temporaryDirectory.appendingPathComponent("lumigrab-peek-\(getpid()).json")
        try! json.write(to: saved)
        defer { try? FileManager.default.removeItem(at: saved) }
        m.clearInfo()
        m.urlText = url
        try! m.accept(json, for: m.normalizedURL)
        guard let info = m.currentInfo else { check(false, "tahlil"); return }
        print("  \(info.title) · \(Int(info.duration ?? 0)) s · tillar: \(info.audioLanguages.joined(separator: " ")) · boblar: \(info.chapters.count)")
        for (label, lang, mode) in [("asl til", "", DownloadMode.videoAudio), (language, language, .videoAudio), (language + ", faqat ovoz", language, .audioOnly)] {
            m.options.mode = mode
            m.options.audioLanguage = lang
            let c = FormatPredictor.choose(info, m.options, manual: "")
            let ours = [c.video?.id, c.audio?.id].compactMap { $0 }.joined(separator: "+")
            let r = try? await ProcessRunner.run(engine, ["--simulate", "--no-warnings", "--no-playlist", "--print", "%(format_id)s|%(language)s"] + YTDLP.commonArgs(m.options, tools: m.tools, session: nil)
                                                 + YTDLP.formatArgs(m.options, manualSpec: nil) + ["--load-info-json", saved.path], environment: ToolLocator.environment)
            let theirs = (r?.stdoutString ?? "").trimmed.split(separator: "|").map(String.init)
            check(theirs.first == ours && (lang.isEmpty || theirs.last == lang), "\(label): taxmin \(ours), yuklovçi \(theirs.joined(separator: " "))")
        }
        m.options.mode = .videoAudio
        for q in [VideoQuality.best, .p1080] {
            m.options.quality = q
            guard let v = FormatPredictor.choose(info, m.options, manual: "").video, let link = m.stream(v.id) else { check(false, "oqim topilmadi"); continue }
            let start = Date(), at = min(123, (info.duration ?? 60) / 2)
            let found = await link.cleanStart(before: at, ffprobe: ffprobe)
            if q == .p1080, let found, let ffmpeg = m.tools.ffmpeg, let a = FormatPredictor.choose(info, m.options, manual: "").audio, let sound = m.stream(a.id) {
                // The way the engine reads a part, with the picture and the sound thrown away.
                func input(_ l: StreamLink) -> [String] {
                    ["-headers", l.headers.map { "\($0.key): \($0.value)\r\n" }.joined(), "-ss", "\(found)", "-t", "10", "-i", l.url]
                }
                let begin = Date()
                let r = try? await ProcessRunner.run(ffmpeg, ["-v", "error"] + input(link) + input(sound) + ["-map", "0:v", "-map", "1:a", "-c", "copy", "-f", "null", "-"], environment: ToolLocator.environment)
                check(r?.status == 0, String(format: "10 soniyalik qism serverdan öqildi (saqlanmadi): %.1f s %@", Date().timeIntervalSince(begin), String((r?.stderr ?? "").prefix(120))))
            }
            check(found != nil, String(format: "%@ %@: %.0f s uçun toza kadr %.2f s, qidiriş %.1f s", v.id, v.vcodec ?? "", at, found ?? -1, Date().timeIntervalSince(start)))
        }
    }

    @MainActor
    static func analyze(_ m: AppModel, _ url: String) async -> VideoInfo? {
        m.clearInfo()
        m.urlText = url
        m.analyze()
        await wait({ !m.isAnalyzing }, timeout: 90)
        if let e = m.analyzeError { print("  ✗ tahlil: \(e)") }
        return m.currentInfo
    }

    @MainActor
    static func small(_ m: AppModel, _ dir: String) {
        m.options = DownloadOptions()
        m.options.outputPath = dir
        m.options.quality = .p144
        m.options.embedThumbnail = false
    }

    @MainActor
    static func checkPlaylist(_ m: AppModel, _ dir: String) async {
        let list = "https://www.youtube.com/playlist?list=PLzH6n4zXuckpfMu_4Ff8E7Z1behQks5ba"
        small(m, dir)
        print("== Pleylistdan 2 ta video tanlaş")
        guard let info = await analyze(m, list) else { failures += 1; return }
        let two = info.entries.sorted { ($0.duration ?? 9e9) < ($1.duration ?? 9e9) }.prefix(2).map(\.position)
        m.playlistChoice.set(0..<info.entries.count, to: false)
        check(!m.canDownload, "heç narsa tanlanmasa yuklab bölmaydi: «\(m.summary.title)»")
        m.playlistChoice.set(two, to: true)
        print("  xulosa: \(m.summary.title) | \(m.summary.detail)")
        check(await !awakeInSystem(), "yuklaşdan oldin Mac uxlaşi mumkin")
        m.startDownload()
        let t = m.downloads.tasks[0]
        await wait({ t.progress > 0 && !t.indeterminate || t.isFinished }, timeout: 60)
        check(await awakeInSystem(), "yuklaş paytida macOS uyğoq turadi (pmset)")
        m.downloads.pause(t)
        await wait({ t.status == .paused || t.isFinished }, timeout: 20)
        check(t.status == .paused, "pauza: \(t.status)")
        check(await !awakeInSystem(), "pauzada Mac uxlaşi mumkin")
        m.downloads.resume(t)
        await wait({ t.isFinished }, timeout: 180)
        let got = files(dir)
        got.forEach { print("    → \($0)") }
        let ids = two.compactMap { info.entries[$0].historyKey?.dropFirst(8) }
        check(t.status == .done && got.count == 2 && ids.allSatisfy { id in got.contains { $0.contains("[\(id)]") } }, "faqat tanlangan 2 ta video yuklandi")
        check(two.allSatisfy { n in got.contains { $0.contains(String(format: "/%03d - ", info.entries[n].number)) } }, "fayl raqamlari pleylistdagidek")
        check(t.playlistText == "2/2", "hisoblagiç: \(t.playlistText)")
        check(await !awakeInSystem(), "tugagandan keyin Mac uxlaşi mumkin")

        print("== Ikkinçi marta")
        check(m.playlistChoice.downloaded == Set(two), "ikkalasi «Yuklangan» deb belgilandi")
        check(!m.playlistChoice.contains(two[0]) || !m.options.skipDownloaded, "va tanlovdan tuşdi")
        m.options.quality = .p240
        check(m.playlistChoice.downloaded.isEmpty, "240p tanlansa — yuklanmagan")
        m.options.quality = .p144
        check(m.playlistChoice.downloaded == Set(two), "144p ga qaytilsa — yana yuklangan")

        print("== Tahlilsiz: faqat yangisi yuklanadi")
        let last = info.entries.first { $0.position == two[0] }!
        // Everything but one video counts as saved.
        let any = m.savedFile(info.entries[two[1]])!
        let v = m.options.variant(manualSpec: nil)
        m.downloads.history.record(info.entries.compactMap(\.historyKey).filter { $0 != last.historyKey }.map { (key: $0, path: any) }, v)
        try? FileManager.default.removeItem(atPath: m.savedFile(last) ?? "/nonexistent")
        m.clearInfo()
        m.urlText = list
        m.startDownload()
        let t2 = m.downloads.tasks[0]
        await wait({ t2.isFinished }, timeout: 180)
        t2.outputFiles.forEach { print("    → \($0.lastPathComponent)") }
        check(t2.status == .done && t2.outputFiles.count == 1 && t2.outputFiles[0].path.contains(last.historyKey!.dropFirst(8)), "bitta yangi video yuklandi, izoh: \(t2.note ?? "-")")
        check(t2.skippedCount == info.entries.count - 1, "ötkazib yuborildi: \(t2.skippedCount)")
        m.startDownload()
        let t3 = m.downloads.tasks[0]
        await wait({ t3.isFinished }, timeout: 90)
        check(t3.status == .done && t3.outputFiles.isEmpty && t3.warning == nil && t3.note != nil, "yangisi yöq bölsa heç narsa yuklanmaydi, izoh: \(t3.note ?? "-")")
    }

    /// Picks one video and one short from a saved analysis of a channel with several tabs; converts them to AIFF.
    @MainActor
    static func checkNested(_ m: AppModel, _ dir: String, _ json: String) async {
        print("== Köp bölimli kanal + audio konvertatsiya")
        small(m, dir)
        m.options.mode = .audioOnly
        m.options.audioFormat = .aiff
        let data = try! Data(contentsOf: URL(fileURLWithPath: json))
        let info = try! YTDLP.parseInfo(data)
        for e in info.entries { print("    \(e.position) \(e.group ?? "-") · \(e.number) · \(Fmt.duration(e.duration) ?? "?") · \(e.title)") }
        let shorts = info.entries.filter { $0.group?.hasSuffix("Shorts") == true }
        let chosen = Set([shorts[0].position, shorts[2].position])
        let t = DownloadTask(url: "https://www.youtube.com/@NASA", title: info.title, thumbnail: nil, summary: "", options: m.options, manualSpec: nil,
                             isPlaylist: true, formatKinds: [:], expect: DownloadExpectation(video: false), pick: PlaylistPick(analysis: data, chosen: chosen))
        m.downloads.enqueue(t)
        await wait({ t.isFinished }, timeout: 180)
        let got = files(dir)
        got.forEach { print("    → \($0)") }
        check(t.status == .done && got.count == 2 && got.allSatisfy { $0.hasSuffix(".aiff") }, "2 ta tanlangan short AIFF böldi \(t.errorMessage ?? t.warning ?? "")")
        check(t.playlistText == "2/2", "hisoblagiç bölimlarni video deb sanamaydi: \(t.playlistText)")
        let v = m.options.variant(manualSpec: nil)
        check([0, 2].allSatisfy { m.downloads.history.file(shorts[$0].historyKey!, v)?.hasSuffix(".aiff") == true }, "tarixda aylantirilgan fayl turibdi")
    }

    @MainActor
    static func checkLimit(_ m: AppModel, _ dir: String, _ url: String) async {
        for limit in [0, 2_000_000] {
            print("== Tezlik çegarasi: \(limit == 0 ? "yöq" : Fmt.bytes(Int64(limit)) + "/s")")
            small(m, dir + "/\(limit)")
            m.options.quality = .best
            m.options.speedLimit = limit
            guard await analyze(m, url) != nil else { failures += 1; return }
            m.startDownload()
            let t = m.downloads.tasks[0]
            var begin: Date?, end = Date()
            while !t.isFinished {
                if t.status == .downloading, t.progress > 0 { if begin == nil { begin = Date() }; end = Date() }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            let size = t.outputFiles.first.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? NSNumber }?.doubleValue ?? 0
            let speed = size / max(end.timeIntervalSince(begin ?? end), 0.1)
            print("    \(Fmt.bytes(size)), taxminan \(Fmt.bytes(speed))/s")
            check(t.status == .done && size > 0, "yuklandi \(t.errorMessage ?? "")")
            if limit > 0 { check(speed < Double(limit) * 1.15 && speed > Double(limit) * 0.6, "çegara buzilmadi") }
        }
    }

    static func cookie(_ name: String, _ domain: String = ".youtube.com", value: String = "test") -> HTTPCookie {
        HTTPCookie(properties: [.name: name, .value: value, .domain: domain, .path: "/", .secure: "TRUE",
                                .expires: Date().addingTimeInterval(3600 * 24 * 300)])!
    }

    /// Signing in inside the app, with made-up cookies and files of the test's own: the user's sign-in isn't touched.
    @MainActor
    static func checkAccount(_ m: AppModel) async {
        print("== YouTube akkaunti")
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("lumigrab-account-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        let file = dir.appendingPathComponent("session.txt")
        func mode(_ f: URL) -> Int { ((try? fm.attributesOfItem(atPath: f.path))?[.posixPermissions] as? Int) ?? 0 }
        func text(_ f: URL) -> String { (try? String(contentsOf: f, encoding: .utf8)) ?? "" }
        let video = "https://www.youtube.com/watch?v=aqz-KE-bpKQ"

        let a = YouTubeAccount(file: file)
        check(!a.signIn([cookie("PREF"), cookie("SAPISID")]) && !a.signedIn && !fm.fileExists(atPath: file.path), "tugallanmagan kiriş saqlanmaydi")
        check(a.lend(for: video) == nil, "kirmasdan cookie berilmaydi")
        check(a.signIn([cookie("LOGIN_INFO"), cookie("SAPISID"), cookie("SID", ".google.com", value: "google")]) && a.signedIn, "tugallangan kiriş saqlandi")
        check(mode(file) == 0o600, "faylni faqat egasi oqiydi")
        check(!text(file).contains("google"), "Google'ning öz cookie'lari saqlanmaydi")
        check(YouTubeAccount(file: file).signedIn, "qayta oçilganda ham kirilgan")
        check(a.lend(for: "https://vimeo.com/1") == nil && a.lend(for: "https://notyoutube.com/1") == nil, "boşqa saytga berilmaydi")

        // The engine itself has to understand the file, and writes it back.
        guard let copy = a.lend(for: "https://youtu.be/aqz-KE-bpKQ"), let engine = m.tools.ytdlp else { check(false, "nusxa berilmadi"); return }
        check(mode(copy) == 0o600, "nusxani ham faqat egasi oqiydi")
        let args = YTDLP.analyzeArgs(url: "http://127.0.0.1:9/a.mp4", o: DownloadOptions(), tools: m.tools, session: copy)
        check(args.contains("--cookies") && !args.contains("--cookies-from-browser"), "dvigatelga fayl beriladi")
        let r = try? await ProcessRunner.run(engine, args, environment: ToolLocator.environment)
        check(r?.stderr.contains("Cookie") == false && text(copy).contains("LOGIN_INFO"), "dvigatel faylni tuşundi")
        try? text(copy).replacingOccurrences(of: "\ttest", with: "\tnew").write(to: copy, atomically: false, encoding: .utf8)
        a.takeBack(copy, worked: true)
        check(text(file).contains("\tnew") && !fm.fileExists(atPath: copy.path), "yangilangan cookie saqlandi, nusxa öçirildi")

        let late = a.lend(for: video)!
        a.signOut()
        a.takeBack(late, worked: true)
        check(!a.signedIn && !fm.fileExists(atPath: file.path) && !fm.fileExists(atPath: late.path), "çiqilgandan keyin heç narsa qolmaydi")

        // A failed download goes on with the account.
        a.signIn([cookie("LOGIN_INFO"), cookie("SAPISID")])
        let own = m.downloads.account
        m.downloads.account = a
        let t = DownloadTask(url: "https://www.youtube.com:9/watch?v=aaaaaaaaaaa", title: "a", thumbnail: nil, summary: "", options: m.options, manualSpec: nil,
                             isPlaylist: false, formatKinds: [:])
        m.downloads.enqueue(t)
        func begun(_ t: DownloadTask) -> [Bool] { t.log.filter { $0.hasPrefix("▶ download") }.map { $0.contains("--cookies /") } }
        check(begun(t) == [false] && !t.usesAccount, "video avval akkauntsiz söraladi")
        m.downloads.cancel(t)
        await wait({ t.isFinished && t.runner == nil }, timeout: 20)
        m.downloads.remove(t)
        await checkAlone(m, a, dir)
        m.downloads.account = own

        let bot = "ERROR: [youtube] x: Sign in to confirm you’re not a bot."
        check(YTDLP.friendlyError(bot).hasPrefix(L("yt.bot")) && YTDLP.friendlyError(bot, signedIn: true).hasPrefix(L("acc.again")), "xabar holatga mos")
        check(YTDLP.wantsCookies("could not find chrome cookies database in \"/x\""), "brauzer bazasi yöq bölsa ham kiriş taklif qilinadi")
    }

    /// With an account YouTube sends the player one small file, 360p in one language: a video is asked for without it, and with it only where
    /// nothing else helps. In place of the engine stands a script that answers as YouTube does.
    @MainActor
    static func checkAlone(_ m: AppModel, _ a: YouTubeAccount, _ dir: URL) async {
        print("== Video avval akkauntsiz söraladi")
        guard !DownloadManager.persistenceAvailable else { check(false, "bu sinov haqiqiy kirişga tegmasligi kerak"); return }
        func link(_ id: String) -> String { "https://www.youtube.com/watch?v=" + id }
        check(YTDLP.asksAlone(link("plainvideo0"), playlist: true) && YTDLP.asksAlone(link("plainvideo0") + "&list=PL1", playlist: false)
              && !YTDLP.asksAlone(link("plainvideo0") + "&list=PL1", playlist: true) && !YTDLP.asksAlone("https://www.youtube.com/playlist?list=WL", playlist: true)
              && !YTDLP.asksAlone("https://vimeo.com/1", playlist: false), "faqat YouTube'dagi bitta video, röyxat emas")
        check(YTDLP.needsAccount("ERROR: [youtube] x: Private video. Sign in if you've been granted access") && YTDLP.needsAccount("Sign in to confirm your age")
              && !YTDLP.needsAccount("ERROR: [youtube] x: Video unavailable") && !YTDLP.needsAccount("urlopen error timed out"), "akkaunt qaysi xatoda yordam beradi")
        let engine = dir.appendingPathComponent("engine.sh"), asked = dir.appendingPathComponent("asked.txt"), real = m.tools, before = m.downloads.tools
        let small = #"{"format_id":"18","protocol":"https","ext":"mp4","vcodec":"avc1.42001E","acodec":"mp4a.40.2","height":360,"width":640,"url":"https://x/18.mp4"}"#
        let list = #"{"format_id":"312","protocol":"m3u8_native","ext":"mp4","vcodec":"avc1.64002A","acodec":"none","height":1080,"width":1920,"url":"https://x/v.m3u8","manifest_url":"https://x/all.m3u8"}"#
        let script = """
        #!/bin/sh
        for last; do :; done
        id=${last##*=}; way=alone
        case "$*" in *"--cookies "*) way=account;; esac
        echo "$id $way" >> '\(asked.path)'
        case "$way $id" in
          "alone agedvideo00") echo "ERROR: [youtube] $id: Sign in to confirm your age. This video may be inappropriate" >&2; exit 1;;
          "alone goneavideo0") echo "ERROR: [youtube] $id: Video unavailable" >&2; exit 1;;
          "alone robotvideo"*) echo "ERROR: [youtube] $id: Sign in to confirm you’re not a bot." >&2; exit 1;;
        esac
        more=; [ $way = alone ] && more=',\(list)'
        echo '{"id":"'$id'","title":"'$id'","extractor_key":"Youtube","webpage_url":"'$last'","duration":60,"formats":[\(small)'$more']}'
        """
        try? script.write(to: engine, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: engine.path)
        func ways(_ id: String) -> [String] { ((try? String(contentsOf: asked, encoding: .utf8)) ?? "").split(separator: "\n").filter { $0.hasPrefix(id) }.map { String($0.split(separator: " ").last!) } }
        func look(_ id: String) async -> WatchSource? { (try? await m.watch.look(FoundVideo(link: link(id)), false)).flatMap { WatchSource(analysis: $0) } }
        m.account.signIn([cookie("LOGIN_INFO"), cookie("SAPISID")])
        m.tools.ytdlp = engine; m.downloads.tools.ytdlp = engine
        defer { m.tools = real; m.downloads.tools = before; m.account.signOut() }

        let plain = await look("plainvideo0")
        check(plain?.way == .list(URL(string: "https://x/all.m3u8")!) && ways("plainvideo0") == ["alone"], "pleyer hamma ölçam va tillar bor oqimni oladi: \(ways("plainvideo0"))")
        _ = await look("agedvideo00")
        check(ways("agedvideo00") == ["alone", "account"], "yoş çeklovida akkaunt işga tuşadi: \(ways("agedvideo00"))")
        _ = await look("goneavideo0")
        check(ways("goneavideo0") == ["alone"], "yöq video uçun akkaunt körsatilmaydi: \(ways("goneavideo0"))")
        m.urlText = link("sidevideo00"); m.analyze()
        await wait({ m.info != nil }, timeout: 10)
        check(m.info?.formats.contains { $0.id == "312" } == true && ways("sidevideo00") == ["alone"], "yon panel ham şunday: \(ways("sidevideo00"))")

        let t = DownloadTask(url: link("agedvideo00"), title: "a", thumbnail: nil, summary: "", options: m.options, manualSpec: nil, isPlaylist: false, formatKinds: [:])
        m.downloads.enqueue(t)
        await wait({ t.isFinished && t.runner == nil }, timeout: 20)
        check(t.log.filter { $0.hasPrefix("▶ download") }.map { $0.contains("--cookies /") } == [false, true], "yuklaş ham özi akkaunt bilan davom etadi")
        m.downloads.remove(t)
        _ = await look("robotvideo1"); _ = await look("robotvideo2")
        check(ways("robotvideo1") == ["alone", "account"] && ways("robotvideo2") == ["account"], "«bot emasligingiz»dan keyin behuda söralmaydi: \(ways("robotvideo"))")
        check(YTDLP.commonArgs(m.options, tools: real, session: dir).contains("youtube:player_client=default,web_safari")
              && !YTDLP.commonArgs(m.options, tools: real, session: nil).contains { $0.hasPrefix("youtube:") }, "akkaunt bilan ham oqim söraladi")
    }

    /// A failed download has to use the browser chosen in the settings after it failed. Brave isn't needed: only the command is checked.
    @MainActor
    static func checkCookies(_ m: AppModel) async {
        print("== Xatodan keyin tanlangan brauzer")
        let library = CookieBrowser.library, own = m.downloads.account
        m.downloads.account = nil
        CookieBrowser.library = FileManager.default.temporaryDirectory.appendingPathComponent("lumigrab-library-\(UUID().uuidString)")
        let brave = CookieBrowser.library.appendingPathComponent("Application Support/BraveSoftware/Brave-Browser/Default/Network")
        try? FileManager.default.createDirectory(at: brave, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: brave.appendingPathComponent("Cookies").path, contents: nil)
        defer {
            try? FileManager.default.removeItem(at: CookieBrowser.library)
            CookieBrowser.library = library
            m.downloads.account = own
        }
        check(CookieBrowser.brave.isUsable && !CookieBrowser.chrome.isUsable && !CookieBrowser.firefox.isUsable, "faqat cookie'si bor brauzer işlatiladi")
        var o = DownloadOptions(); o.cookies = .chrome
        check(!YTDLP.analyzeArgs(url: "u", o: o, tools: m.tools).contains("--cookies-from-browser"), "bazasi yöq brauzer tahlilni töxtatmaydi")
        let t = DownloadTask(url: "http://127.0.0.1:9/a.mp4", title: "a", thumbnail: nil, summary: "", options: m.options, manualSpec: nil,
                             isPlaylist: false, formatKinds: [:])
        func started() -> String { t.log.last { $0.hasPrefix("▶ download") } ?? "" }
        m.downloads.enqueue(t)
        check(!started().isEmpty && !started().contains("--cookies-from-browser"), "avval cookie'siz boşlandi")
        m.downloads.cancel(t)
        await wait({ t.isFinished }, timeout: 20)
        t.log = []
        m.options.cookies = .brave
        m.downloads.retry(t)
        check(started().contains("--cookies-from-browser brave"), "qayta urinişda tanlangan brauzer işlatildi")
        m.downloads.cancel(t)
        await wait({ t.isFinished }, timeout: 20)
        t.log = []
        m.options.cookies = .none
        m.downloads.retry(t)
        check(!started().isEmpty && !started().contains("--cookies-from-browser"), "öçirilsa, cookie işlatilmaydi")
        m.downloads.cancel(t)
        await wait({ t.isFinished }, timeout: 20)
    }

    /// Search, channels, devices, the queue at night, the library: everything that needs no network.
    @MainActor
    static func checkOffers(_ m: AppModel) async {
        print("== Takliflar: javobni öqiş")
        let answer = #"window.google.ac.h(["s",[["sherali jo\u0027rayev",0,[512]],["sirusho",0,[512],{"zae":"/m/1","zaf":"Певица","zai":"https://i/1.jpg","zao":"Сирушо"}],["sonic",0,[1]],["sonic",0,[1]],["bad",0,[1],{"zai":"http://i/2.jpg"}],[""]],{"k":1}])"#
        let s = Suggestion.read(Data(answer.utf8))
        check(s.map(\.words) == ["sherali jo'rayev", "sirusho", "sonic", "bad"], "sözlar, takror va böşisiz: \(s.map(\.words))")
        check(s.count > 1 && s[1].title == "Сирушо" && s[1].about == "Певица" && s[1].picture?.absoluteString == "https://i/1.jpg", "nom, tavsif, rasm")
        check(s.last?.picture == nil, "https'siz rasm olinmaydi")
        check(Suggestion.read(Data("<html>".utf8)).isEmpty && Suggestion.read(Data("a()".utf8)).isEmpty && Suggestion.read(Data(")(".utf8)).isEmpty, "buzuq javob böş röyxat")
        let link = Suggestion.link("C++ & soul", language: "zh-Hant", country: "UZ")?.absoluteString ?? ""
        check(link.hasSuffix("hl=zh-TW&gl=UZ&q=C%2B%2B%20%26%20soul"), link)
        check(Suggester.fits("Sherali Joʻrayev", "jo") && Suggester.fits("Élan Vital", "ela") && !Suggester.fits("Blender", "len"), "kanal nomi söz boşidan qidiriladi")
        print("== Takliflar: haqiqiy YouTube")
        for w in ["shak", "самарк", "özbek"] {
            let found = await Suggester.askYouTube(w) ?? []
            print("    \(w): \(found.prefix(6).map(\.title).joined(separator: ", ")) … rasmli \(found.filter { $0.picture != nil }.count)")
            check(found.count > 5, "«\(w)»: \(found.count) ta")
        }
        let began = Date()
        let channels = await m.suggest.findChannels("shakira")
        check(channels.first?.name.lowercased().contains("shakira") == true, "kanallar: \(channels.map(\.name)) [\(String(format: "%.1f", Date().timeIntervalSince(began))) s]")
        print("== Kanal qöşiş oynasi: yarim yozilgan nom")
        for (old, w) in [("", "kurzg"), ("kurzg", "veritas")] {
            let t0 = Date()
            m.picker.type(w, before: old, live: true)
            await wait { !m.picker.isAsking }
            check(m.picker.found?.first?.name.lowercased().hasPrefix(w) == true && m.picker.answered == w, "«\(w)»: \((m.picker.found ?? []).prefix(4).map(\.name)) [\(String(format: "%.1f", Date().timeIntervalSince(t0))) s]")
        }
        m.picker.type("https://www.youtube.com/@kurzgesagt/videos", before: "", live: true)
        await wait { !m.picker.isAsking }
        check(m.picker.found?.count == 1 && m.picker.marked != nil, "havola: \(m.picker.marked?.name ?? "-") \(m.picker.problem ?? "")")
        m.picker.stop()
        if let c = channels.first {
            m.visit(c)
            await wait { !m.isSearching }
            check((m.listing?.videos.count ?? 0) > 5 && m.searchError == nil && m.subject != nil, "kanal oçildi: \(m.listing?.videos.count ?? 0) video")
        }
    }

    /// What the user is told, and the number on the Dock icon. Two real downloads, one that can't work.
    @MainActor
    static func checkNotices(_ m: AppModel, _ dir: String) async {
        var said: [Notice] = []
        Notices.shared.listener = { said.append($0) }
        Notices.shared.level = .all
        var watched = false
        m.isWatched = { watched }
        m.last = .music
        m.place = .home
        print("== Bildirişnomalar")
        m.downloads.maxConcurrent = 1
        func add(_ link: String, _ title: String) {
            var v = FoundVideo(link: link); v.title = title
            m.subject = nil; m.clearInfo(); m.quick(v, to: .music)
        }
        add("https://www.youtube.com/watch?v=jNQXAC9IVRw", "Zoo")
        check(m.dockSign.count == 0 && m.dockSign.progress != nil, "yuklanyapti: ikonkada çiziq bor, son yöq \(m.dockSign)")
        add("https://www.youtube.com/watch?v=xxxxxxxxxxx", "Yöq video")
        add("https://www.youtube.com/watch?v=aqz-KE-bpKQ", "Bunny")
        var parts: [Double] = [], states = ""
        await wait {
            let now = m.downloads.tasks.reversed().map { "\($0.title) \($0.status) \($0.stage)" }.joined(separator: ", ")
            if now != states { states = now; print("    · " + now) }
            if let p = m.dockSign.progress, p != parts.last { parts.append(p) }; return m.downloads.tasks.allSatisfy(\.isFinished) }
        for n in said { print("    [\(n.kind)] \(n.title) | \(n.subtitle) | \(n.body)") }
        check(said.map(\.kind) == [.done, .failed, .done, .allDone], "\(said.map(\.kind))")
        check(said.last?.title == L("notif.ended"), "bittasi yuklanmagan bölsa, «hammasi yuklandi» deyilmaydi")
        check(said.first?.subtitle == "Zoo" && said.first?.info["file"].map { FileManager.default.fileExists(atPath: $0) } == true && said.first?.body.isEmpty == false && said.first?.picture != nil, "yuklandi: nom, fayl, hajm, rasm")
        check(said.count > 1 && !said[1].body.isEmpty && said[1].body.count <= 180 && said[1].info["task"] != nil, "yuklanmadi: sababi va qayta uriniş uçun manzil")
        check(m.fresh == 2 && m.dockSign == DockSign(count: 2), "ikonkada 2: \(m.dockSign)")
        check(parts == parts.sorted() && (parts.last ?? 0) > 0.6, "çiziq orqaga qaytmaydi: \(parts)")
        m.go(.library)
        check(m.fresh == 2, "oyna orqada turgan payt son öçmaydi")
        watched = true; m.looked()
        check(m.fresh == 0 && m.dockSign.isEmpty, "kutubxona körildi: son öçdi")
        m.go(.home)

        print("== Sozlama, internet, kanallar")
        said = []
        Notices.shared.level = .problems
        add("https://www.youtube.com/watch?v=jNQXAC9IVRw", "Zoo")
        await wait { m.downloads.tasks.allSatisfy(\.isFinished) }
        check(said.isEmpty && m.fresh == 1, "«faqat muammolar»: yaxşi xabar aytilmaydi, son baribir çiqadi")
        m.offlinePatience = .milliseconds(100)
        m.downloads.onNetwork?(false); try? await Task.sleep(nanoseconds: 400_000_000)
        check(said.isEmpty, "yuklaş yöq payti internet haqida gap yöq")
        let t = DownloadTask(url: "https://e.x/1", title: "Kutadi", thumbnail: nil, summary: "", options: DownloadOptions(), manualSpec: nil, isPlaylist: false, formatKinds: [:])
        t.status = .waiting; m.downloads.tasks.insert(t, at: 0)
        m.downloads.onNetwork?(false); m.downloads.onNetwork?(true); try? await Task.sleep(nanoseconds: 400_000_000)
        check(said.isEmpty, "bir lahzalik uziliş aytilmaydi")
        m.downloads.onNetwork?(false); try? await Task.sleep(nanoseconds: 400_000_000); m.downloads.onNetwork?(true)
        check(said.map(\.kind) == [.offline, .online] && Set(said.map(\.name)) == ["network"], "uzildi, qaytdi: \(said.map(\.body))")
        m.downloads.tasks.removeFirst()
        said = []
        Notices.shared.level = .off
        m.downloads.onNetwork?(false)
        t.status = .failed; t.errorMessage = YTDLP.friendlyError("ERROR: [youtube] x: Sign in to confirm you’re not a bot.")
        Notices.shared.post(Notice.ended(t)!)
        check(said.isEmpty, "öçirilgan: heç narsa aytilmaydi")
        check(Notice.ended(t)?.kind == .signIn, "YouTube kiriş sörasa, tugmasi boşqa")
        t.status = .done; t.errorMessage = nil; t.warning = L("w.hdrLost")
        check(Notice.ended(t)?.kind == .remark, "ogohlantiriş bilan tugagani ayrim aytiladi")
        t.status = .cancelled
        check(Notice.ended(t) == nil, "bekor qilingani haqida gap yöq")
        Notices.shared.level = .all
        let jpg = await Notices.save(URL(string: "https://i.ytimg.com/vi/jNQXAC9IVRw/hqdefault.jpg")!)
        check(jpg.flatMap { try? Data(contentsOf: $0) }?.starts(with: [0xFF, 0xD8]) == true, "bildirişnoma rasmi fayl böldi")
        if let jpg { try? FileManager.default.removeItem(at: jpg) }

        print("== Tugmalar")
        m.answer("open", [:]); check(m.place == .downloads, "bosilsa, Yuklaşlar oçiladi")
        let failed = m.downloads.tasks.first { $0.status == .failed }
        m.answer("retry", ["task": failed?.id.uuidString ?? ""]); check(failed?.isFinished == false, "qayta uriniş işga tuşdi")
        await wait { failed?.isFinished == true }
        m.answer("signIn", [:]); check(m.showSignIn, "kiriş oynasi oçildi"); m.showSignIn = false
        for k in [Notices.key, "freshVideos"] { UserDefaults.standard.removeObject(forKey: k) }
    }

    @MainActor
    static func checkNew(_ m: AppModel, _ dir: String) async {
        print("== Maydondagi matn")
        func means(_ s: String) -> Finder.Meaning { Finder.meaning(s) }
        check(means("  ") == .nothing && means("samarqand") == .words("samarqand"), "böş joy va söz")
        check(means("fotografiya") == .words("fotografiya") && means("Fotografiya") == .words("Fotografiya"), "11 harfli söz video id'si emas")
        check(means("dQw4w9WgXcQ") == .link("https://www.youtube.com/watch?v=dQw4w9WgXcQ"), "video id'si — havola")
        check(means("vimeo.com/76979871") == .link("https://vimeo.com/76979871"), "https'siz havola")
        check(means("10.5 km yugurish") == .words("10.5 km yugurish") && means("v2.0") == .words("v2.0"), "nuqtali sözlar qidiriladi")
        check(means("Mana: https://youtu.be/aqz-KE-bpKQ zör") == .link("https://youtu.be/aqz-KE-bpKQ"), "xabar içidagi havola")
        check(means("https://youtu.be/a1 https://youtu.be/b2") == .links(["https://youtu.be/a1", "https://youtu.be/b2"]), "ikkita havola")

        print("== Qidiruv javobi")
        let json: [String: Any] = ["_type": "playlist", "entries": [
            ["_type": "url", "ie_key": "Youtube", "id": "aqz-KE-bpKQ", "url": "https://www.youtube.com/watch?v=aqz-KE-bpKQ", "title": "Bunny", "duration": 635,
             "channel": "Blender", "channel_url": "https://www.youtube.com/channel/UC1", "timestamp": 1_798_000_000,
             "thumbnails": [["url": "https://i/360.jpg", "width": 360], ["url": "//i/720.jpg", "width": 720], ["url": "https://i/1920.jpg", "width": 1920]]],
            ["_type": "url", "ie_key": "YoutubeTab", "id": "UC1", "url": "https://www.youtube.com/channel/UC1", "title": "A channel"],
            ["_type": "url", "ie_key": "Youtube", "id": "aqz-KE-bpKQ", "url": "https://www.youtube.com/watch?v=aqz-KE-bpKQ", "title": "Bunny again"],
            ["_type": "url", "ie_key": "Youtube", "id": "eRsGyueVLvQ", "url": "https://www.youtube.com/watch?v=eRsGyueVLvQ", "title": "Soon", "live_status": "is_upcoming"],
        ] as [[String: Any]]]
        let data = try! JSONSerialization.data(withJSONObject: json)
        let found = (try? Finder.videos(data)) ?? []
        check(found.map(\.title) == ["Bunny", "Soon"], "kanal va takror tuşib qoladi: \(found.map(\.title))")
        check(found.first?.cover?.absoluteString == "https://i/720.jpg" && found.first?.historyKey == "youtube aqz-KE-bpKQ" && found.last?.upcoming == true, "rasm, tarix kaliti, e'lon qilingan video")
        check(Finder.videosPage("https://www.youtube.com/@Blender/featured?x=1") == "https://www.youtube.com/@Blender/videos"
              && Finder.videosPage("https://www.youtube.com/channel/UC1") == "https://www.youtube.com/channel/UC1/videos"
              && Finder.videosPage("https://www.youtube.com/playlist?list=PL1") == "https://www.youtube.com/playlist?list=PL1"
              && Finder.videosPage("https://vimeo.com/channels/a") == "https://vimeo.com/channels/a", "kanalning videolar sahifasi")
        check(Finder.channelArgs("C++ & soul").last == "https://www.youtube.com/results?search_query=C%2B%2B%20%26%20soul&sp=EgIQAg%3D%3D", Finder.channelArgs("C++ & soul").last ?? "")

        print("== Kanallar")
        let file = URL(fileURLWithPath: dir + "/channels-\(UUID().uuidString).json")
        let store = ChannelStore(file: file)
        func video(_ n: Int, soon: Bool = false) -> FoundVideo {
            var v = FoundVideo(link: "https://www.youtube.com/watch?v=video\(String(format: "%06d", n))")
            v.upcoming = soon; v.date = Date(timeIntervalSince1970: Double(n)); return v
        }
        func look(_ n: [FoundVideo]) -> Channel { var c = Channel(link: "https://www.youtube.com/channel/UC1", name: "One"); c.videos = n; return c }
        store.follow(Channel(link: "https://www.youtube.com/channel/UC1", name: "One"))
        store.follow(Channel(link: "https://www.youtube.com/channel/UC1/videos", name: "Same"))
        check(store.all.count == 1, "bitta kanal ikki marta qöşilmaydi")
        store.setAuto("https://www.youtube.com/channel/UC1", true)
        check(store.update("https://www.youtube.com/channel/UC1", with: look([video(2), video(1)])).isEmpty && store.all[0].fresh.isEmpty, "birinçi qaraşdagi videolar yangilik emas va özi yuklanmaydi")
        let fresh = store.update("https://www.youtube.com/channel/UC1", with: look([video(4, soon: true), video(3), video(2), video(1)]))
        check(fresh.map(\.key) == [video(3).key] && store.all[0].fresh.count == 2, "yangisi yuklanadi, e'lon qilingani kutadi")
        check(store.update("https://www.youtube.com/channel/UC1", with: look([video(4), video(3), video(2)])).map(\.key) == [video(4).key], "çiqqaç u ham yuklanadi")
        check(store.update("https://www.youtube.com/channel/UC1", with: look([video(4), video(3), video(2)])).isEmpty, "ikkinçi marta yuklanmaydi")
        check(store.update("https://www.youtube.com/channel/UC1", with: look([])).isEmpty && store.all[0].videos.count == 3, "böş javob röyxatni öçirmaydi")
        store.opened("https://www.youtube.com/channel/UC1/videos")
        check(store.all[0].fresh.isEmpty, "oçilgaç yangilik soni nolga tuşadi")
        check(ChannelStore(file: file).all == store.all, "kanallar saqlanadi")
        func run(_ link: String, _ days: [Int?], turns: [Int] = [], on: Bool = true, soon: Set<Int> = []) -> News.Run {
            News.Run(link: link, videos: days.enumerated().map { n, d in
                var v = FoundVideo(link: "https://e.x/\(link)/\(n)"); v.date = d.map { Date(timeIntervalSince1970: Double($0) * 86400) }; v.upcoming = soon.contains(n); return v
            }, turns: turns, goesOn: on)
        }
        func said(_ n: News) -> String { n.videos.map { $0.link.replacingOccurrences(of: "https://e.x/", with: "").replacingOccurrences(of: "/", with: "") }.joined(separator: " ") }
        check(said(News([run("a", [9, 7, 5], on: false), run("b", [8, 6], on: false)])) == "a0 b0 a1 b1 a2", "Asosiyda yangisi birinçi")
        let two = News([run("a", [9, 7, 5]), run("b", [8, 6, 1])])
        check(said(two) == "a0 b0 a1 b1 a2" && two.next.first == "a", "noma'lum joygaça körsatiladi: \(said(two)) \(two.next)")
        check(said(News([run("a", [9, 7, 5, 5, 3], turns: [0, 0, 0, 1, 1], on: false), run("b", [8, 6, 1])])) == "a0 b0 a1 b1 a2 a3 a4 b2", "davomi oxiriga qöşiladi")
        check(said(News([run("a", [5, 5, 5, 5], turns: [0, 0, 1, 1]), run("b", [5, 5, 5, 5], turns: [0, 0, 2, 2])])) == "a0 b0 a1 b1 a2 a3 b2 b3", "bir xil sanada ham joyi özgarmaydi")
        check(said(News([run("a", [9, 7, 8, 5], on: false)])) == "a0 a1 a2 a3", "taxminiy sana kanal tartibini buzmaydi")
        check(said(News([run("a", [20, 9, 7], on: false, soon: [0])])) == "a1 a2", "e'lon qilingani yangilik emas")
        let mixed = News([run("a", [100, 300, 200]), run("b", [250, 150])])
        check(said(mixed) == "a1 b0 a2 b1" && mixed.next == ["b"], "boşqa tartibdagi röyxat: \(said(mixed)) \(mixed.next)")
        check(said(News([run("a", [nil, nil]), run("b", [5, 4])])) == "b0 b1" && News([]).videos.isEmpty && News([run("a", [nil, nil])]).videos.count == 2, "sanasiz kanal oxirida")
        let many = (0..<700).map { n -> DownloadTask in
            let t = DownloadTask(url: "https://e.x/\(n)", title: "", thumbnail: nil, summary: "", options: DownloadOptions(), manualSpec: nil, isPlaylist: false, formatKinds: [:], expect: DownloadExpectation(video: true))
            t.status = n < 350 ? .queued : .done
            return t
        }
        check(DownloadManager.kept(many).count == 650, "navbatdagi hamma yuklaş saqlanadi: \(DownloadManager.kept(many).count)")

        print("== Qurilmalar")
        var own = DownloadOptions(); own.outputPath = "/tmp/x"; own.fragments = 7; own.quality = .p360; own.subtitles = true; own.clip = ClipRange(start: 1, end: 5)
        let phone = Destination.iphone.options(own, mine: nil)
        let args = YTDLP.formatArgs(phone, manualSpec: nil).joined(separator: " ")
        check(phone.outputPath == "/tmp/x" && phone.fragments == 7 && !phone.subtitles && phone.clip == nil, "papka va tezlik umumiy, qolgani qurilmaniki")
        check(args.contains("dynamic_range=?SDR") && args.contains("vcodec:h264,res:1080") && args.contains("acodec:aac") && args.contains("--merge-output-format mp4"), args)
        check(Destination.computer.options(own, mine: nil).quality == .best && Destination.music.options(own, mine: nil).mode == .audioOnly && Destination.telegram.options(own, mine: nil).quality == .p720, "kompyuter, musiqa, Telegram")
        check(Destination.mine.options(DownloadOptions(), mine: own).quality == .p360 && Destination.mine.options(DownloadOptions(), mine: own).clip == nil, "öz sozlamasi")
        check(SizeGuess.bytes(600, phone).map { (200_000_000...300_000_000).contains($0) } == true && SizeGuess.bytes(600, Destination.computer.options(own, mine: nil)) == nil, "hajm taxmini faqat asosi borida")

        print("== Navbat")
        var clock = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 21))!
        let q = DownloadManager(history: DownloadHistory(store: nil))
        q.now = { clock }
        q.maxConcurrent = 1
        q.nightOnly = true
        func job(_ n: Int) -> DownloadTask {
            DownloadTask(url: "https://example.com/\(n)", title: "\(n)", thumbnail: nil, summary: "", options: DownloadOptions(), manualSpec: nil, isPlaylist: false, formatKinds: [:])
        }
        let jobs = (1...3).map(job)
        jobs.forEach(q.enqueue)
        check(jobs.allSatisfy { $0.status == .queued }, "soat 21:00 da navbat tunni kutadi")
        q.moveToFront(jobs[2])
        check(q.open.map(\.title) == ["3", "1", "2"], "yuqoriga: \(q.open.map(\.title))")
        // The engine is missing here, so whatever is started fails at once: that shows what was started.
        q.startNow(jobs[1])
        check(jobs[1].status == .failed && jobs[0].status == .queued, "«hozir boşla» faqat bittasini boşlaydi")
        clock = clock.addingTimeInterval(5 * 3600 + 60)
        var said: [DownloadManager.AfterAll] = []
        q.onAllDone = { said.append($0) }
        q.afterAll = .sleep
        q.pump()
        check(jobs.allSatisfy { $0.status == .failed }, "02:01 da navbat boşlandi")
        check(said == [.sleep] && q.afterAll == .nothing, "tugagaç uxlaş bir marta aytiladi: \(said)")
        let utc = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Tashkent")!; return c }()
        let evening = utc.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23))!, early = utc.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 1))!
        check(DownloadManager.nextNight(after: evening, utc) == evening.addingTimeInterval(3 * 3600) && DownloadManager.nextNight(after: early, utc) == early.addingTimeInterval(3600), "keyingi soat 02:00")

        print("== Fayl nomlari")
        for (name, title, quality) in [("Big Bunny [aqz-KE-bpKQ] [2160p60 HDR10 VP9].mkv", "Big Bunny", "2160p60 HDR10 VP9"), ("Song [Live] [aqz-KE-bpKQ] [VBR].mp3", "Song [Live]", "VBR"),
                                       ("Big Bunny [aqz-KE-bpKQ] [2160p60 VP9] (H.264) (2).mp4", "Big Bunny", "H.264"), ("007 - Lesson [aqz-KE-bpKQ].flac", "Lesson", nil),
                                       ("Clip [76979871] [1080p H.264] [0.10-0.20].mp4", "Clip", "1080p H.264, 0.10-0.20"), ("Plain name.mp4", "Plain name", nil), ("Talk (part 2).mp4", "Talk (part 2)", nil)] as [(String, String, String?)] {
            let r = SavedFile.read(name)
            check(r.title == title && r.quality == quality, "\(name) → \(r.title) | \(r.quality ?? "-")")
        }

        print("== Film lentasi")
        let strip = FilmStrip(analysis: try! JSONSerialization.data(withJSONObject: ["duration": 635, "formats": [
            ["format_id": "sb3", "width": 48, "fps": 0.157, "rows": 10, "columns": 10, "fragments": [["url": "https://i/L0.jpg"]]],
            ["format_id": "sb2", "width": 80, "fps": 0.2, "rows": 10, "columns": 10, "fragments": [["url": "https://i/a.jpg"], ["url": "https://i/b.jpg"]]]] as [[String: Any]]] as [String: Any]), count: 8)
        check(strip?.frames.count == 8 && strip?.frames.first?.sheet.absoluteString == "https://i/a.jpg" && strip?.frames.last?.sheet.absoluteString == "https://i/b.jpg", "8 kadr: \(strip?.frames.map { "\($0.row):\($0.column)" } ?? [])")

        print("== Tayyor faylni öğiriş")
        let sample = URL(fileURLWithPath: dir + "/Namuna [aqz-KE-bpKQ] [720p VP9].mkv")
        let made = try? await ProcessRunner.run(m.tools.ffmpeg!, ["-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=s=2560x1440:r=30:d=3", "-f", "lavfi", "-i", "sine=d=3", "-c:v", "libvpx-vp9", "-deadline", "realtime", "-cpu-used", "8", "-c:a", "libopus", sample.path])
        check(made?.status == 0, "namuna: 1440p VP9 MKV")
        guard let f = SavedFile(path: sample.path, key: nil) else { check(false, "namuna öqildi"); return }
        check(f.key == "youtube aqz-KE-bpKQ" && !f.isMusic && f.size > 0, "kutubxona uni taniydi")
        for (d, ext, codec) in [(Destination.telegram, "mp4", "h264"), (.music, "mp3", nil)] as [(Destination, String, String?)] {
            m.convert(f, for: d)
            let t = m.downloads.tasks[0]
            await wait({ t.isFinished }, timeout: 60)
            let out = t.outputFiles.first
            let media: FileMedia? = if let out { await MediaInspector.inspect(out, ffprobe: m.tools.ffprobe!) } else { nil }
            check(t.status == .done && t.outputFiles.count == 1 && out?.pathExtension == ext && media?.video?.codec == codec && media?.audio.count == 1
                  && (codec == nil || media?.video?.height == 720) && FileManager.default.fileExists(atPath: sample.path),
                  "\(d.rawValue): \(out?.lastPathComponent ?? "-") \(media?.summary ?? t.errorMessage ?? "-"), asli joyida")
        }
        try? FileManager.default.removeItem(at: sample)
        m.convert(f, for: .iphone)
        await wait({ m.downloads.tasks[0].isFinished }, timeout: 20)
        check(m.downloads.tasks[0].status == .failed && m.downloads.tasks[0].errorMessage == L("lib.gone"), "yöqolgan fayl: \(m.downloads.tasks[0].errorMessage ?? "-")")
        try? FileManager.default.removeItem(at: file)
    }

    /// Names in Russian for 20 real videos, asked for once: a list, not the videos themselves.
    @MainActor
    static func checkNames(_ m: AppModel) async {
        MacLanguages.told = ["ru-UZ"]
        defer { MacLanguages.told = [] }
        let ids = ["0e3GPea1Tyg", "s72dhTVYKtM", "4SNThp0YiU4", "2isYuQZMbdU", "QjvpjXdgugA", "9WEQts7b8Pw", "C9Qfcjf7L-I", "e-P5IFTqB98", "zUyH3XhpLTo", "3pAnRKD4raY",
                   "sgIqRwvaBw4", "kK1QciF-t5k", "KZX_c6zfJ2w", "GQZ3R81iyE0", "88Q8-pOM9Ss", "aqz-KE-bpKQ", "LXb3EKWsInQ", "QqsLTNkzvaY", "ijixQdQ92Qk", "vXVRs_Sar6Y"]
        let videos = ids.map { id in var v = FoundVideo(link: "https://www.youtube.com/watch?v=" + id); v.title = "?"; return v }
        let from = Date()
        Titles.shared.want(videos)
        while Date().timeIntervalSince(from) < 20, !videos.contains(where: { $0.name != "?" }) { try? await Task.sleep(for: .milliseconds(50)) }
        let there = videos.filter { $0.name != "?" }, russian = there.filter { $0.name.range(of: "[а-яА-Я]{3}", options: .regularExpression) != nil }
        check(there.count >= 18, String(format: "%d ta videodan %d tasining nomi %.1f soniyada", videos.count, there.count, Date().timeIntervalSince(from)))
        check(russian.count >= 7, "ruscha nomlar: \(russian.count), masalan \(russian.prefix(3).map(\.name))")
        check(there.contains { v in !russian.contains { $0.key == v.key } }, "tarjimasi yöqlari öz nomida")
    }

    /// A real search and a real channel that go on when more is asked for. YouTube is asked for few pages only.
    @MainActor
    static func checkPages(_ m: AppModel) async {
        func good(_ all: [FoundVideo]) -> Bool {
            all.allSatisfy { $0.cover != nil && !$0.title.isEmpty && $0.historyKey?.hasPrefix("youtube ") == true && YTDLP.youtubeID($0.link) != nil && $0.channel != nil } && Set(all.map(\.key)).count == all.count
        }
        print("== Qidiruv pastga davom etadi")
        let begin = Date()
        m.urlText = "mountains"
        m.find()
        await wait({ !m.isSearching }, timeout: 40)
        let first = m.listing?.videos ?? []
        check(first.count >= 12 && good(first), "birinçi hovuç: \(first.count) ta video, \(String(format: "%.1f", Date().timeIntervalSince(begin))) s, xato: \(m.searchError ?? "yöq")")
        for _ in 0..<2 {
            let had = m.listing?.videos.count ?? 0, t = Date()
            m.tail?.more()
            await wait({ m.tail?.isBusy == false }, timeout: 40)
            let all = m.listing?.videos ?? []
            check(all.count > had && good(all) && m.tail?.error == nil, "keyingisi: \(had) → \(all.count), \(String(format: "%.1f", Date().timeIntervalSince(t))) s \(m.tail?.error ?? "")")
        }
        print("== Kanal pastga davom etadi")
        m.visit(Channel(link: "https://www.youtube.com/@BlenderOfficial", name: "Blender"))
        await wait({ !m.isSearching }, timeout: 40)
        let had = m.listing?.videos ?? []
        check(had.count >= 12 && good(had) && had.first?.date != nil && had.allSatisfy { $0.channel == "Blender" }, "\(had.count) ta video \(m.searchError ?? "")")
        m.tail?.more()
        await wait({ m.tail?.isBusy == false }, timeout: 40)
        check((m.listing?.videos.count ?? 0) > had.count && good(m.listing?.videos ?? []), "\(had.count) → \(m.listing?.videos.count ?? 0) \(m.tail?.error ?? "")")
        m.clearInfo()

        print("== Kanallardan yangi pastga davom etadi")
        for (link, name) in [("https://www.youtube.com/@BlenderOfficial", "Blender"), ("https://www.youtube.com/@kurzgesagt", "Kurzgesagt – In a Nutshell")] {
            m.channels.follow(Channel(link: link, name: name))
            await m.lookAt(link, olderThan: 0)
        }
        let news = m.news.videos
        check(news.count >= 24 && good(news) && Set(news.compactMap(\.channel)).count == 2, "\(news.count) ta video, \(Set(news.compactMap(\.channel)))")
        var was = news
        for _ in 0..<3 {
            let t = Date()
            m.moreNews()
            await wait({ m.news.videos.count >= was.count + 12 || m.newsTail.error != nil }, timeout: 40)
            let all = m.news.videos
            check(all.count >= was.count + 12 && good(all) && Array(all.prefix(was.count)) == was, "\(was.count) → \(all.count), \(String(format: "%.1f", Date().timeIntervalSince(t))) s \(m.newsTail.error ?? "")")
            was = all
        }
        // One channel may have put out a hundred videos in the month where the other had none; what isn't shown must be older than everything that is.
        let dates = was.compactMap(\.date), last = dates.last ?? .distantPast, there = Set(was.map(\.key))
        let hidden = m.channels.all.flatMap(m.videos).filter { !there.contains($0.key) && !$0.upcoming }
        check(zip(dates, dates.dropFirst()).allSatisfy { $1 <= $0.addingTimeInterval(86400) }, "sana tartibida, oxirgisi \(last.formatted(date: .abbreviated, time: .omitted))")
        check(!hidden.isEmpty && hidden.allSatisfy { ($0.date ?? .distantPast) <= last }, "hali körinmagan \(hidden.count) tasi undan eski: \(hidden.prefix(2).map { "\($0.channel ?? "-") \($0.date?.formatted(date: .abbreviated, time: .omitted) ?? "-")" })")

        print("== Kanal qidiruvi pastga davom etadi")
        m.picker.now("music")
        await wait({ m.picker.found != nil || m.picker.problem != nil }, timeout: 40)
        let some = m.picker.found?.count ?? 0
        check(some >= 15, "\(some) ta kanal \(m.picker.problem ?? "")")
        m.picker.more()
        await wait({ m.picker.tail?.isBusy == false }, timeout: 40)
        check((m.picker.found?.count ?? 0) > some && m.picker.found?.allSatisfy { !$0.name.isEmpty && $0.link.contains("youtube.com/") } == true, "\(some) → \(m.picker.found?.count ?? 0) \(m.picker.tail?.error ?? "")")
        m.picker.stop()
    }

    /// The real sites: a search, a channel, a video with one click, the others of its channel.
    @MainActor
    static func checkSearch(_ m: AppModel, _ dir: String) async {
        print("== Haqiqiy qidiruv")
        m.options.outputPath = dir
        m.tab = .fast
        let begin = Date()
        m.urlText = "blender open movie"
        m.find()
        check(m.isSearching && m.listing?.kind == .search("blender open movie"), "qidiruv boşlandi")
        await wait({ !m.isSearching }, timeout: 40)
        let all = m.listing?.videos ?? []
        check(all.count > 10 && all.allSatisfy { $0.cover != nil && !$0.title.isEmpty && $0.historyKey != nil }, "\(all.count) ta video, \(String(format: "%.1f", Date().timeIntervalSince(begin))) s, xato: \(m.searchError ?? "yöq")")
        check(m.subject?.key == all.first?.key, "birinçisi yon panelda")
        await wait({ m.currentInfo != nil || m.analyzeError != nil }, timeout: 40)
        check(m.currentInfo?.formats.isEmpty == false, "sifatlari topildi: \(m.currentInfo?.maxRes ?? 0)p \(m.analyzeError ?? "")")
        check(m.filmStrip(8) != nil, "lenta uçun kadrlar bor")

        print("== Kanal")
        let channels = (try? await m.findChannels("Blender")) ?? []
        check(channels.contains { $0.name == "Blender" && $0.picture != nil }, "nomi böyiça: \(channels.map(\.name))")
        let one = try? await m.findChannels("https://www.youtube.com/@BlenderOfficial")
        check(one?.first?.name == "Blender" && one?.first?.picture != nil && (one?.first?.videos.count ?? 0) > 5 && one?.first?.videos.first?.date != nil, "havolasi böyiça: \(one?.first?.videos.count ?? 0) ta video")
        if let c = one?.first {
            m.follow(c)
            await wait({ m.channels.busy.isEmpty && m.channels[c.link]?.checked != nil }, timeout: 40)
            check(m.news.videos.count > 5, "Asosiyda \(m.news.videos.count) ta video")
        }

        print("== Havola va kanalining boşqa videolari")
        m.open("https://www.youtube.com/watch?v=aqz-KE-bpKQ")
        await wait({ !m.isAnalyzing }, timeout: 40)
        await wait({ m.listing?.others.isEmpty == false }, timeout: 40)
        check(m.listing?.kind == .link && m.subject?.title.contains("Big Buck Bunny") == true && (m.listing?.others.count ?? 0) > 5, "\(m.listing?.others.count ?? 0) ta boşqa video")

        print("== Bir bosişda: Telegram, qidiruvdagi qisqa video")
        guard let short = all.filter({ ($0.duration ?? 999) < 200 }).min(by: { ($0.duration ?? 0) < ($1.duration ?? 0) }) ?? all.min(by: { ($0.duration ?? 9999) < ($1.duration ?? 9999) }) else { return }
        m.last = .telegram
        m.quick(short)
        m.quick(short)
        check(m.downloads.tasks.count == 1, "ikki marta bosiş bitta yuklaş")
        let t = m.downloads.tasks[0]
        await wait({ t.isFinished }, timeout: 180)
        let v = t.media.first?.video
        check(t.status == .done && t.outputFiles.first?.pathExtension == "mp4" && v?.codec == "h264" && (v.map { min($0.width, $0.height) } ?? 9999) <= 720, "\(short.title) → \(t.media.first?.summary ?? t.errorMessage ?? "-")")
        await wait({ m.saved(short) != nil }, timeout: 10)
        check(m.saved(short) != nil, "kartada «Yuklangan»: \(m.saved(short)?.title ?? "-")")
        m.last = .computer
        for c in m.channels.all { m.channels.unfollow(c.link) }
    }

    @MainActor
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)   // what was found out before a crash is not lost
        let args = CommandLine.arguments
        let outDir = args.count > 1 ? args[1] : NSTemporaryDirectory() + "lumigrab-test"
        let step = args.count > 2 ? args[2] : "all"
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        MacLanguages.told = []   // what this Mac speaks must not change the results
        let m = AppModel.shared
        m.options = DownloadOptions()
        m.options.outputPath = outDir
        // The older checks are about the settings themselves, not about a device.
        m.tab = .custom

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
                m.clearInfo()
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

        if step == "logic" { checkLogic(outDir); await checkMakers(); await checkLine(); await checkWatch(); exit(failures == 0 ? 0 : 1) }
        if step == "pages" { await checkPages(m); exit(failures == 0 ? 0 : 1) }
        if step == "names" { await checkNames(m); exit(failures == 0 ? 0 : 1) }
        if step == "new" { await checkNew(m, outDir); exit(failures == 0 ? 0 : 1) }
        if step == "notices" { await checkNotices(m, outDir); exit(failures == 0 ? 0 : 1) }
        if step == "offers" { await checkOffers(m); exit(failures == 0 ? 0 : 1) }
        if step == "search" { await checkSearch(m, outDir); exit(failures == 0 ? 0 : 1) }
        if step == "heard" { await checkHeard(m, outDir); exit(failures == 0 ? 0 : 1) }
        if step == "cookies" { await checkAccount(m); await checkCookies(m); exit(failures == 0 ? 0 : 1) }
        if step == "playlist" { await checkPlaylist(m, outDir); exit(failures == 0 ? 0 : 1) }
        if step == "traces-run" { await leaveTraces(args[3], args[4]) }
        if step == "traces" { await checkTraces(outDir); print(failures == 0 ? "ALL OK" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1) }
        if step == "nested" { await checkNested(m, outDir, args[3]); exit(failures == 0 ? 0 : 1) }
        if step == "clip" { await checkClip(m, outDir, args[3], args[4]); exit(failures == 0 ? 0 : 1) }
        if step == "peek" { await checkPeek(m, args[3], args[4]); exit(failures == 0 ? 0 : 1) }
        if step == "limit" { await checkLimit(m, outDir, args[3]); exit(failures == 0 ? 0 : 1) }

        if step == "dup" {
            m.options = DownloadOptions()
            m.options.outputPath = outDir
            m.options.mode = .videoAudio
            m.clearInfo()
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
            m.clearInfo()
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
                m.clearInfo()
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
        m.clearInfo()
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
            m.clearInfo()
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
            m.clearInfo()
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
