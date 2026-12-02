import Foundation

/// Builds yt-dlp command lines and interprets its output.
enum YTDLP {
    static let progressPrefix = "@@P|"

    // MARK: URL helpers

    static func normalize(_ raw: String) -> String {
        let s = raw.trimmed
        if s.isEmpty { return s }
        // A bare 11-character YouTube video id.
        if s.count == 11, s.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil {
            return "https://www.youtube.com/watch?v=\(s)"
        }
        if !s.contains("://"), s.contains(".") { return "https://" + s }
        return s
    }

    static func looksLikePlaylist(_ url: String, yesPlaylist: Bool) -> Bool {
        guard let c = URLComponents(string: url) else { return false }
        let path = c.path
        if path.hasPrefix("/playlist") || path.hasPrefix("/@") || path.hasPrefix("/channel/")
            || path.hasPrefix("/c/") || path.hasPrefix("/user/") { return true }
        let hasList = c.queryItems?.contains(where: { $0.name == "list" }) ?? false
        let hasVideo = c.queryItems?.contains(where: { $0.name == "v" }) ?? false
        return hasList && (yesPlaylist || !hasVideo)
    }

    // MARK: Common arguments

    static func commonArgs(_ o: DownloadOptions, tools: Tools) -> [String] {
        var a = ["--color", "never"]
        if o.cookies != .none { a += ["--cookies-from-browser", o.cookies.rawValue] }
        // Deno is enabled by default in yt-dlp; enable other runtimes when Deno is missing.
        if tools.deno == nil {
            if let node = tools.node { a += ["--js-runtimes", "node:\(node.path)"] }
            else if let bun = tools.bun { a += ["--js-runtimes", "bun:\(bun.path)"] }
        }
        return a
    }

    static func analyzeArgs(url: String, o: DownloadOptions, tools: Tools) -> [String] {
        var a = ["-J", "--flat-playlist", "--no-warnings"]
        a.append(o.playlist ? "--yes-playlist" : "--no-playlist")
        a += commonArgs(o, tools: tools)
        a += ["--", url]
        return a
    }

    // MARK: Format selection

    static func hdrFilter(_ m: HDRMode) -> String {
        switch m {
        case .auto: ""
        case .hdrOnly: "[dynamic_range!=SDR]"
        case .sdrOnly: "[dynamic_range=?SDR]"
        }
    }

    static func formatArgs(_ o: DownloadOptions, manualSpec: String?) -> [String] {
        var a: [String] = []
        var sort: [String] = []
        let f = hdrFilter(o.hdrMode)

        if o.mode.hasVideo {
            if let c = o.codec.sortKey { sort.append(c) }
            sort.append(o.quality == .best ? "res" : "res:\(o.quality.rawValue)")
            sort.append(o.fps == .max30 ? "fps:30" : "fps")
            if o.hdrMode != .sdrOnly { sort.append("hdr:12") }
        }

        // When re-encoding later, download into MKV: it holds every codec and subtitle type.
        let container: VideoContainer = o.willReencode ? .mkv : o.container
        switch o.mode {
        case .videoAudio:
            var spec = "bv*\(f)+ba/b\(f)"
            if o.hdrMode != .hdrOnly { spec += "/bv*+ba/b" }
            a += ["-f", spec]
            if container == .mp4 { sort.append("acodec:aac") }
            a += containerArgs(container)
        case .videoOnly:
            var spec = "bv\(f)/bv*\(f)"
            if o.hdrMode != .hdrOnly { spec += "/bv/bv*" }
            a += ["-f", spec]
            a += containerArgs(container)
        case .audioOnly:
            if o.audioFormat.engineNative {
                a += ["-f", "ba/b", "-x", "--audio-format", o.audioFormat.rawValue]
                if !o.audioFormat.isLossless && o.audioFormat != .best {
                    a += ["--audio-quality", o.audioQuality.rawValue]
                }
            } else {
                // Keep the original stream; it's converted to the chosen format afterwards.
                a += ["-f", "ba/b", "-x", "--audio-format", "best"]
            }
            if o.audioFormat.prefersAAC { sort.append("acodec:aac") }
        case .manual:
            a += ["-f", manualSpec?.nonEmpty ?? "bv*+ba/b"]
            a += containerArgs(container)
        }
        if !sort.isEmpty { a += ["-S", sort.joined(separator: ",")] }
        return a
    }

