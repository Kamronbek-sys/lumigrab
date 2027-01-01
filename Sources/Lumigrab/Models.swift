import Foundation

// MARK: - Download options

enum DownloadMode: String, Codable, CaseIterable, Identifiable {
    case videoAudio, videoOnly, audioOnly, manual
    var id: String { rawValue }
    var title: String {
        switch self {
        case .videoAudio: L("mode.va")
        case .videoOnly: L("mode.v")
        case .audioOnly: L("mode.a")
        case .manual: L("mode.manual")
        }
    }
    var hasVideo: Bool { self == .videoAudio || self == .videoOnly }
}

enum VideoQuality: Int, Codable, CaseIterable, Identifiable {
    case best = 0, p4320 = 4320, p2160 = 2160, p1440 = 1440, p1080 = 1080, p720 = 720, p480 = 480, p360 = 360, p240 = 240, p144 = 144
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .best: L("q.best")
        case .p4320: "4320p (8K)"
        case .p2160: "2160p (4K)"
        case .p1440: "1440p (2K)"
        case .p1080: "1080p (Full HD)"
        case .p720: "720p (HD)"
        default: "\(rawValue)p"
        }
    }
}

enum HDRMode: String, Codable, CaseIterable, Identifiable {
    case auto, hdrOnly, sdrOnly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: L("hdr.auto")
        case .hdrOnly: L("hdr.only")
        case .sdrOnly: L("sdr.only")
        }
    }
}

enum VideoCodec: String, Codable, CaseIterable, Identifiable {
    case auto, av1, vp9, h264
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: L("codec.auto")
        case .av1: "AV1"
        case .vp9: "VP9"
        case .h264: L("codec.h264")
        }
    }
    var sortKey: String? {
        switch self {
        case .auto: nil
        case .av1: "vcodec:av01"
        case .vp9: "vcodec:vp9.2"
        case .h264: "vcodec:h264"
        }
    }
}

enum FPSPreference: String, Codable, CaseIterable, Identifiable {
    case highest, max30
    var id: String { rawValue }
    var title: String {
        switch self {
        case .highest: L("fps.high")
        case .max30: L("fps.30")
        }
    }
}

enum VideoContainer: String, Codable, CaseIterable, Identifiable {
    case mkv, mp4, webm
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mkv: L("cont.mkv")
        case .mp4: L("cont.mp4")
        case .webm: "WebM"
        }
    }
}

enum AudioFormat: String, Codable, CaseIterable, Identifiable {
    case best, mp3, m4a, aac, opus, vorbis, flac, alac, wav, aiff, ac3, eac3, wma, m4r
    var id: String { rawValue }
    var title: String {
        switch self {
        case .best: L("aud.orig")
        case .mp3: "MP3"
        case .m4a: "M4A (AAC)"
        case .aac: "AAC"
        case .opus: "Opus"
        case .vorbis: "OGG Vorbis"
        case .flac: "FLAC (\(L("af.lossless")))"
        case .alac: "ALAC (Apple, \(L("af.lossless")))"
        case .wav: "WAV (\(L("af.lossless")))"
        case .aiff: "AIFF (\(L("af.lossless")))"
        case .ac3: "AC-3 (Dolby Digital)"
        case .eac3: "E-AC-3 (Dolby Digital Plus)"
        case .wma: "WMA (Windows Media)"
        case .m4r: L("af.m4r")
        }
    }
    var isLossless: Bool { [.flac, .wav, .alac, .aiff].contains(self) }
    /// Formats the download engine produces itself; the rest are converted afterwards with the video module.
    var engineNative: Bool { [.best, .mp3, .m4a, .aac, .opus, .vorbis, .flac, .alac, .wav].contains(self) }
    var supportsThumbnail: Bool { engineNative && ![.wav, .aac].contains(self) }
    var prefersAAC: Bool { self == .m4a || self == .aac || self == .alac || self == .m4r }
    var fileExtension: String { rawValue }
}

enum AudioQuality: String, Codable, CaseIterable, Identifiable {
    case best = "0", k320 = "320K", k256 = "256K", k192 = "192K", k128 = "128K"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .best: L("aud.vbr")
        case .k320: "320 kbit/s"
        case .k256: "256 kbit/s"
        case .k192: "192 kbit/s"
        case .k128: "128 kbit/s"
        }
    }
}

