// Plays real videos without a window on the screen and without a sound.
// Usage: scripts/watchtest.sh <folder with analyses made by the engine: *.json> [step …]
import AppKit
import AVFoundation

@main @MainActor
struct WatchTest {
    static var good = 0, bad = 0
    static func check(_ ok: Bool, _ what: String) { print(ok ? "  ✓ \(what)" : "  ✗ \(what)"); if ok { good += 1 } else { bad += 1 }; fflush(stdout) }
    static func wait(_ seconds: Double, until: () -> Bool) async -> Double? {
        let from = Date()
        while Date().timeIntervalSince(from) < seconds { if until() { return Date().timeIntervalSince(from) }; try? await Task.sleep(for: .milliseconds(50)) }
        return nil
    }
    static func s(_ x: Double?) -> String { x.map { String(format: "%.1f s", $0) } ?? "never" }

    static var folder = URL(fileURLWithPath: "/")
    static var asked: [Bool] = []
    static var spoil = false

    static func make(_ size: NSSize = NSSize(width: 960, height: 540)) -> (Watch, NSWindow) {
        let w = Watch(keeps: false)
        w.habits.muted = true
        w.look = { v, again in
            asked.append(again)
            let data = try Data(contentsOf: folder.appending(path: v.link))
            guard spoil, !again else { return data }
            return Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "hls_variant", with: "hls_nothing").utf8)
        }
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -9000, y: -9000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = w.screen
        window.orderBack(nil)
        w.say = { print("    says: \($0)") }
        return (w, window)
    }
    /// A film on the disk: the one teststream.py has made, or any other.
    static var film: String { ProcessInfo.processInfo.environment["WATCH_FILE"] ?? folder.appending(path: "film.mp4").path }
    static func video(_ name: String) -> Watch.Item { var v = FoundVideo(link: name + ".json"); v.title = name; return .video(v) }

    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        NSApplication.shared.setActivationPolicy(.accessory)
        folder = URL(fileURLWithPath: CommandLine.arguments[1])
        MacLanguages.told = []   // what this Mac speaks must not change the results
        let steps = CommandLine.arguments.count > 2 ? Array(CommandLine.arguments[2...]) : ["quality", "voices", "mac", "mixed", "sound", "again", "sizes", "swap", "file", "held", "boxes"]
        for step in steps {
            print("== \(step)")
            switch step {
            case "quality": await quality()
            case "voices": await voices()
            case "mac": await mac()
            case "ears": await ears()
            case "mixed": await mixed()
            case "sound": await sound()
            case "again": await again()
            case "sizes": await sizes()
            case "swap": await swap()
            case "file": await file()
            case "held": await held()
            case "boxes": await boxes()
            default: check(false, "no such step")
            }
        }
        print("passed \(good), failed \(bad)")
        exit(bad == 0 ? 0 : 1)
    }

    static func quality() async {
        let (w, window) = make()
        w.open(video("hdr"))
        let t = await wait(15) { w.phase == .ready && w.time > 0.3 }
        check(t != nil, "plays after \(s(t)), first in \(w.shownSize ?? "?")")
        check(w.length > 10 && !w.sizes.isEmpty, "length \(Int(w.length)) s, sizes \(w.sizes.map { $0.name + ($0.hdr ? " HDR" : "") })")
        let up = await wait(20) { w.res >= 720 }
        check(up != nil, "rises by itself to \(w.shownSize ?? "?") after \(s(up))")
        _ = await wait(2) { w.hdr }
        check(w.hdr || !AVPlayer.eligibleForHDRPlayback, "HDR \(w.hdr), and this screen can show it: \(AVPlayer.eligibleForHDRPlayback)")
        // Another size: the picture and the sound must not stop.
        var last = w.time, worst = 0.0, back = 0.0, stood = 0.0, seen = Date()
        w.setQuality(480)
        let swapped = await wait(20) {
            if w.time < last - 0.02 { back = max(back, last - w.time) }
            if w.time != last { worst = max(worst, w.time - last); stood = max(stood, Date().timeIntervalSince(seen)); seen = Date(); last = w.time }
            return !w.changingQuality && w.res == 480
        }
        check(swapped != nil, "480p after \(s(swapped)), now \(w.shownSize ?? "?")")
        check(back < 0.4 && worst < 0.9 && stood < 0.9, String(format: "no break: back %.2f, forward %.2f, stood %.2f s", back, worst, stood))
        w.setQuality(1080)
        let hd = await wait(20) { !w.changingQuality && w.res == 1080 }
        check(hd != nil, "1080p after \(s(hd))")
        w.pause()
        try? await Task.sleep(for: .seconds(0.4))
        let stop = w.time
        w.setQuality(nil)
        let auto = await wait(20) { !w.changingQuality }
        try? await Task.sleep(for: .seconds(0.4))
        check(auto != nil && abs(w.time - stop) < 0.1 && !w.wants, "while paused, back to automatic: \(s(auto)), still at the same second")
        w.jump(to: w.length / 2)
        w.play()
        let there = w.length / 2, jumped = await wait(15) { w.time > there + 0.3 && !w.waits }
        check(jumped != nil && w.time < there + 4, "jumps to the middle in \(s(jumped))")
        w.setSpeed(2)
        let a = w.time
        try? await Task.sleep(for: .seconds(2))
        check(abs((w.time - a) - 4) < 0.7, String(format: "twice as fast: %.1f s in 2", w.time - a))
        w.setSpeed(1)
        let b = w.time
        w.hurry(true)
        try? await Task.sleep(for: .seconds(2))
        w.hurry(false)
        check(abs((w.time - b) - 4) < 0.7 && w.speed == 1, String(format: "held down: %.1f s in 2, then as before", w.time - b))
        // What is seen, as a picture.
        let runs = await w.still()
        check(runs?.height == w.res, "a picture out of the stream while it goes: \(runs?.width ?? 0)×\(runs?.height ?? 0) of \(w.shownSize ?? "?")")
        w.pause()
        try? await Task.sleep(for: .seconds(0.5))
        let calm = w.time, stands = await w.still()
        check(stands?.height == w.res && abs(w.time - calm) < 0.05, "and while it stands: \(stands?.width ?? 0)×\(stands?.height ?? 0)")
        if let stands { try? NSBitmapImageRep(cgImage: stands).representation(using: .png, properties: [:])?.write(to: FileManager.default.temporaryDirectory.appending(path: "lumigrab-still.png")) }
        w.play()
        w.setSpeed(2)
        w.habits.next = true
        w.jump(to: w.length - 2)
        let end = await wait(15) { w.ended }
        check(end != nil && w.nextIn == nil, "stops at the end when nothing comes next")
        w.close()
        check(w.item == nil && w.phase == .empty && w.screen.layer?.sublayers?.isEmpty != false, "closes")
        window.close()
    }

    /// How large the picture gets by itself in windows of different sizes.
    static func sizes() async {
        await withTaskGroup(of: Void.self) { group in
            let only = ProcessInfo.processInfo.environment["WIDTH"].flatMap(Double.init)
            for (width, least) in [(280.0, 144), (646, 720), (1280, 1080), (1728, 1440)] where only == nil || only == width {
                group.addTask { @MainActor in
                    let (w, window) = make(NSSize(width: width, height: (width * 9 / 16).rounded()))
                    w.open(video("hdr"))
                    var way: [String] = []
                    let t = await wait(only == nil ? 25 : 45) {
                        if let n = w.shownSize, way.last != n { way.append(n) }
                        return w.res >= least && w.time > 4
                    }
                    check(t != nil, "\(Int(width)) points wide, \(window.backingScaleFactor)x: \(way.joined(separator: " → ")) after \(s(t)), \(Int(w.habits.speed / 1e6)) Mbit")
                    w.close()
                    window.close()
                }
            }
        }
    }

    /// The languages inside the pictures, as YouTube sends them when it is asked with an account.
    static func mixed() async {
        defer { MacLanguages.told = [] }
        func heard(_ w: Watch) -> String { w.voices.first { $0.id == w.voice }?.language ?? "-" }
        func opened(_ w: Watch, _ name: String) async { w.close(); w.open(video(name)); _ = await wait(15) { w.phase == .ready && w.time > 0.2 } }
        let (w, window) = make()
        await opened(w, "mixed")
        check(w.voices.map(\.language) == ["en", "de", "ru"] && w.voices.first?.original == true, "languages: \(w.voices.map(\.name))")
        check(heard(w) == "en" && w.from?.contains("/en-") == true, "a Mac with another language: its own sound, \(w.from ?? "-")")
        check(w.sizes.map(\.res) == [720, 360], "sizes \(w.sizes.map(\.name))")
        MacLanguages.told = ["ru-UZ", "uz"]
        await opened(w, "mixed")
        check(heard(w) == "ru" && w.from?.contains("/ru-") == true, "a Mac in Russian: begins in Russian, \(w.from ?? "-")")
        check(await wait(20) { w.res == 720 } != nil && w.from?.contains("/ru-") == true, "a larger size by itself, still Russian: \(w.from ?? "-")")
        // Another language: the picture goes on, only the sound becomes another one.
        for l in ["de", "en", "ru"] {
            let a = w.time, from = Date()
            w.setVoice(w.voices.first { $0.language == l }!)
            var stood = 0
            let t = await wait(15) { if w.waits { stood += 1 }; return !w.changingQuality }
            let gone = Date().timeIntervalSince(from), way = w.time - a
            _ = await wait(3) { w.from?.contains("/\(l)-") == true }
            check(t != nil && heard(w) == l && w.from?.contains("/\(l)-") == true && abs(way - gone) < 0.5 && stood < 8, "\(l) after \(s(t)), the time went \(String(format: "%.1f of %.1f s", way, gone)), \(w.from ?? "-")")
        }
        w.setQuality(360)
        _ = await wait(15) { !w.changingQuality }
        _ = await wait(3) { w.from?.contains("ru-360") == true }
        check(heard(w) == "ru" && w.from?.contains("ru-360") == true, "360p in the same language: \(w.from ?? "-")")
        w.setQuality(nil)
        w.setVoice(w.voices.first(where: \.original)!)
        await opened(w, "mixed")
        check(heard(w) == "en" && w.habits.voice == "", "its own sound was chosen: the next video too")
        w.setUsualVoice()
        _ = await wait(15) { !w.changingQuality }
        check(heard(w) == "ru" && w.from?.contains("/ru-") == true, "Automatic: Russian again")
        await opened(w, "dubbed")
        check(w.voices.count == 12 && heard(w) == "ru", "after it one of the other kind: \(w.voices.count) languages, Russian")
        w.close()
        window.close()
    }

    /// What the player itself has selected, not what the app believes.
    static func playing(_ w: Watch) async -> String {
        func find(_ l: CALayer?) -> AVPlayer? { (l as? AVPlayerLayer)?.player ?? l?.sublayers?.lazy.compactMap(find).first }
        guard let item = find(w.screen.layer)?.currentItem, let g = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return "-" }
        return item.currentMediaSelection.selectedMediaOption(in: g)?.extendedLanguageTag ?? "-"
    }

    /// A real video with many languages (dubbed.json) on this Mac as it is: nothing about the languages is made up.
    static func ears() async {
        MacLanguages.told = nil
        defer { MacLanguages.told = [] }
        print("  this Mac: \(MacLanguages.near)")
        let (w, window) = make()
        w.open(video("dubbed"))
        _ = await wait(20) { w.phase == .ready && w.time > 1 }
        print("  offered \(w.voices.map { ($0.language ?? "?") + ($0.original ? "*" : "") })")
        check(await playing(w) == w.usualVoice?.language, "opens in \(await playing(w)), the rule says \(w.usualVoice?.language ?? "-")")
        for q in [480, 1080] {
            w.setQuality(q)
            _ = await wait(20) { !w.changingQuality }
            try? await Task.sleep(for: .seconds(1))
            check(await playing(w) == w.usualVoice?.language, "\(q)p: \(await playing(w))")
        }
        w.close()
        window.close()
    }

    /// The sound and the subtitles in the language of the Mac, without a click.
    static func mac() async {
        defer { MacLanguages.told = [] }
        func opened(_ w: Watch, _ name: String) async { w.close(); w.open(video(name)); _ = await wait(15) { w.phase == .ready && w.time > 0.2 } }
        func heard(_ w: Watch) -> String { w.voices.first { $0.id == w.voice }?.language ?? "-" }
        let (w, window) = make()
        var said: [String] = []
        w.say = { said.append($0) }
        for (langs, voice, words, translated) in [(["ru-UZ", "uz"], "ru", "ru", false), (["it-IT"], "it", "it", true), (["uz-UZ"], "en", "uz", true), (["uz-UZ", "fr-CA"], "en", "uz", true), (["ko-KR"], "en", "-", false)] {
            MacLanguages.told = langs
            await opened(w, "dubbed")
            check(heard(w) == voice, "\(langs): the sound is \(heard(w))")
            check((w.words?.language ?? "-") == words && (w.words?.translated ?? false) == translated, "  the subtitles are \(w.words?.language ?? "-")\(w.words?.translated == true ? ", translated" : "")")
            if words != "-" { check(await wait(8) { w.line != nil } != nil, "  and are read: \(w.line ?? "-")") }
            check(w.habits.voice == nil && w.habits.words == nil, "  nothing counts as chosen by the user")
        }
        MacLanguages.told = ["ru-UZ"]
        await opened(w, "dubbed")
        check(await wait(3) { w.waits || w.time > 1 } != nil && !w.waits, "plays on without a stop")
        w.setQuality(480)
        _ = await wait(15) { !w.changingQuality }
        check(heard(w) == "ru" && w.words?.language == "ru", "another size: both stay")
        w.setQuality(nil)
        w.setVoice(w.voices.first(where: \.original)!)
        w.setWords(nil)
        await opened(w, "dubbed")
        check(heard(w) == "en" && w.words == nil, "its own sound and no subtitles were chosen: the next video too")
        w.setVoice(w.voices.first { $0.language == "de" }!)
        w.setWords(w.tracks.first { $0.language == "ja" }!)
        await opened(w, "dubbed")
        check(heard(w) == "de" && w.words?.language == "ja", "German and Japanese were chosen: the next video too")
        w.setUsualVoice(); w.setUsualWords()
        check(heard(w) == "ru" && w.words?.language == "ru" && w.habits.voice == nil && w.habits.words == nil, "Automatic: Russian at once")
        await opened(w, "bunny")
        check(w.words == nil && w.wants && said.isEmpty, "a video with nothing to choose from: plays, says nothing \(said)")
        // YouTube is often too busy to translate: said once, and not asked for the next video.
        MacLanguages.told = ["uz"]
        let look = w.look
        w.look = { v, again in Data(String(decoding: try await look(v, again), as: UTF8.self).replacingOccurrences(of: "uz translated.srt", with: "nothing.srt").replacingOccurrences(of: "uz%20translated.srt", with: "nothing.srt").utf8) }
        await opened(w, "dubbed")
        check(await wait(12) { !said.isEmpty } != nil && w.words == nil && w.phase == .ready, "no translation: \(said)")
        await opened(w, "dubbed")
        try? await Task.sleep(for: .seconds(3))
        check(said.count == 1 && w.words == nil, "the next video doesn't ask again")
        check(w.habits.words == nil, "and the choice is still automatic")
        w.close()
        window.close()
    }

    static func voices() async {
        let (w, window) = make()
        w.open(video("dubbed"))
        let t = await wait(15) { w.phase == .ready && w.time > 0.3 }
        check(t != nil, "plays after \(s(t))")
        check(w.voices.count > 10 && w.voices.first?.original == true && w.voice == w.voices.first?.id, "\(w.voices.count) languages, starts with its own: \(w.voices.first?.name ?? "?")")
        guard let ru = w.voices.first(where: { $0.language == "ru" }) else { return check(false, "has Russian") }
        w.setVoice(ru)
        check(w.voice == ru.id && w.habits.voice == "ru", "Russian is chosen and remembered")
        check(w.words == nil, "no subtitles by themselves in a language it doesn't have")
        try? await Task.sleep(for: .seconds(1.5))
        check(!w.waits, "goes on in it")
        w.setQuality(480)
        _ = await wait(15) { !w.changingQuality }
        check(w.voice == ru.id, "the language stays with another size")
        check(w.tracks.count > 5 && w.tracks.last?.auto == true, "\(w.tracks.count) subtitles, \(w.source?.translations.count ?? 0) translations")
        w.setWords(w.tracks.first { $0.language == "ru" } ?? w.tracks.first)
        let line = await wait(15) { w.line != nil }
        check(line != nil, "subtitles after \(s(line)): \(w.line?.replacingOccurrences(of: "\n", with: " / ") ?? "")")
        check((w.source?.chapters.count ?? 0) > 3 && w.source?.strip != nil, "chapters \(w.source?.chapters.count ?? 0), little pictures \(w.source?.strip?.frames.count ?? 0)")
        // The next video in the same language, with the same subtitles.
        w.open(video("bunny"))
        _ = await wait(15) { w.phase == .ready && w.time > 0.2 }
        check(w.habits.voice == "ru" && w.voice != nil, "a video without Russian plays in its own language")
        w.open(video("dubbed"))
        _ = await wait(15) { w.phase == .ready && w.time > 0.2 }
        check(w.voices.first { $0.id == w.voice }?.language == "ru" && w.words?.language == "ru", "back in the first one: Russian again")
        w.close()
        window.close()
    }

    static func sound() async {
        let (w, window) = make()
        w.habits.work = SoundWork(steady: false, voice: true)
        w.open(video("dubbed"))
        func inStep(_ what: String, _ within: Double = 12) async {
            let t = await wait(within) { w.soundGap != nil }
            try? await Task.sleep(for: .seconds(1.2))
            var gaps: [Double] = []
            for _ in 0..<20 { if let g = w.soundGap { gaps.append(abs(g)) }; try? await Task.sleep(for: .milliseconds(100)) }
            check(t != nil && gaps.count == 20 && gaps.max()! < 0.05, "\(what): own sound after \(s(t)), at most \(Int((gaps.max() ?? 9) * 1000)) ms from the picture")
        }
        await inStep("voice boost")
        w.jump(to: 300)
        check(w.soundGap == nil, "a jump begins with the usual sound")
        await inStep("after a jump")
        w.setSpeed(1.5)
        await inStep("faster")
        w.setSpeed(1)
        w.setVoice(w.voices.first { $0.language == "ru" }!)
        await inStep("in Russian")
        w.setWork(SoundWork(steady: true, voice: true))
        await inStep("both")
        w.pause()
        try? await Task.sleep(for: .seconds(1))
        w.play()
        await inStep("after a pause")
        w.setQuality(480)
        _ = await wait(15) { !w.changingQuality }
        await inStep("in another size")
        // Longer than one piece of ten seconds.
        try? await Task.sleep(for: .seconds(12))
        await inStep("after a while", 1)
        w.setWork(SoundWork())
        try? await Task.sleep(for: .seconds(0.6))
        check(w.soundGap == nil, "switched off: the usual sound")
        w.close()
        window.close()
    }

    /// One size after another, in a language of its own and with the sound worked on.
    static func swap() async {
        let (w, window) = make()
        w.habits.work = SoundWork(steady: true)
        w.open(video("dubbed"))
        _ = await wait(12) { w.soundGap != nil }
        w.jump(to: 300)
        w.setVoice(w.voices.first { $0.language == "ru" }!)
        for size in [480, 720, 480, 360, 480] {
            w.setQuality(size)
            _ = await wait(15) { !w.changingQuality }
            let from = w.time
            try? await Task.sleep(for: .seconds(2.2))
            check(abs(w.soundGap ?? 9) < 0.05 && w.time - from > 1.2, "\(w.shownSize ?? "?") goes on, the sound in step")
        }
        w.close()
        window.close()
    }

    static func again() async {
        let (w, window) = make()
        spoil = true
        asked = []
        w.open(video("bunny"))
        let t = await wait(20) { w.phase == .ready || w.phase != .asking }
        if case .failed(let text) = w.phase { check(!text.isEmpty, "an address that is gone: \(text)") } else { check(false, "should have failed, \(s(t))") }
        w.retry()
        let r = await wait(20) { w.phase == .ready && w.time > 0.3 }
        check(r != nil && asked == [false, true], "again with new addresses: plays after \(s(r))")
        spoil = false
        w.close()
        window.close()
    }

    /// Every box macOS can't open itself, made out of one film with ffmpeg.
    static func boxes() async {
        let bin = ToolLocator.binDir, dir = FileManager.default.temporaryDirectory.appending(path: "boxes-\(UUID().uuidString)")
        let path = film
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try? Data(";FFMETADATA1\n[CHAPTER]\nTIMEBASE=1/1\nSTART=0\nEND=6\ntitle=Boşi\n[CHAPTER]\nTIMEBASE=1/1\nSTART=6\nEND=20\ntitle=Davomi\n".utf8).write(to: dir.appending(path: "c.txt"))
        try? Data("1\n00:00:01,000 --> 00:00:05,000\nSalom\n\n2\n00:00:07,000 --> 00:00:09,000\nHayr\n".utf8).write(to: dir.appending(path: "s.srt"))
        var tools = Tools()
        tools.ffmpeg = bin.appending(path: "ffmpeg"); tools.ffprobe = bin.appending(path: "ffprobe")
        let cases: [(String, [String], Bool)] = [
            ("h264-vorbis-srt.mkv", ["-i", dir.path + "/s.srt", "-i", dir.path + "/c.txt", "-map_chapters", "2", "-map", "0:v:0", "-map", "0:a:0", "-map", "1", "-c:v", "copy", "-c:a", "libvorbis", "-metadata:s:s:0", "language=uzb"], true),
            ("av1-opus.mkv", ["-t", "8", "-vf", "scale=640:-2", "-c:v", "libsvtav1", "-preset", "10", "-c:a", "libopus"], true),
            ("vp9-opus.webm", ["-t", "8", "-vf", "scale=640:-2", "-c:v", "libvpx-vp9", "-deadline", "realtime", "-cpu-used", "8", "-c:a", "libopus"], true),
            ("sound.opus", ["-vn", "-c:a", "libopus"], true),
            ("vp8-vorbis.webm", ["-t", "4", "-vf", "scale=320:-2", "-c:v", "libvpx", "-deadline", "realtime", "-c:a", "libvorbis"], false),
        ]
        for (name, how, plays) in cases {
            let to = dir.appending(path: name)
            let r = try? await ProcessRunner.run(tools.ffmpeg!, ["-v", "error", "-nostdin", "-y", "-i", path] + how + [to.path])
            guard r?.status == 0, let f = SavedFile(path: to.path, key: nil) else { check(false, "\(name) couldn't be made: \(r?.stderr.suffix(200) ?? "")"); continue }
            let (w, window) = make()
            w.tools = { tools }
            w.open(.file(f))
            if plays {
                let t = await wait(15) { w.phase == .ready && w.time > 0.2 }
                check(t != nil && w.length > 3, "\(name): plays after \(s(t)), \(w.shownSize ?? "sound"), \(Int(w.length)) s \(t == nil ? "\(w.phase)" : "")")
                w.jump(to: w.length / 2)
                check(await wait(4) { w.time > w.length / 2 + 0.3 } != nil, "  goes on after a jump")
                w.setWork(SoundWork(voice: true))
                check(await wait(6) { w.soundGap.map { abs($0) < 0.05 } ?? false } != nil, "  its sound can be worked on")
                if name.contains("srt") {
                    _ = await wait(3) { w.source?.chapters.isEmpty == false }
                    check(w.source?.chapters.map(\.title) == ["Boşi", "Davomi"] && abs((w.source?.chapters.last?.start ?? 0) - 6) < 0.1, "  chapters inside are found: \(w.source?.chapters.map(\.title) ?? [])")
                    w.peeks?.look(at: 10)
                    let peek = await wait(3) { w.peeks?.picture != nil }
                    check(peek != nil, "  a little picture after \(s(peek))")
                    check(w.tracks.map(\.language).contains { $0.hasPrefix("uz") }, "  subtitles inside are found: \(w.tracks.map(\.name))")
                    w.setWords(w.tracks.first)
                    w.jump(to: 1.6)
                    _ = await wait(5) { w.line == "Salom" }
                    var gone = 0
                    for _ in 0..<20 { if w.line != "Salom" { gone += 1 }; try? await Task.sleep(for: .milliseconds(50)) }
                    check(gone == 0, "  shown without flickering: \(w.line ?? "-"), missing \(gone) of 20")
                    check(await wait(5) { w.line == nil } != nil && abs(w.time - 5) < 0.5, "  gone when it is over, at \(w.time)")
                    check(await wait(5) { w.line == "Hayr" } != nil && abs(w.time - 7) < 0.5, "  the next one in its time, at \(w.time)")
                    w.jump(to: 12)
                    try? await Task.sleep(for: .milliseconds(700))
                    check(w.line == nil, "  nothing where nothing is said")
                }
            } else {
                _ = await wait(10) { if case .failed = w.phase { true } else { false } }
                check(w.phase == .failed(L("lib.noPlayer")), "\(name): says that it can't")
            }
            w.close()
            window.close()
            try? await Task.sleep(for: .milliseconds(200))
            check(((try? FileManager.default.contentsOfDirectory(atPath: Repack.folder.path)) ?? []).isEmpty, "  nothing is left behind")
        }
    }

    /// Held down again and again: twice as fast at once, and as before when it is let go.
    static func held() async {
        for name in ["hdr", "bunny"] {
            let (w, window) = make()
            w.open(video(name))
            _ = await wait(15) { w.phase == .ready && w.time > 1 }
            for n in 1...4 {
                try? await Task.sleep(for: .seconds(0.7))
                let a = w.time
                w.hurry(true)
                var waited = 0
                for _ in 0..<30 { if w.waits { waited += 1 }; try? await Task.sleep(for: .milliseconds(50)) }
                let b = w.time
                w.hurry(false)
                try? await Task.sleep(for: .seconds(1))
                check(b - a > 2.2 && abs(w.time - b - 1) < 0.5, String(format: "\(name) %d: %.1f s in 1.5 while held (waited %d of 30), then %.1f s in 1; \(w.shownSize ?? "?"), loaded %.0f s", n, b - a, waited, w.time - b, w.loaded - w.time))
            }
            // Changes of mind, one right after another, also after a jump.
            for n in 1...5 {
                if n > 3 { w.jump(to: w.length / 2); _ = await wait(5) { !w.waits && w.time > w.length / 2 + 0.3 } }
                w.setSpeed(2)
                try? await Task.sleep(for: .seconds(1))
                w.setSpeed(1)
                let a = w.time
                w.hurry(true)
                var way: [String] = []
                for _ in 0..<30 { way.append(String(format: "%.1f%@", w.time - a, w.waits ? "w" : "")); try? await Task.sleep(for: .milliseconds(50)) }
                let b = w.time
                w.hurry(false)
                check(b - a > 2.2, String(format: "\(name), 2× → 1× → held %d: %.1f s in 1.5", n, b - a) + (b - a > 2.2 ? "" : " " + way.joined(separator: " ")))
                try? await Task.sleep(for: .seconds(0.5))
            }
            w.close()
            window.close()
        }
    }

    static func file() async {
        let (w, window) = make()
        guard let f = SavedFile(path: film, key: nil) else { return check(false, "no film.mp4") }
        w.tools = {
            var t = Tools()
            t.ffmpeg = ToolLocator.binDir.appending(path: "ffmpeg"); t.ffprobe = ToolLocator.binDir.appending(path: "ffprobe")
            return t
        }
        w.open(.file(f))
        let t = await wait(20) { w.phase == .ready && w.time > 0.2 }
        try? await Task.sleep(for: .seconds(1))
        check(t != nil && w.length > 1, "a file plays after \(s(t)), \(w.shownSize ?? "?")\(w.hdr ? " HDR" : ""), \(Int(w.length)) s")
        check(w.canShape && w.sizes.isEmpty, "its sound can be worked on, its size is what it is")
        w.setWork(SoundWork(steady: true))
        let own = await wait(6) { w.soundGap != nil }
        try? await Task.sleep(for: .seconds(1))
        check(own != nil && abs(w.soundGap ?? 9) < 0.05, "own sound after \(s(own)), \(Int(abs(w.soundGap ?? 9) * 1000)) ms from the picture")
        w.close()
        window.close()
    }
}