    static func containerArgs(_ c: VideoContainer) -> [String] {
        switch c {
        case .mkv: ["--merge-output-format", "mkv", "--remux-video", "mkv"]
        case .mp4: ["--merge-output-format", "mp4", "--remux-video", "mp4"]
        case .webm: ["--merge-output-format", "webm/mkv"]
        }
    }

    // MARK: Download command

    static func downloadArgs(url: String, o: DownloadOptions, manualSpec: String?, isPlaylist: Bool,
                             tools: Tools, printFile: URL, freshStart: Bool = false, infoJSON: URL? = nil) -> [String] {
        var a: [String] = ["--newline", "--progress-delta", "0.4", "--no-mtime"]
        a += retryArgs
        // Normally a stopped download continues from its ".part" file (HTTP Range);
        // after a failed integrity check it starts over.
        a.append(freshStart ? "--no-continue" : "--continue")
        if let ff = tools.ffmpeg { a += ["--ffmpeg-location", ff.deletingLastPathComponent().path] }
        a += ["--progress-template",
              "download:\(progressPrefix)%(progress.status)s|%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s|%(info.playlist_index)s|%(info.n_entries)s|%(info.title)s"]
        a += ["--print-to-file", "after_move:filepath", printFile.path]
        a += commonArgs(o, tools: tools)
        a += formatArgs(o, manualSpec: manualSpec)

        a += ["-P", o.outputPath]
        let label = fileLabel(o)
        a += label.args
        if isPlaylist {
            a += ["-o", "%(playlist_title,playlist_id|Pleylist).120B/%(playlist_index)03d - %(title).150B [%(id)s]\(label.template).%(ext)s"]
            a += ["--yes-playlist", "--ignore-errors"]
        } else {
            a += ["-o", "%(title).170B [%(id)s]\(label.template).%(ext)s", "--no-playlist"]
        }

        if o.fragments > 1 { a += ["-N", "\(o.fragments)"] }

        let isAudio = o.mode == .audioOnly
        if o.embedMetadata { a.append("--embed-metadata") }
        if o.embedChapters && !isAudio { a.append("--embed-chapters") }
        let canThumb = isAudio ? o.audioFormat.supportsThumbnail : (o.willReencode || o.container != .webm)
        if o.embedThumbnail && canThumb { a += ["--embed-thumbnail", "--convert-thumbnails", "jpg"] }
        if o.subtitles && !isAudio {
            a.append("--write-subs")
            if o.autoSubtitles { a.append("--write-auto-subs") }
            let langs = o.subtitleLangs.replacingOccurrences(of: " ", with: "")
            a += ["--sub-langs", langs.isEmpty ? "all,-live_chat" : langs]
            switch o.subtitleMode {
            // Without no-keep-subs the engine leaves a copy of the subtitle file next to the video.
            case .embed: a += ["--embed-subs", "--compat-options", "no-keep-subs"]
            // Kept next to the video; SRT opens everywhere.
            case .file: a += ["--convert-subs", "srt"]
            }
        }
        if o.sponsorBlock { a += ["--sponsorblock-remove", "sponsor,selfpromo,interaction"] }
        // With a saved analysis the engine skips fetching and decoding the video page again.
        if let infoJSON {
            a += ["--load-info-json", infoJSON.path]
        } else {
            a += ["--", url]
        }
        return a
    }

    /// Waits and retries inside the engine; longer outages are handled by the queue (see DownloadManager).
    static let retryArgs = [
        "--retries", "6", "--fragment-retries", "6", "--extractor-retries", "3", "--file-access-retries", "5",
        "--retry-sleep", "http:exp=1:10", "--retry-sleep", "fragment:exp=1:10", "--retry-sleep", "extractor:exp=1:10",
        "--socket-timeout", "20",
    ]