enum HDRConversion: String, Codable, CaseIterable, Identifiable {
    case none, appleHDR, toneMapSDR
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: L("conv.none")
        case .appleHDR: L("conv.apple")
        case .toneMapSDR: L("conv.sdr")
        }
    }
}

/// How downloaded subtitles are kept: inside the video (switchable in the player) or as a separate file.
enum SubtitleMode: String, Codable, CaseIterable, Identifiable {
    case embed, file
    var id: String { rawValue }
    var title: String {
        switch self {
        case .embed: L("subs.mode.embed")
        case .file: L("subs.mode.file")
        }
    }
    var note: String {
        switch self {
        case .embed: L("subs.modeNote.embed")
        case .file: L("subs.modeNote.file")
        }
    }

    /// Settings saved by older versions may hold a mode that no longer exists.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SubtitleMode(rawValue: raw) ?? .embed
    }
}

enum CookieBrowser: String, Codable, CaseIterable, Identifiable {
    case none, safari, chrome, firefox, brave, edge, chromium, opera, vivaldi
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: L("cookies.none")
        case .safari: "Safari"
        case .chrome: "Google Chrome"
        case .firefox: "Firefox"
        case .brave: "Brave"
        case .edge: "Microsoft Edge"
        case .chromium: "Chromium"
        case .opera: "Opera"
        case .vivaldi: "Vivaldi"
        }
    }
}

struct DownloadOptions: Codable, Equatable {
    var mode: DownloadMode = .videoAudio
    var quality: VideoQuality = .best
    var hdrMode: HDRMode = .auto
    var codec: VideoCodec = .auto
    var fps: FPSPreference = .highest
    var container: VideoContainer = .mkv
    var audioFormat: AudioFormat = .mp3
    var audioQuality: AudioQuality = .best
    var hdrConversion: HDRConversion = .none
    var keepOriginal = false
    var subtitles = false
    var autoSubtitles = false
    var subtitleLangs = "uz,ru,en"
    var subtitleMode: SubtitleMode = .embed
    var embedThumbnail = true
    var embedMetadata = true
    var embedChapters = true
    var sponsorBlock = false
    var playlist = false
    /// Leave out playlist videos whose file in this quality is already there.
    var skipDownloaded = true
    var cookies: CookieBrowser = .none
    var fragments = 4
    var maxConcurrent = 2
    /// Bytes per second for each download; 0 = no limit.
    var speedLimit = 0
    var outputPath = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
        ?? (NSHomeDirectory() + "/Downloads")

    // Re-encoding after download
    var reencode = false
    var outContainer: OutContainer = .mp4
    var outVideo: OutVideoCodec = .h264
    var outAudio: OutAudioCodec = .aac
    var encQuality: EncodeQuality = .high
    var outHeight = 0
    var hwAccel = true
    var hdrHandling: HDRHandling = .keep

    /// Language of the sound for videos that have several: empty = the Mac's if there is one, else the original; `original`; or one of them ("ru").
    var audioLanguage = ""
    static let original = "original"
    /// Only this part of the video. Belongs to the video on the screen, so it isn't remembered.
    var clip: ClipRange?

    var outputURL: URL { URL(fileURLWithPath: outputPath, isDirectory: true) }

    var encodeSettings: EncodeSettings {
        EncodeSettings(container: outContainer, video: outVideo, audio: outAudio, quality: encQuality,
                       height: outHeight, hardware: hwAccel, hdr: hdrHandling)
    }

    /// Re-encoding applies to video downloads only.
    var willReencode: Bool { reencode && mode != .audioOnly }

    /// The sound comes along, and choosing it is up to the app.
    private var takesSound: Bool { mode == .videoAudio || mode == .audioOnly }
    /// In the Mac's language, and in the original one where a video hasn't got it.
    var asMacSpeaks: Bool { takesSound && audioLanguage.isEmpty }
    var wantsOriginal: Bool { takesSound && audioLanguage == Self.original }

    /// What the engine has to look for in the sound, the best first; nothing = the original.
    var soundFilters: [String] { wantedLanguage.map { ["[language=\($0)]"] } ?? (asMacSpeaks ? MacLanguages.filters : []) }

    /// The same for a video that is known already.
    func language(in formats: [MediaFormat]) -> String? {
        if let wantedLanguage { return wantedLanguage }
        guard asMacSpeaks, let l = MacLanguages.main else { return nil }
        return MacLanguages.first(l, in: formats.filter { $0.hasAudio && !$0.hasVideo }, \.language)?.language
    }

