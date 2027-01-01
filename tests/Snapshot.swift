// Renders the app's SwiftUI screens offscreen to PNG files (no screen access needed).
// With "demo" in place of a link it uses made-up video data: no network site is asked for anything but cover pictures.
import AppKit
import SwiftUI

@main
struct Snapshot {
    /// A window that stays beside every screen; an ordinary one is brought back by the system.
    final class Outside: NSWindow { override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r } }

    @MainActor
    static func render<V: View>(_ view: V, size: CGSize, to path: String, dark: Bool = false, first: ((NSWindow) async -> Void)? = nil) async {
        let host = NSHostingView(rootView: view.background(Theme.background).tint(Theme.accent).environment(AppModel.shared)
            .environment(\.layoutDirection, Localizer.shared.isRTL ? .rightToLeft : .leftToRight).environment(\.locale, Localizer.shared.locale))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let win = Outside(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        win.appearance = host.appearance
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        host.safeAreaRegions = []
        win.contentView = host
        win.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        win.orderFrontRegardless()
        if let first {
            try? await Task.sleep(nanoseconds: 400_000_000)
            await first(win)
        }
        for _ in 0..<7 {
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        win.orderOut(nil)
        print("saved \(path)")
    }

    static func demoVideo(_ id: String, _ title: String, hdr: Bool, dubbed: Bool = false) -> [String: Any] {
        var formats: [[String: Any]] = []
        for (n, h) in [2160, 1440, 1080, 720, 480, 360, 240, 144].enumerated() {
            let w = h * 16 / 9, mb = Double(h * h) / 5200
            if hdr, h <= 2160 {
                formats.append(["format_id": "\(701 - n)", "ext": "mp4", "width": w, "height": h, "fps": 60, "vcodec": "av01.0.13M.10",
                                "acodec": "none", "dynamic_range": "HDR10", "tbr": mb * 12, "filesize": Int(mb * 1_400_000)])
            }
            formats.append(["format_id": "\(315 - n)", "ext": "webm", "width": w, "height": h, "fps": 60, "vcodec": "vp9",
                            "acodec": "none", "dynamic_range": "SDR", "tbr": mb * 11, "filesize": Int(mb * 1_250_000)])
            if h <= 1080 {
                formats.append(["format_id": "\(137 - n)", "ext": "mp4", "width": w, "height": h, "fps": 30, "vcodec": "avc1.640028",
                                "acodec": "none", "dynamic_range": "SDR", "tbr": mb * 10, "filesize": Int(mb * 1_100_000)])
            }
        }
        for (i, lang) in (dubbed ? ["en", "ru", "uz", "es", "de"] : ["en"]).enumerated() {
            formats.append(["format_id": "251-\(i)", "ext": "webm", "vcodec": "none", "acodec": "opus", "abr": 135, "tbr": 135, "filesize": 10_400_000,
                            "audio_channels": 2, "asr": 48000, "language": lang, "language_preference": i == 0 ? 10 : -1,
                            "format_note": i == 0 ? "English original, medium" : "medium"])
            formats.append(["format_id": "140-\(i)", "ext": "m4a", "vcodec": "none", "acodec": "mp4a.40.2", "abr": 129, "tbr": 129, "filesize": 10_100_000,
                            "audio_channels": 2, "asr": 44100, "language": lang, "language_preference": i == 0 ? 10 : -1])
        }
        return ["id": id, "title": title, "uploader": "Blender", "duration": 635, "view_count": 21_400_000, "upload_date": "20141110",
                "thumbnail": "https://i.ytimg.com/vi/\(id)/hqdefault.jpg", "formats": formats,
                "subtitles": ["en": [], "ru": [], "uz": []]]
    }

    /// Films of the Blender studio, free to show; only their covers come from the network.
    static let films: [(id: String, title: String, seconds: Double)] = [
        ("aqz-KE-bpKQ", "Big Buck Bunny 60fps 4K — Official Blender Foundation Short Film", 635), ("eRsGyueVLvQ", "Sintel — Open Movie by Blender Foundation", 888),
        ("R6MlUcmOul8", "Tears of Steel — Blender VFX Open Movie", 734), ("WhWc3b3KhnY", "Spring — Blender Open Movie", 464), ("Y-rmzh0PI3c", "Cosmos Laundromat — First Cycle", 730),
        ("mN0zPOpADL4", "Agent 327: Operation Barbershop", 231), ("pKmSdY56VtY", "Hero — Blender Grease Pencil Showcase", 236), ("PVGeM40dABA", "Coffee Run — Blender Open Movie", 184),
        ("_cMxraX_5RE", "Sprite Fright — Blender Open Movie", 629), ("UXqq0ZvbOnk", "Charge — Blender Open Movie", 257), ("u9lj-c29dxI", "Wing It! — Blender Open Movie", 230), ("Z4C82eyhwgU", "Caminandes 2: Gran Dillama", 146)]

    static func film(_ i: Int, _ channel: String = "Blender Studio", days: Double = 0) -> FoundVideo {
        let f = films[i % films.count]
        var v = FoundVideo(link: "https://www.youtube.com/watch?v=\(f.id)")
        v.title = f.title; v.duration = f.seconds; v.channel = channel; v.channelLink = "https://www.youtube.com/channel/UC\(channel.count)"
        v.cover = URL(string: "https://i.ytimg.com/vi/\(f.id)/hq720.jpg"); v.date = Date().addingTimeInterval(-days * 86_400)
        return v
    }

    /// What YouTube says about a video by these channels, as far as the app reads it.
    static func makers(_ all: [(name: String, id: String, many: String)]) -> Data {
        func face(_ n: Int) -> [[String: Any]] { [["url": "https://i.ytimg.com/vi/\(films[n + 1].id)/default.jpg", "width": 120]] }
        let owner: [String: Any] = all.count == 1
            ? ["title": ["runs": [["text": all[0].name]]], "thumbnail": ["thumbnails": face(0)], "subscriberCountText": ["simpleText": all[0].many + " subscribers"], "navigationEndpoint": ["browseEndpoint": ["browseId": all[0].id]]]
            : ["navigationEndpoint": ["showDialogCommand": ["listItems": all.enumerated().map { n, c in
                ["listItemViewModel": ["title": ["content": c.name, "browseId": c.id], "subtitle": ["content": "@x • \(c.many) subscribers"], "leadingAccessory": ["image": ["sources": face(n)]]]] }]]]
        return try! JSONSerialization.data(withJSONObject: ["contents": ["videoOwnerRenderer": owner]])
    }

    @MainActor
    static func demo(_ out: String, _ lang: String) async {
        let m = AppModel.shared
        m.playsHere = false; m.handOver = { _ in true }
        await m.refreshTools()
        let only = CommandLine.arguments.count > 4 ? CommandLine.arguments[4] : ""
        func want(_ n: String) -> Bool { only.isEmpty || only.split(separator: ",").contains(Substring(n)) }
        /// The usual window, and with `all` the smallest and a middle one too.
        func shot(_ name: String, all: Bool = false, dark: Bool = false) async {
            for (w, h) in [(1240, 820)] + (all ? [(900, 700), (680, 600)] : []) {
                await render(MainView(), size: CGSize(width: w, height: h), to: "\(out)/\(lang)-\(name)-\(w)\(dark ? "-dark" : "").png", dark: dark)
            }
        }
        func show(_ json: [String: Any], _ v: FoundVideo) {
            m.subject = v; m.info = VideoInfo(json: json); m.analyzedURL = m.targetURL; m.analyzeError = nil
        }
        func task(_ i: Int, _ d: Destination, _ status: DownloadTask.Status, _ set: (DownloadTask) -> Void) -> DownloadTask {
            let v = film(i), o = d.options(m.options, mine: nil)
            let t = DownloadTask(url: v.link, title: v.title, thumbnail: v.cover, summary: FormatPredictor.optionsDescription(o), options: o, manualSpec: nil, isPlaylist: false, formatKinds: [:])
            t.destination = d; t.status = status; t.indeterminate = false; set(t); return t
        }
        m.last = .computer; m.tab = .fast
        if want("setup") {
            let ready = m.tools; var none = Tools(); none.checked = true; m.tools = none
            await render(SetupView(), size: CGSize(width: 1240, height: 820), to: "\(out)/\(lang)-setup.png")
            await render(SetupView(), size: CGSize(width: 680, height: 600), to: "\(out)/\(lang)-setup-small-dark.png", dark: true)
            m.tools = ready
        }
        if want("empty") { await shot("empty", all: true) }

        // Three channels, two with something new.
        for (n, (name, list)) in [("Blender Studio", [0, 1, 2, 3]), ("Open Movies", [4, 5, 6, 7]), ("Grease Pencil", [8, 9, 10, 11])].enumerated() {
            var c = Channel(link: "https://www.youtube.com/channel/UC\(name.count)", name: name, picture: URL(string: "https://i.ytimg.com/vi/\(films[list[0]].id)/default.jpg"), followers: 512_000 * (n + 1))
            let videos = list.enumerated().map { film($0.element, name, days: Double($0.offset * 2 + n)) }
            c.videos = Array(videos.dropFirst(n == 2 ? 0 : 1))
            m.channels.follow(c); c.videos = videos; m.channels.update(c.link, with: c)
        }
        let queue = [
            task(2, .computer, .downloading) { $0.progress = 0.43; $0.stage = L("st.video"); $0.sizeText = "4,66 GB"; $0.speed = "10,7 MB/s"; $0.rate = 10_700_000; $0.eta = "4:07" },
            task(4, .iphone, .downloading) { $0.progress = 0.21; $0.stage = L("st.video"); $0.sizeText = "436 MB"; $0.speed = "10,7 MB/s"; $0.rate = 10_700_000; $0.eta = "0:32" },
            task(6, .music, .queued) { _ in }, task(8, .telegram, .queued) { _ in },
            task(5, .telegram, .failed) { $0.errorMessage = L("yt.bot") + "\n\nSign in to confirm you’re not a bot."; $0.progress = 0.07 },
            task(9, .computer, .paused) { $0.progress = 0.37; $0.sizeText = "212 MB" },
            task(10, .computer, .waiting) { $0.progress = 0.27; $0.stage = L("st.waitNet"); $0.retryAt = Date().addingTimeInterval(25) },
            task(1, .computer, .done) {
                $0.sizeText = "1,92 GB"; $0.hdrVerified = "HDR10"; $0.outputFiles = [URL(fileURLWithPath: "/tmp/x.mkv")]
                $0.media = [FileMedia(path: "/tmp/Sintel.mkv", duration: 734, size: 1_920_000_000, container: "MKV",
                                      video: .init(codec: "av1", profile: "Main 10", width: 3840, height: 2160, fps: 60, bitDepth: 10, transfer: "smpte2084",
                                                   primaries: "bt2020", hdr: "HDR10", mastering: true, maxCLL: 1000, maxFALL: 400, masterNits: 1000, bitrate: 52_000), audio: [], subtitles: 0)] },
            task(7, .music, .done) { $0.sizeText = "24,1 MB"; $0.outputFiles = [URL(fileURLWithPath: "/tmp/x.mp3")] },
            task(3, .computer, .cancelled) { _ in },
        ]
        m.downloads.tasks = queue.reversed()
        if want("home") { await shot("home", all: true); await shot("home", dark: true) }
        if want("many") { m.picks = [film(0), film(3), film(7), film(11)]; await shot("many", all: true); m.picks = [] }
        m.urlText = "open movie"
        let found = (0..<12).map { film($0, "Blender Studio", days: Double($0 * 3)) }
        m.listing = .init(kind: .search("open movie"), videos: found)
        var json = demoVideo(films[0].id, films[0].title, hdr: true, dubbed: true)
        json["chapters"] = [["start_time": 0, "end_time": 90, "title": "Morning"], ["start_time": 90, "end_time": 300, "title": "The butterfly"], ["start_time": 300, "end_time": 635, "title": "Revenge"]]
        show(json, found[0])
        if want("find") { await shot("find", all: true); await shot("find", dark: true) }
        if want("topics") {
            let t = Topic.all[2]
            m.urlText = ""
            m.listing = .init(kind: .topic(t, t.parts[1]), videos: found)
            await shot("topics", all: true); await shot("topics", dark: true)
        }
        if want("makers") {
            var some = found
            some[0].channel = "Blender Studio and Open Movies"; some[0].channelLink = nil
            some[2].channel = "Blender Studio"; some[2].people = ["Blender Studio", "Open Movies"]
            some[3].channel = "Grease Pencil and 3 more"; some[3].channelLink = nil
            let own = NSTemporaryDirectory() + "lumigrab-shot \(ProcessInfo.processInfo.processIdentifier) [\(some[2].link.suffix(11))].mp4"
            FileManager.default.createFile(atPath: own, contents: Data(count: 10)); m.library.reload([(path: own, key: some[2].key)])
            m.listing = .init(kind: .search("open movie"), videos: some)
            m.subject = some[0]
            try? await Task.sleep(for: .seconds(1))
            await shot("makers", all: true)
            try? FileManager.default.removeItem(atPath: own)
            Makers.shared.ask = { id in
                makers(id == films[0].id ? [("Blender Studio", "UCa", "1.24M"), ("Open Movies", "UCb", "246K")] : [("Blender Studio", "UCa", "1.24M")])
            }
            func card(_ v: FoundVideo) -> some View { MakerCard(video: v) {}.background(Theme.card).clipShape(RoundedRectangle(cornerRadius: 12)) }
            for dark in [false, true] {
                await render(HStack(alignment: .top, spacing: 24) { card(some[0]); card(some[1]) }.padding(24).frame(maxHeight: .infinity, alignment: .top), size: CGSize(width: 700, height: 330), to: "\(out)/\(lang)-makers-card\(dark ? "-dark" : "").png", dark: dark)
            }
        }
        if want("account") {
            // Without the engine nobody is asked for anything; the sign-in is made up and lies in a file of its own.
            let tools = m.tools; var none = Tools(); none.checked = true; m.tools = none
            m.account.signIn(["LOGIN_INFO", "SAPISID"].map { HTTPCookie(properties: [.name: $0, .value: "test", .domain: ".youtube.com", .path: "/"])! })
            m.subscriptions.take(["Blender Studio", "Mountain Walks", "Slow Kitchen", "Night Sky", "Wood and Iron", "Old Maps", "Tiny Orchestra", "Paper Boats"].enumerated().map { n, name in
                Channel(link: "https://www.youtube.com/channel/UCsub\(n)", name: name, picture: n % 3 == 2 ? nil : URL(string: "https://i.ytimg.com/vi/\(films[n].id)/default.jpg"), followers: 90_000 * (n + 1)) })
            m.urlText = ""; m.listing = nil; m.subject = found[0]
            await shot("account-home", all: true)
            m.listing = .init(kind: .shelf(.later), videos: found)
            await shot("account-later", dark: true)
            m.go(.settings); await shot("account-settings"); m.go(.home)
            m.account.signOut(); m.subscriptions.forget(); m.tools = tools
        }
        if want("custom") {
            m.tab = .custom; m.options.clip = ClipRange(start: 90, end: 300); m.panelOpen = true
            await shot("custom", all: true); await shot("custom", dark: true)
            m.options.mode = .audioOnly; m.options.audioFormat = .flac; await shot("custom-audio")
            m.options = DownloadOptions(); m.options.mode = .manual; m.manualSpec = "313+251-1"; m.options.reencode = true; m.options.outVideo = .h264
            await shot("custom-manual", dark: true)
            await render(FormatsSheet(), size: CGSize(width: 880, height: 600), to: "\(out)/\(lang)-formats.png")
            m.manualSpec = ""; m.options = DownloadOptions(); m.tab = .fast; m.panelOpen = false
        }
        if want("panels") {
            m.options.subtitles = true; m.options.reencode = true; m.options.outVideo = .h264
            func panel(_ kind: OptionKind) -> some View { OptionPanel(kind: kind).background(Theme.card) }
            await render(HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 12) { panel(.format); panel(.hdr); panel(.code) }
                VStack(spacing: 12) { panel(.subtitles); panel(.convert) }
            }, size: CGSize(width: 900, height: 720), to: "\(out)/\(lang)-panels.png")
            m.options = DownloadOptions()
        }
        if want("job") {
            show(demoVideo(films[2].id, films[2].title, hdr: true), found[2]); await shot("job-running")
            show(demoVideo(films[5].id, films[5].title, hdr: true), found[5]); await shot("job-failed", dark: true)
        }
        if want("link") {
            m.urlText = "https://www.youtube.com/watch?v=\(films[0].id)&list=PL1"
            m.listing = .init(kind: .link, videos: [found[0]], others: Array(found.dropFirst().prefix(8)))
            show(demoVideo(films[0].id, films[0].title, hdr: true), found[0]); m.subject?.link = m.normalizedURL; m.analyzedURL = m.targetURL
            await shot("link", dark: true)
            m.urlText = films.prefix(5).map { "https://youtu.be/" + $0.id }.joined(separator: " ") + " https://vimeo.com/123456"
            let all = m.links.map(FoundVideo.init(link:))
            m.subject = nil; m.listing = .init(kind: .links, videos: all); m.picks = all; await shot("links"); m.picks = []
            m.urlText = "https://www.youtube.com/watch?v=xxxxxxxxxxx"; m.listing = nil; m.info = nil; m.analyzedURL = nil
            m.analyzeError = L("yt.bot") + "\n\nSign in to confirm you’re not a bot."; await shot("link-error"); m.analyzeError = nil
        }
        if want("playlist") {
            m.urlText = "https://www.youtube.com/playlist?list=PL"; m.subject = nil
            let info = VideoInfo(json: ["_type": "playlist", "id": "PL", "title": "Blender Open Movies", "uploader": "Blender Studio", "entries": films.map { f in
                ["id": f.id, "ie_key": "Youtube", "url": "https://www.youtube.com/watch?v=\(f.id)", "title": f.title, "duration": f.seconds, "channel": "Blender Studio",
                 "thumbnails": [["url": "https://i.ytimg.com/vi/\(f.id)/hq720.jpg", "width": 720]]] as [String: Any] }])
            m.info = info; m.analyzedURL = m.normalizedURL; m.listing = .init(kind: .playlist, videos: info.entries.map(FoundVideo.init))
            m.playlistChoice = PlaylistChoice(count: films.count); m.playlistChoice.downloaded = [0, 3]; m.playlistChoice.set([5, 7], to: false)
            await shot("playlist", all: true); m.tab = .custom; await shot("playlist-custom", dark: true); m.tab = .fast
        }
        m.clearInfo(); m.urlText = ""
        if want("channel") { m.go(.channel(m.channels.all[0].link)); await shot("channel", all: true) }
        if want("queue") {
            m.go(.downloads); await shot("queue", all: true); await shot("queue", dark: true)
            m.downloads.nightOnly = true; m.downloads.afterAll = .sleep; m.say(L("toast.added", "4")); await shot("queue-night"); m.downloads.nightOnly = false
        }
        if want("offers") {
            m.go(.home); m.clearInfo(); m.urlText = ""
            for (i, (text, dark)) in [("s", true), ("shak", false), ("blen", false)].enumerated() {
                m.suggest.close(); m.suggest.type(text)
                for _ in 0..<20 where !m.suggest.isOpen || m.suggest.words.isEmpty { try? await Task.sleep(nanoseconds: 200_000_000) }
                if text.count > 2 { try? await Task.sleep(nanoseconds: 4_000_000_000) }
                m.urlText = text
                if i == 1 { _ = m.suggest.move(1) }
                await shot("offers-\(text)", all: true, dark: dark)
            }
            m.suggest.close()
        }
        if want("dock") {
            let signs = [DockSign(count: 1), DockSign(count: 3, progress: 0.36), DockSign(count: 12, progress: 0.8), DockSign(count: 128), DockSign(progress: 0.5)]
            await render(VStack(spacing: 24) {
                ForEach([128, 64, 48, 32], id: \.self) { (size: CGFloat) in
                    HStack(spacing: 24) { ForEach(signs.indices, id: \.self) { i in Image(nsImage: DockIcon.picture(signs[i], on: AppIcon.shared.image) ?? NSImage()).resizable().interpolation(.high).frame(width: size, height: size) } }
                }
            }.padding(24).background(LinearGradient(colors: [.gray, .blue.opacity(0.5)], startPoint: .top, endPoint: .bottom)), size: CGSize(width: 800, height: 460), to: "\(out)/\(lang)-dock.png")
        }
        if want("settings") { m.go(.settings); await shot("settings", all: true); m.options.cookies = .vivaldi; await shot("settings", dark: true); m.options.cookies = .none }
        if want("library") {
            // Real files of our own making: a library of nothing can't be drawn.
            let dir = NSTemporaryDirectory() + "lumigrab-shots-\(ProcessInfo.processInfo.processIdentifier)"
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            for (i, f) in films.prefix(7).enumerated() {
                let name = f.title.replacingOccurrences(of: ":", with: "") + " [\(f.id)] " + ["[2160p60 HDR10 AV1].mkv", "[1080p H.264].mp4", "[VBR].mp3"][i % 3]
                FileManager.default.createFile(atPath: dir + "/" + name, contents: Data(count: 3_000_000 * (i + 1)))
            }
            m.library.reload((try? FileManager.default.contentsOfDirectory(atPath: dir))?.map { (path: dir + "/" + $0, key: nil) } ?? [])
            m.place = .library; await shot("library", all: true); await shot("library", dark: true)
            try? FileManager.default.removeItem(atPath: dir)
        }
        if want("player") {
            // Real languages, sizes and chapters out of a saved analysis; the picture itself can't be drawn here, so a cover stands in its place.
            guard let folder = ProcessInfo.processInfo.environment["WATCH_FOLDER"] else { print("WATCH_FOLDER is missing"); return }
            let w = m.watch
            w.habits = .init()
            w.habits.muted = true
            w.look = { _, _ in try Data(contentsOf: URL(fileURLWithPath: folder + "/dubbed.json")) }
            let list = (0..<9).map { film($0, "Blender Studio", days: Double($0)) }
            m.listing = .init(kind: .search("open movies"), videos: list)
            m.urlText = "open movies"
            m.go(.home)
            show(Self.demoVideo(films[0].id, films[0].title, hdr: true, dubbed: true), list[0])
            await shot("cards")
            m.watch(list[0], in: list)
            let cover = NSImage(contentsOf: URL(string: "https://i.ytimg.com/vi/\(films[0].id)/maxresdefault.jpg")!) ?? NSImage()
            for _ in 0..<60 { if w.phase == .ready, w.time > 0.1 { break }; try? await Task.sleep(for: .milliseconds(200)) }
            w.pause()
            w.jump(to: 512)
            w.screen.still = cover
            await shot("player", all: true)
            await shot("player", dark: true)
            for (n, p) in [("all", PlayerMenu.Page.all), ("voice", .voice), ("words", .words), ("quality", .quality), ("speed", .speed), ("sleep", .sleep)] {
                PlayerBox.opened = p
                for (a, b) in n == "all" ? [(1240, 820), (680, 600)] : [(1240, 820)] { await render(MainView(), size: CGSize(width: a, height: b), to: "\(out)/\(lang)-player-menu-\(n)-\(a).png") }
            }
            PlayerBox.opened = nil
            w.setWords(w.tracks.first)
            _ = try? await Task.sleep(for: .seconds(2))
            w.habits.wide = true
            await shot("player-wide", all: true)
            w.habits.wide = false
            m.go(.home)
            await shot("player-corner", all: true)
            w.close()
        }
        if want("extras") {
            // Everything from the small site on this Mac: scripts/teststream.py
            guard let folder = ProcessInfo.processInfo.environment["WATCH_FOLDER"] else { print("WATCH_FOLDER is missing"); return }
            let w = m.watch
            w.habits = .init()
            w.habits.muted = true
            w.look = { _, _ in try Data(contentsOf: URL(fileURLWithPath: folder + "/dubbed.json")) }
            let list = (0..<9).map { film($0, "Blender Studio", days: Double($0)) }
            m.listing = .init(kind: .search("open movies"), videos: list)
            m.go(.home)
            show(Self.demoVideo(films[0].id, films[0].title, hdr: true, dubbed: true), list[0])
            w.places.put(list[2].historyKey ?? list[2].key, 300, of: 700); w.places.put(list[3].historyKey ?? list[3].key, 700, of: 700)
            m.watch(list[0], in: list)
            for _ in 0..<60 { if w.phase == .ready, w.time > 0.1 { break }; try? await Task.sleep(for: .milliseconds(200)) }
            w.pause()
            w.jump(to: 160)
            w.screen.still = NSImage(contentsOf: URL(string: "https://i.ytimg.com/vi/\(films[0].id)/maxresdefault.jpg")!) ?? NSImage()
            TimeLine.pointed = 250
            await shot("extras-line", all: true)
            TimeLine.pointed = nil
            m.markPart(end: false); w.jump(to: 250); try? await Task.sleep(for: .milliseconds(400)); m.markPart(end: true)
            await shot("extras-part", all: true)
            PlayerBox.keysOpened = true
            await shot("extras-keys", all: true)
            PlayerBox.keysOpened = false
            PlayerBox.opened = .all
            await shot("extras-menu", all: true)
            PlayerBox.opened = .words
            await shot("extras-words")
            PlayerBox.opened = nil
            w.setWords(w.tracks.first)
            try? await Task.sleep(for: .seconds(1))
            w.out = true
            await shot("extras-away", all: true)
            for (n, a, b) in [("wide", 420.0, 236.0), ("least", 300, 169), ("tall", 230, 409)] {
                await render(PlayerBox(mode: .small), size: CGSize(width: a, height: b), to: "\(out)/\(lang)-small-\(n).png")
            }
            w.close()
            m.go(.home)
            await shot("extras-seen")
        }
        if want("music") {
            // Only sound: the cover lies on the needlework.
            guard let path = ProcessInfo.processInfo.environment["MUSIC_FILE"], let f = SavedFile(path: path, key: nil) else { print("MUSIC_FILE is missing"); return }
            let w = m.watch
            w.habits = .init(); w.habits.muted = true
            m.play(f, here: true)
            for _ in 0..<40 { if w.phase == .ready, w.time > 0.1 { break }; try? await Task.sleep(for: .milliseconds(200)) }
            w.pause(); w.jump(to: 40)
            await shot("music", all: true); await shot("music", dark: true)
            m.go(.home)
            await shot("music-corner")
            w.close()
        }
        if want("stopped") {
            let w = m.watch, look = w.look
            w.look = { _, _ in throw AppModel.EngineError(text: YTDLP.friendlyError("ERROR: [youtube] x: Sign in to confirm you\u{2019}re not a bot.")) }
            let list = (0..<9).map { film($0, "Blender Studio", days: Double($0)) }
            m.listing = .init(kind: .search("open movies"), videos: list)
            m.go(.home)
            m.subject = list[0]
            w.open(.video(list[0]), list: list.map(Watch.Item.video))
            m.go(.watch)
            await shot("stopped", all: true)
            w.close()
            w.look = look
        }
        if want("picker") {
            func sheet(_ name: String, _ text: String, dark: Bool = false) async {
                await render(AddChannelSheet(), size: CGSize(width: 500, height: 470), to: "\(out)/\(lang)-picker-\(name).png", dark: dark) { win in
                    func field(_ v: NSView) -> NSTextField? { (v as? NSTextField).flatMap { $0.isEditable ? $0 : nil } ?? v.subviews.lazy.compactMap(field).first }
                    guard !text.isEmpty, let f = field(win.contentView!) else { return }
                    win.makeFirstResponder(f)
                    (f.currentEditor() as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
                    for _ in 0..<75 where m.picker.found == nil && m.picker.problem == nil { try? await Task.sleep(nanoseconds: 200_000_000) }
                    if name == "shak", let c = m.picker.found?.dropFirst(2).first { m.channels.follow(c); _ = m.picker.move(1) }
                }
            }
            await sheet("empty", "")
            await sheet("shak", "shak")
            await sheet("blen", "blen", dark: true)
            await sheet("link", "https://www.youtube.com/@BlenderOfficial")
            await sheet("none", "qwxzqwxzqwxz", dark: true)
        }
        if want("sheets") {
            await render(AddChannelSheet(), size: CGSize(width: 500, height: 470), to: "\(out)/\(lang)-addchannel.png")
            for dark in [false, true] { await render(AboutView(showCredits: dark), size: CGSize(width: 440, height: dark ? 560 : 420), to: "\(out)/\(lang)-about\(dark ? "-dark" : "").png", dark: dark) }
            await render(MediaSheet(task: queue[7]), size: CGSize(width: 620, height: 520), to: "\(out)/\(lang)-fileinfo.png")
        }
        m.downloads.tasks = []
        exit(0)
    }

    /// A real search or link, with what the site answers.
    @MainActor
    static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let out = CommandLine.arguments[1], text = CommandLine.arguments[2]
        Localizer.savesChoice = false
        if CommandLine.arguments.count > 3 { Localizer.shared.override = CommandLine.arguments[3] }
        let lang = Localizer.shared.code
        let m = AppModel.shared
        MacLanguages.told = []        // pictures don't depend on the languages of this Mac…
        Titles.shared.ask = nil       // …and nobody is asked for translated names
        m.options = DownloadOptions()
        if text == "demo" { await demo(out, lang) }
        await m.refreshTools()
        m.last = .computer
        m.urlText = text
        m.find()
        for tab in [AppModel.Tab.fast, .custom] {
            m.tab = tab
            while m.isAnalyzing || m.isSearching { try? await Task.sleep(nanoseconds: 200_000_000) }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            while m.isAnalyzing { try? await Task.sleep(nanoseconds: 200_000_000) }
            if let e = m.analyzeError ?? m.searchError { print("✗ \(e)") }
            await render(MainView(), size: CGSize(width: 1240, height: 820), to: "\(out)/\(lang)-live-\(tab).png", dark: tab == .custom)
        }
        exit(0)
    }
}