    /// File names carry the quality, so "Video [720p H.264].mp4" and "Video [2160p60 HDR10 VP9].mkv"
    /// live side by side instead of one being taken for the other.
    static func fileLabel(_ o: DownloadOptions) -> (args: [String], template: String) {
        if o.mode == .audioOnly {
            let lossy = !o.audioFormat.isLossless && o.audioFormat != .best
            guard lossy else { return ([], "") }
            let q = o.audioQuality == .best ? "VBR" : "\(o.audioQuality.rawValue.dropLast())k"
            return ([], " [\(q)]")
        }
        var a = [
            "--parse-metadata",
            "video:%(height|)s|%(fps|)s|%(dynamic_range|)s|%(vcodec|)s:^(?:(?P<lg_h>\\d+))?\\|(?:(?P<lg_fps>[5-9]\\d|1\\d\\d)(?:\\.\\d+)?|[^|]*)\\|(?:SDR|NA|(?P<lg_hdr>[^|]+))?\\|(?:none|NA|(?P<lg_vc>[^.|]+))?",
        ]
        for (re, name) in [("^(avc[13]|h264)$", "H.264"), ("^(hvc1|hev1|hevc|h265)$", "HEVC"), ("^vp0?9$", "VP9"),
                           ("^(av01|av1)$", "AV1"), ("^vp0?8$", "VP8"), ("^(vvc1|vvi1)$", "VVC")] {
            a += ["--replace-in-metadata", "video:lg_vc", re, name]
        }
        a += ["--replace-in-metadata", "video:lg_hdr", "^DV$", "Dolby Vision"]
        a += ["--parse-metadata", "video:%(lg_h&{}p|)s%(lg_fps|)s%(lg_hdr& {}|)s%(lg_vc& {}|)s:^\\s*(?P<lg_label>.+?)\\s*$"]
        // A hand-picked audio-only format has no picture fields: fall back to its format id.
        let fields = o.mode == .manual ? "lg_label,format_id" : "lg_label"
        return (a, "%(\(fields)& [{}]|)s")
    }

    // MARK: Failures

    enum FailureKind { case network, server, permanent }

    /// Whether a failed run is worth retrying automatically.
    static func failureKind(_ raw: String) -> FailureKind {
        let l = raw.lowercased()
        let permanent = ["private video", "video unavailable", "has been removed", "sign in to confirm", "not a bot",
                         "confirm your age", "age-restricted", "members-only", "join this channel", "unsupported url",
                         "is not a valid url", "requested format is not available", "premieres in",
                         "live event will begin", "http error 404", "http error 410", "http error 401",
                         "no space left", "permission denied", "read-only file system", "copyright"]
        if permanent.contains(where: l.contains) { return .permanent }
        let network = ["timed out", "timeout", "urlopen error", "network is unreachable", "network is down",
                       "nodename nor servname", "name or service not known", "name resolution", "failed to resolve",
                       "getaddrinfo", "connection reset", "connection refused", "connection aborted",
                       "remote end closed", "remotedisconnected", "incompleteread", "incomplete read", "broken pipe",
                       "no route to host", "ssl", "eof occurred", "unable to connect", "transporterror",
                       "connectionerror", "did not get any data blocks", "content too short", "bytes read",
                       "giving up after", "unable to download webpage", "unable to download api",
                       "unable to download json", "unable to download data", "unable to fetch",
                       "errno 8]", "errno 50]", "errno 51]", "errno 54]", "errno 57]", "errno 60]", "errno 61]",
                       "errno 64]", "errno 65]"]
        if network.contains(where: l.contains) { return .network }
        if l.range(of: "http error (5\\d\\d|429|403|408)", options: .regularExpression) != nil { return .server }
        return .permanent
    }

    // MARK: Parsing

    struct ParseError: LocalizedError {
        var errorDescription: String? { L("e.parse") }
    }

    /// The JSON document in the engine's output (it prints one line; be lenient about others).
    static func jsonLine(_ data: Data) -> Data? {
        let text = String(decoding: data, as: UTF8.self)
        return text.split(separator: "\n").last(where: { $0.hasPrefix("{") }).map { Data($0.utf8) }
    }

    static func parseInfo(_ data: Data) throws -> VideoInfo {
        // -J prints one JSON document; be lenient about extra lines.
        let text = String(decoding: data, as: UTF8.self)
        let jsonLine = text.split(separator: "\n").last(where: { $0.hasPrefix("{") }).map(String.init) ?? text
        guard let obj = try JSONSerialization.jsonObject(with: Data(jsonLine.utf8)) as? [String: Any] else {
            throw ParseError()
        }
        return VideoInfo(json: obj)
    }

    static func lastError(in text: String) -> String? {
        text.split(separator: "\n").map(String.init).last(where: { $0.hasPrefix("ERROR:") })
    }