    /// The language picked by hand.
    var wantedLanguage: String? {
        guard takesSound, audioLanguage != Self.original,
              audioLanguage.range(of: "^[A-Za-z0-9-]+$", options: .regularExpression) != nil else { return nil }
        return audioLanguage
    }

    /// Keeps codec choices valid for the chosen output container.
    func normalized() -> DownloadOptions {
        var o = self
        if !o.outContainer.videoCodecs.contains(o.outVideo) { o.outVideo = o.outContainer.videoCodecs[0] }
        if !o.outContainer.audioCodecs.contains(o.outAudio) { o.outAudio = o.outContainer.audioCodecs[0] }
        return o
    }

    /// Decodes saved options, filling in defaults for settings added in newer versions.
    static func decodeLenient(_ data: Data) -> DownloadOptions? {
        guard let defaults = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(DownloadOptions())) as? [String: Any],
              let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let merged = defaults.merging(saved) { _, new in new }
        guard let mergedData = try? JSONSerialization.data(withJSONObject: merged) else { return nil }
        return try? JSONDecoder().decode(DownloadOptions.self, from: mergedData)
    }
}

// MARK: - Media info

private func num(_ v: Any?) -> Double? {
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s) }
    return nil
}
private func int(_ v: Any?) -> Int? { num(v).map { Int($0) } }

struct MediaFormat: Identifiable, Hashable {
    let id: String
    let ext: String
    let width: Int?
    let height: Int?
    let fps: Double?
    let vcodec: String?
    let acodec: String?
    let dynamicRange: String?
    let tbr: Double?
    let vbr: Double?
    let abr: Double?
    let filesize: Int64?
    let filesizeApprox: Int64?
    let note: String?
    let formatText: String?
    let proto: String?
    let audioChannels: Int?
    let asr: Int?
    let language: String?
    let languagePreference: Int?
    let quality: Double?
    /// The site's own mark for a better ("Premium") or worse source of the same size.
    let sourcePreference: Int?

    init?(_ d: [String: Any]) {
        guard let id = d["format_id"] as? String else { return nil }
        self.id = id
        ext = (d["ext"] as? String) ?? "?"
        width = int(d["width"])
        height = int(d["height"])
        fps = num(d["fps"])
        vcodec = d["vcodec"] as? String
        acodec = d["acodec"] as? String
        dynamicRange = d["dynamic_range"] as? String
        tbr = num(d["tbr"])
        vbr = num(d["vbr"])
        abr = num(d["abr"])
        filesize = num(d["filesize"]).map { Int64($0) }
        filesizeApprox = num(d["filesize_approx"]).map { Int64($0) }
        note = d["format_note"] as? String
        formatText = d["format"] as? String
        proto = d["protocol"] as? String
        audioChannels = int(d["audio_channels"])
        asr = int(d["asr"])
        language = d["language"] as? String
        languagePreference = int(d["language_preference"])
        quality = num(d["quality"])
        sourcePreference = int(d["source_preference"])
    }

    var hasVideo: Bool { (vcodec ?? "none") != "none" && ext != "mhtml" }
    var hasAudio: Bool { (acodec ?? "none") != "none" }
    var isStoryboard: Bool { ext == "mhtml" || (note ?? "").contains("storyboard") }
    var isHDR: Bool {
        guard hasVideo, let d = dynamicRange else { return false }
        return d != "SDR"
    }
    /// Smaller side of the frame — what YouTube calls "1080p" also for vertical video.
    var res: Int? {
        if let w = width, let h = height { return min(w, h) }
        return height
    }
    var size: Int64? { filesize ?? filesizeApprox }

    var kindText: String {
        switch (hasVideo, hasAudio) {
        case (true, true): L("mode.va")
        case (true, false): L("video")
        case (false, true): L("audio")
        default: "—"
        }
    }

    var resolutionText: String {
        guard hasVideo else { return "—" }
        if let w = width, let h = height { return "\(w)×\(h)" }
        if let h = height { return "\(h)p" }
        return "?"
    }

    var resLabel: String {
        guard let r = res else { return "?" }
        let f = (fps ?? 0) > 30 ? "\(Int((fps ?? 0).rounded()))" : ""
        return "\(r)p\(f)"
    }

    var fpsText: String { fps.map { "\(Int($0.rounded()))" } ?? "—" }

    var hdrText: String {
        guard hasVideo else { return "—" }
        return dynamicRange ?? "SDR"
    }

    var videoCodecName: String? { hasVideo ? Self.codecName(vcodec) : nil }
    var audioCodecName: String? { hasAudio ? Self.codecName(acodec) : nil }

    var codecText: String {
        [videoCodecName, audioCodecName].compactMap { $0 }.joined(separator: " + ")
    }

    var bitrateText: String {
        guard let b = tbr ?? vbr ?? abr else { return "—" }
        return b >= 1000 ? String(format: "%.1f Mbit/s", b / 1000) : "\(Int(b.rounded())) kbit/s"
    }

    var sizeText: String {
        guard let s = size else { return "—" }
        let t = Fmt.bytes(s)
        return filesize == nil ? "≈ \(t)" : t
    }

    var noteText: String {
        var parts = [ext.uppercased()]
        if let n = note, !n.isEmpty { parts.append(n) }
        if let ch = audioChannels, hasAudio, !hasVideo { parts.append(MediaNames.channels(ch)) }
        if isAtmos { parts.append("Dolby Atmos") }
        if let a = asr, hasAudio, !hasVideo { parts.append(MediaNames.sampleRate(a)) }
        if let p = proto, p.contains("m3u8") { parts.append("HLS") }
        return parts.joined(separator: " · ")
    }

    var codecRank: Double {
        let c = (vcodec ?? "").lowercased()
        if c.hasPrefix("av01") || c.hasPrefix("av1") { return 6 }
        if c.hasPrefix("vp09.02") || c.hasPrefix("vp9.2") { return 5 }
        if c.hasPrefix("vp09") || c.hasPrefix("vp9") { return 4 }
        if c.hasPrefix("hev") || c.hasPrefix("hvc") || c.hasPrefix("h265") { return 3 }
        if c.hasPrefix("avc") || c.hasPrefix("h264") { return 2 }
        return 1
    }

    static func codecName(_ raw: String?) -> String? {
        guard let raw, raw != "none" else { return nil }
        let c = raw.lowercased()
        if c.hasPrefix("av01") {
            let parts = c.split(separator: ".")
            if parts.count >= 4, parts[3] == "10" { return "AV1 10-bit" }
            return "AV1"
        }
        if c.hasPrefix("vp09.02") || c.hasPrefix("vp9.2") { return "VP9 10-bit" }
        if c.hasPrefix("vp09") || c.hasPrefix("vp9") { return "VP9" }
        if c.hasPrefix("avc") || c.hasPrefix("h264") { return "H.264" }
        if c.hasPrefix("hev") || c.hasPrefix("hvc") { return "HEVC" }
        if c.hasPrefix("mp4a") { return "AAC" }
        if c.hasPrefix("opus") { return "Opus" }
        if c.hasPrefix("ec-3") || c.hasPrefix("eac3") { return "E-AC-3" }
        if c.hasPrefix("ac-3") || c.hasPrefix("ac3") { return "AC-3" }
        if c.hasPrefix("vorbis") { return "Vorbis" }
        if c.hasPrefix("mp3") { return "MP3" }
        return raw
    }
}

struct PlaylistEntry: Identifiable, Hashable {
    /// Place among all videos of the link, from 0.
    let position: Int
    /// Number inside its own list, from 1 (file names start with it).
    let number: Int
    /// The list it belongs to when the link has several, like a channel's "Videos" and "Shorts".
    let group: String?
    let title: String
    let duration: Double?
    let thumbnail: URL?
    /// Finds the video in the download history; nil when the site gives no id in its list.
    let historyKey: String?
    var link: String?
    var channel: String?
    /// The picture in the size of a card.
    var cover: URL?
    var id: Int { position }