    static func friendlyError(_ raw: String) -> String {
        let line = lastError(in: raw) ?? raw.split(separator: "\n").last.map(String.init) ?? raw
        var msg = line.replacingOccurrences(of: "ERROR: ", with: "").trimmed
        if let r = msg.range(of: "^\\[[^\\]]+\\] [^:]+: ", options: .regularExpression) { msg.removeSubrange(r) }
        let l = msg.lowercased()
        let hint: String?
        if l.contains("sign in to confirm") || l.contains("not a bot") {
            hint = L("yt.bot")
        } else if l.contains("confirm your age") || l.contains("age-restricted") || l.contains("inappropriate") {
            hint = L("yt.age")
        } else if l.contains("private video") {
            hint = L("yt.private")
        } else if l.contains("members-only") || l.contains("join this channel") {
            hint = L("yt.members")
        } else if l.contains("video unavailable") || l.contains("has been removed") {
            hint = L("yt.unavailable")
        } else if l.contains("unsupported url") || l.contains("is not a valid url") {
            hint = L("yt.badLink")
        } else if l.contains("requested format is not available") {
            hint = L("yt.noFormat")
        } else if l.contains("premieres in") || l.contains("live event will begin") {
            hint = L("yt.notStarted")
        } else if failureKind(l) == .network {
            hint = L("yt.net")
        } else if l.contains("http error 403") {
            hint = L("yt.403")
        } else {
            hint = nil
        }
        if let hint { return msg.isEmpty ? hint : "\(hint)\n\n\(msg)" }
        return msg.isEmpty ? L("e.unknown") : msg
    }
}

// MARK: - Predicting what yt-dlp will choose (for the summary bar)

enum FormatPredictor {
    struct Choice {
        var video: MediaFormat?
        var audio: MediaFormat?
        var size: Int64? {
            let s = [video?.size, audio?.size].compactMap { $0 }
            return s.isEmpty ? nil : s.reduce(0, +)
        }
    }

    static func lexLess(_ a: [Double], _ b: [Double]) -> Bool {
        for (x, y) in zip(a, b) where x != y { return x < y }
        return false
    }

    static func bestAudio(_ formats: [MediaFormat], preferAAC: Bool) -> MediaFormat? {
        let cands = formats.filter { $0.hasAudio && !$0.hasVideo }
        let noDRC = cands.filter { !$0.id.contains("drc") }
        let pool = noDRC.isEmpty ? cands : noDRC
        // Mirrors yt-dlp's default order: lang, quality, channels, acodec, size/bitrate.
        func acodecRank(_ f: MediaFormat) -> Double {
            let c = (f.acodec ?? "").lowercased()
            if c.hasPrefix("flac") || c.hasPrefix("alac") { return 6 }
            if c.hasPrefix("opus") { return 5 }
            if c.hasPrefix("vorbis") { return 4 }
            if c.hasPrefix("mp4a") || c.hasPrefix("aac") { return 3 }
            if c.hasPrefix("mp3") { return 2 }
            return 1
        }
        func key(_ f: MediaFormat) -> [Double] {
            [preferAAC ? ((f.acodec ?? "").hasPrefix("mp4a") ? 0 : 1) : 0,
             -Double(f.languagePreference ?? -1),
             -(f.quality ?? 0),
             -Double(f.audioChannels ?? 2),
             -acodecRank(f),
             -(f.abr ?? f.tbr ?? 0)]
        }
        return pool.min { lexLess(key($0), key($1)) }
    }

    static func choose(_ info: VideoInfo, _ o: DownloadOptions, manual: String) -> Choice {
        let fmts = info.formats
        switch o.mode {
        case .audioOnly:
            return Choice(video: nil, audio: bestAudio(fmts, preferAAC: o.audioFormat.prefersAAC))
        case .manual:
            let ids = manual.split(separator: "+").map(String.init)
            let picked = ids.compactMap { id in fmts.first { $0.id == id } }
            let v = picked.first(where: \.hasVideo)
            var a = picked.first { $0.hasAudio && !$0.hasVideo }
            if a == nil, ids.contains("ba") { a = bestAudio(fmts, preferAAC: o.container == .mp4) }
            return Choice(video: v, audio: a)
        case .videoAudio, .videoOnly:
            var cands = fmts.filter(\.hasVideo)
            switch o.hdrMode {
            case .hdrOnly: cands = cands.filter(\.isHDR)
            case .sdrOnly: cands = cands.filter { !$0.isHDR }
            case .auto: break
            }
            if o.mode == .videoOnly {
                let vo = cands.filter { !$0.hasAudio }
                if !vo.isEmpty { cands = vo }
            }
            let target = o.quality == .best ? Int.max : o.quality.rawValue
            let prefRank: Double? = switch o.codec {
            case .auto: nil
            case .av1: 6
            case .vp9: 5
            case .h264: 2
            }
            func key(_ f: MediaFormat) -> [Double] {
                let r = Double(f.res ?? 0)
                let inRange = (f.res ?? 0) <= target
                let fps = f.fps ?? 30
                return [
                    prefRank.map { f.codecRank <= $0 ? 0 : 1 } ?? 0,
                    inRange ? 0 : 1,
                    inRange ? -r : r,
                    o.fps == .max30 ? (fps <= 31 ? 0 : 1) : 0,
                    -fps,
                    o.hdrMode == .sdrOnly ? 0 : (f.isHDR ? 0 : 1),
                    -(prefRank.map { f.codecRank <= $0 ? f.codecRank : 0 } ?? f.codecRank),
                    -(f.tbr ?? 0),
                ]
            }
            let v = cands.min { lexLess(key($0), key($1)) }
            var a: MediaFormat?
            if o.mode == .videoAudio, let v, !v.hasAudio {
                a = bestAudio(fmts, preferAAC: o.container == .mp4)
            }
            return Choice(video: v, audio: a)
        }
    }