    /// All videos of a playlist, also those inside the lists of a channel.
    static func flatten(_ list: [Any], group: String? = nil, into out: inout [PlaylistEntry]) {
        for (i, raw) in list.enumerated() {
            guard let e = raw as? [String: Any] else { continue }
            if let nested = e["entries"] as? [Any] {
                flatten(nested, group: (e["title"] as? String) ?? "—", into: &out)
                continue
            }
            let site = (e["extractor_key"] as? String) ?? (e["ie_key"] as? String)
            let id = e["id"] as? String
            let covers = (e["thumbnails"] as? [[String: Any]]) ?? []
            let cover = covers.filter { (num($0["width"]) ?? 0) >= 120 }.min { (num($0["width"]) ?? 0) < (num($1["width"]) ?? 0) }
            out.append(PlaylistEntry(position: out.count, number: i + 1, group: group,
                                     title: (e["title"] as? String) ?? (e["url"] as? String) ?? "—",
                                     duration: num(e["duration"]),
                                     thumbnail: ((cover ?? covers.last)?["url"] as? String).flatMap(URL.init(string:)),
                                     historyKey: site.flatMap { s in id.map { DownloadHistory.key(site: s, id: $0) } },
                                     link: (e["url"] as? String).flatMap { $0.hasPrefix("http") ? $0 : nil } ?? e["webpage_url"] as? String,
                                     channel: (e["channel"] as? String) ?? (e["uploader"] as? String),
                                     cover: FoundVideo.cover(e["thumbnails"])))
        }
    }
}

struct VideoInfo {
    let id: String
    let title: String
    let uploader: String?
    let duration: Double?
    let thumbnail: URL?
    let viewCount: Int?
    let uploadDate: String?
    let formats: [MediaFormat]
    let isPlaylist: Bool
    let entries: [PlaylistEntry]
    let playlistCount: Int?
    /// Languages with subtitles written by people.
    let subtitleLanguages: [String]
    /// Language of the automatic captions (speech recognition), if any.
    let autoCaptionLanguage: String?
    let chapters: [Chapter]
    let channelLink: String?
    /// Everybody the video is credited to.
    let creators: [String]
    /// Finds the video in the download history.
    let historyKey: String?

    init(json d: [String: Any]) {
        id = (d["id"] as? String) ?? ""
        channelLink = (d["channel_url"] as? String) ?? (d["uploader_url"] as? String)
        creators = (d["creators"] as? [String]) ?? []
        historyKey = (d["extractor_key"] as? String).map { [id] in DownloadHistory.key(site: $0, id: id) }
        title = (d["title"] as? String) ?? L("untitled")
        uploader = (d["uploader"] as? String) ?? (d["channel"] as? String)
        duration = num(d["duration"])
        chapters = Chapter.list(d["chapters"])
        viewCount = int(d["view_count"])
        uploadDate = d["upload_date"] as? String
        isPlaylist = (d["_type"] as? String) == "playlist"
        formats = ((d["formats"] as? [[String: Any]]) ?? []).compactMap(MediaFormat.init).filter { !$0.isStoryboard }
        let rawEntries = (d["entries"] as? [[String: Any]]) ?? []
        var videos: [PlaylistEntry] = []
        PlaylistEntry.flatten((d["entries"] as? [Any]) ?? [], into: &videos)
        entries = videos
        // The site's own number counts a channel's lists, not its videos, when there are several.
        let listCount = videos.contains { $0.group != nil } ? nil : int(d["playlist_count"])
        playlistCount = listCount ?? (isPlaylist ? videos.count : nil)
        subtitleLanguages = ((d["subtitles"] as? [String: Any]) ?? [:]).keys
            .filter { $0 != "live_chat" && $0 != "rechat" }.sorted()
        let autoKeys = ((d["automatic_captions"] as? [String: Any]) ?? [:]).keys
        if let orig = autoKeys.first(where: { $0.hasSuffix("-orig") }) {
            autoCaptionLanguage = String(orig.dropLast(5))
        } else if let lang = d["language"] as? String, autoKeys.contains(lang) {
            autoCaptionLanguage = lang
        } else {
            autoCaptionLanguage = autoKeys.count == 1 ? autoKeys.first : nil
        }

        var thumb = (d["thumbnail"] as? String).flatMap(URL.init(string:))
        if thumb == nil, let thumbs = d["thumbnails"] as? [[String: Any]] {
            thumb = thumbs.last.flatMap { ($0["url"] as? String).flatMap(URL.init(string:)) }
        }
        if thumb == nil, let first = rawEntries.first, let thumbs = first["thumbnails"] as? [[String: Any]] {
            thumb = thumbs.last.flatMap { ($0["url"] as? String).flatMap(URL.init(string:)) }
        }
        thumbnail = thumb
        derived = Derived(formats)
    }

    /// Facts about the formats, worked out once (views read them on every redraw).
    struct Derived {
        var hasHDR = false
        var hdrTypes: [String] = []
        var audioTracks: [SourceAudioTrack] = []
        var audioLanguages: [String] = []
        var maxRes: Int?
        var maxHDRRes: Int?
        var maxFPS: Double?
        var availableRes: Set<Int> = []
        var hdrRes: Set<Int> = []
        var videoCodecs: [String] = []

        init(_ formats: [MediaFormat]) {
            let video = formats.filter(\.hasVideo)
            let hdr = formats.filter(\.isHDR)
            hasHDR = !hdr.isEmpty
            for f in hdr {
                if let d = f.dynamicRange.map(MediaNames.dynamicRange), !hdrTypes.contains(d) { hdrTypes.append(d) }
            }
            audioTracks = SourceAudioTrack.tracks(from: formats)
            for t in audioTracks { if let l = t.language, !audioLanguages.contains(l) { audioLanguages.append(l) } }
            maxRes = video.compactMap(\.res).max()
            maxHDRRes = hdr.compactMap(\.res).max()
            maxFPS = video.compactMap(\.fps).max()
            availableRes = Set(video.compactMap(\.res))
            hdrRes = Set(hdr.compactMap(\.res))
            for f in video {
                let name = (f.videoCodecName ?? "").replacingOccurrences(of: " 10-bit", with: "")
                if !name.isEmpty, !videoCodecs.contains(name) { videoCodecs.append(name) }
            }
        }
    }
    private(set) var derived = Derived([])

    var hasHDR: Bool { derived.hasHDR }
    var hdrTypes: [String] { derived.hdrTypes }
    /// Audio tracks grouped by language, codec and channels.
    var audioTracks: [SourceAudioTrack] { derived.audioTracks }
    var audioLanguages: [String] { derived.audioLanguages }
    var maxRes: Int? { derived.maxRes }
    var maxHDRRes: Int? { derived.maxHDRRes }
    var maxFPS: Double? { derived.maxFPS }
    var availableRes: Set<Int> { derived.availableRes }
    var hdrRes: Set<Int> { derived.hdrRes }
    var videoCodecs: [String] { derived.videoCodecs }
}

// MARK: - Formatting helpers

enum Fmt {
    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()
    private static let lock = NSLock()

    /// Called for every progress update, so the formatter is made once.
    static func bytes(_ b: Int64) -> String {
        lock.lock(); defer { lock.unlock() }
        return byteFormatter.string(fromByteCount: b)
    }
    static func bytes(_ b: Double) -> String { bytes(Int64(b)) }

    static func duration(_ s: Double?) -> String? {
        guard let s, s > 0 else { return nil }
        let t = Int(s.rounded())
        let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    static func resName(_ r: Int) -> String {
        switch r {
        case 4320...: "8K"
        case 2160...: "4K"
        case 1440...: "2K"
        default: "\(r)p"
        }
    }

    static func count(_ n: Int) -> String {
        n.formatted(.number.notation(.compactName).locale(Localizer.shared.locale))
    }

    private static let yyyymmdd: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return f
    }()

    /// "Today", "2 days ago": as precise as a site's list is.
    static func ago(_ d: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: d), to: calendar.startOfDay(for: Date())).day ?? 0
        let f = RelativeDateTimeFormatter()
        f.locale = Localizer.shared.locale
        f.dateTimeStyle = .named
        if days < 7 { return f.localizedString(from: DateComponents(day: -max(days, 0))) }
        if days < 31 { return f.localizedString(from: DateComponents(weekOfMonth: -(days / 7))) }
        return days < 365 ? f.localizedString(from: DateComponents(month: -max(days / 30, 1))) : f.localizedString(from: DateComponents(year: -(days / 365)))
    }

    static func uploadDate(_ s: String?) -> String? {
        guard let s, s.count == 8 else { return nil }
        lock.lock()
        let date = yyyymmdd.date(from: s)
        lock.unlock()
        guard let date else { return nil }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Localizer.shared.locale))
    }

    /// The address of a page, as short as it can be: "youtu.be/dQw4w9WgXcQ". nil for a file.
    static func link(_ link: String) -> String? {
        if let id = YTDLP.youtubeID(link) { return "youtu.be/" + id }
        guard let c = URLComponents(string: link), let host = c.host, c.scheme?.hasPrefix("http") == true else { return nil }
        let rest = c.path == "/" ? "" : c.path
        return (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) + rest + (c.query.map { "?" + $0 } ?? "")
    }

    static func abbreviatePath(_ p: String) -> String {
        let home = NSHomeDirectory()
        return p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nonEmpty: String? { isEmpty ? nil : self }
}