    /// Two lines describing what will be downloaded.
    static func summary(info: VideoInfo?, o: DownloadOptions, manual: String, includeFolder: Bool = true) -> (title: String, detail: String) {
        let folder = includeFolder ? Fmt.abbreviatePath(o.outputPath) : ""
        if let info, info.isPlaylist {
            let n = info.playlistCount ?? info.entries.count
            return (L("pill.playlist", "\(n)"), optionsDescription(o) + (folder.isEmpty ? "" : " → \(folder)"))
        }
        guard let info, !info.formats.isEmpty else {
            return (optionsTitle(o), optionsDescription(o) + (folder.isEmpty ? "" : " → \(folder)"))
        }
        let c = choose(info, o, manual: manual)
        var title = ""
        var parts: [String] = []
        if let v = c.video {
            title = v.resLabel
            if v.isHDR { title += " · HDR" }
            parts.append(v.videoCodecName ?? v.ext)
        }
        if let a = c.audio {
            let ab = a.abr.map { " \(Int($0.rounded()))k" } ?? ""
            if title.isEmpty { title = optionsTitle(o) }
            parts.append(c.video == nil ? L("sum.source", (a.audioCodecName ?? a.ext) + ab) : (a.audioCodecName ?? a.ext) + ab)
        } else if let v = c.video, let an = v.audioCodecName {
            parts.append(an)
        }
        if title.isEmpty { return (optionsTitle(o), optionsDescription(o) + (folder.isEmpty ? "" : " → \(folder)")) }
        var detail = parts.joined(separator: " + ")
        switch o.mode {
        case .audioOnly: detail += " → \(o.audioFormat == .best ? L("sum.orig") : o.audioFormat.rawValue.uppercased())"
        default: detail += " → " + (o.willReencode ? o.encodeSettings.label : o.container.rawValue.uppercased())
        }
        if o.subtitles, o.mode != .audioOnly, !info.subtitleLanguages.isEmpty || info.autoCaptionLanguage != nil {
            detail += " + " + L("sum.subs")
        }
        if o.mode != .audioOnly, !o.willReencode, o.hdrConversion != .none, c.video?.isHDR == true {
            detail += o.hdrConversion == .appleHDR ? " → Apple HDR (HEVC)" : " → SDR"
        }
        if let s = c.size { detail += " · ≈ \(Fmt.bytes(s))" }
        if !folder.isEmpty { detail += " · \(folder)" }
        return (title, detail)
    }

    static func optionsTitle(_ o: DownloadOptions) -> String {
        switch o.mode {
        case .audioOnly:
            L("sum.audio", o.audioFormat == .best ? L("sum.orig")
                : o.audioFormat.rawValue.uppercased()
                  + (o.audioFormat.isLossless ? "" : (o.audioQuality == .best ? " VBR" : " \(o.audioQuality.rawValue.dropLast())k")))
        case .manual: L("sum.manual")
        default: o.quality.title + (o.hdrMode == .sdrOnly ? " · SDR" : o.hdrMode == .hdrOnly ? " · HDR" : "")
        }
    }

    static func optionsDescription(_ o: DownloadOptions) -> String {
        switch o.mode {
        case .audioOnly:
            let q = o.audioFormat.isLossless || o.audioFormat == .best ? "" : " · \(o.audioQuality.title)"
            return o.audioFormat.title + q
        default:
            var s = [o.quality.title, o.hdrMode.title,
                     o.willReencode ? o.encodeSettings.label : o.container.rawValue.uppercased()]
            if o.codec != .auto { s.insert(o.codec.title, at: 1) }
            return s.joined(separator: " · ")
        }
    }
}
