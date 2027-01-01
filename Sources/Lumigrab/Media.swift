import Foundation

// MARK: - Display names

enum MediaNames {
    /// Language name in the interface language ("en-US" → "inglizça (AQŞ)").
    private static var languageCache: [String: String] = [:]
    private static let cacheLock = NSLock()

    /// Looked up for every row of the formats table, so names are remembered.
    static func language(_ code: String?) -> String? {
        guard let code, !code.isEmpty, !["und", "NA", "none", "zxx", "mis"].contains(code) else { return nil }
        let loc = Localizer.shared.locale
        let key = loc.identifier + "|" + code
        cacheLock.lock()
        if let hit = languageCache[key] { cacheLock.unlock(); return hit }
        cacheLock.unlock()
        let raw = loc.localizedString(forIdentifier: code) ?? loc.localizedString(forLanguageCode: code) ?? code
        let name = raw.prefix(1).uppercased() + raw.dropFirst()
        cacheLock.lock()
        languageCache[key] = name
        cacheLock.unlock()
        return name
    }

    static func channels(_ n: Int) -> String {
        switch n {
        case 1: L("ch.mono")
        case 2: L("stereo").prefix(1).uppercased() + L("stereo").dropFirst()
        case 6: "5.1 Surround"
        case 7: "6.1 Surround"
        case 8: "7.1 Surround"
        default: L("ch", "\(n)")
        }
    }

    /// ffprobe channel layout ("5.1(side)", "stereo") → readable text.
    static func layout(_ layout: String?, channels: Int) -> String {
        guard let l = layout?.lowercased(), !l.isEmpty, l != "unknown" else { return MediaNames.channels(channels) }
        if l == "mono" { return MediaNames.channels(1) }
        if l == "stereo" { return MediaNames.channels(2) }
        if l == "quad" || l.hasPrefix("4.0") { return "4.0" }
        let base = l.split(separator: "(").first.map(String.init) ?? l
        switch base {
        case "2.1", "3.0", "3.1", "4.1", "5.0": return base
        case "5.1", "6.1", "7.1": return "\(base) Surround"
        case "5.1.2", "5.1.4", "7.1.2", "7.1.4": return "\(base) Surround"
        default: return MediaNames.channels(channels)
        }
    }

    /// Audio codec name from an ffprobe stream (codec + profile).
    static func audioCodec(_ codec: String, profile: String?) -> String {
        let p = profile ?? ""
        switch codec {
        case "aac": return p.hasPrefix("HE-AACv2") ? "AAC (HE-AAC v2)" : p.hasPrefix("HE") ? "AAC (HE-AAC)" : "AAC"
        case "mp3": return "MP3"
        case "opus": return "Opus"
        case "vorbis": return "Vorbis"
        case "flac": return "FLAC"
        case "alac": return "ALAC (Apple Lossless)"
        case "ac3": return "Dolby Digital (AC-3)"
        case "eac3": return "Dolby Digital Plus (E-AC-3)"
        case "truehd": return "Dolby TrueHD"
        case "mlp": return "Dolby MLP"
        case "ac4": return "Dolby AC-4"
        case "dts":
            if p.contains("DTS:X") { return "DTS:X" }
            if p.contains("MA") { return "DTS-HD Master Audio" }
            if p.contains("HRA") { return "DTS-HD High Resolution" }
            if p.contains("Express") { return "DTS Express" }
            return p.isEmpty ? "DTS" : p
        case "wmav1", "wmav2": return "WMA"
        case "wmapro": return "WMA Pro"
        default:
            if codec.hasPrefix("pcm_") {
                let bits = codec.filter(\.isNumber)
                return bits.isEmpty ? "PCM" : "PCM \(bits)-bit"
            }
            return codec.uppercased()
        }
    }

    /// Short audio codec name from a site's codec string ("mp4a.40.2", "ec+3", "opus").
    static func audioCodec(site raw: String?) -> String? {
        guard let raw, raw != "none" else { return nil }
        let c = raw.lowercased()
        if c.hasPrefix("mp4a.40.5") || c.hasPrefix("mp4a.40.29") { return "AAC (HE-AAC)" }
        if c.hasPrefix("mp4a") || c.hasPrefix("aac") { return "AAC" }
        if c.hasPrefix("opus") { return "Opus" }
        if c.hasPrefix("vorbis") { return "Vorbis" }
        if c.hasPrefix("mp3") || c == "mp4a.6b" || c == "mp4a.69" { return "MP3" }
        if c.hasPrefix("ec-3") || c.hasPrefix("ec+3") || c.hasPrefix("eac3") { return "Dolby Digital Plus (E-AC-3)" }
        if c.hasPrefix("ac-3") || c.hasPrefix("ac3") { return "Dolby Digital (AC-3)" }
        if c.hasPrefix("ac-4") || c.hasPrefix("ac4") { return "Dolby AC-4" }
        if c.hasPrefix("mlpa") || c.hasPrefix("truehd") { return "Dolby TrueHD" }
        if c.hasPrefix("dtsx") { return "DTS:X" }
        if c.hasPrefix("dtsh") || c.hasPrefix("dtsl") { return "DTS-HD" }
        if c.hasPrefix("dts") { return "DTS" }
        if c.hasPrefix("flac") || c.hasPrefix("fLaC") { return "FLAC" }
        if c.hasPrefix("alac") { return "ALAC" }
        return raw
    }

    static func videoCodec(_ codec: String, profile: String?) -> String {
        let p = profile ?? ""
        switch codec {
        case "h264": return "H.264 / AVC" + (p.isEmpty ? "" : " (\(p))")
        case "hevc": return "H.265 / HEVC" + (p.isEmpty ? "" : " (\(p))")
        case "av1": return "AV1" + (p.isEmpty ? "" : " (\(p))")
        case "vp9": return "VP9" + (p.isEmpty ? "" : " (\(p))")
        case "vp8": return "VP8"
        case "vvc": return "H.266 / VVC"
        case "prores": return "Apple ProRes" + (p.isEmpty ? "" : " \(p)")
        case "dnxhd": return p.isEmpty ? "DNxHD" : p.replacingOccurrences(of: "DNXHR", with: "DNxHR")
        case "mpeg4": return "MPEG-4 Part 2"
        case "mpeg2video": return "MPEG-2"
        case "mjpeg": return "Motion JPEG"
        case "wmv1", "wmv2", "wmv3": return "WMV"
        case "gif": return "GIF"
        default: return codec.uppercased()
        }
    }

    static func videoCodecShort(_ codec: String) -> String {
        switch codec {
        case "h264": "H.264"
        case "hevc": "HEVC"
        case "av1": "AV1"
        case "vp9": "VP9"
        case "vp8": "VP8"
        case "vvc": "VVC"
        case "prores": "ProRes"
        case "dnxhd": "DNxHR"
        case "mpeg2video": "MPEG-2"
        case "mpeg4": "MPEG-4"
        default: codec.uppercased()
        }
    }

    static func audioCodecShort(_ codec: String) -> String {
        switch codec {
        case "ac3": "AC-3"
        case "eac3": "E-AC-3"
        case "truehd": "TrueHD"
        case "aac": "AAC"
        case "opus": "Opus"
        case "vorbis": "Vorbis"
        case "mp3": "MP3"
        case "flac": "FLAC"
        case "alac": "ALAC"
        case "dts": "DTS"
        default: codec.hasPrefix("pcm_") ? "PCM" : codec.uppercased()
        }
    }

    /// yt-dlp's dynamic range names → display names.
    static func dynamicRange(_ raw: String) -> String {
        switch raw {
        case "DV": "Dolby Vision"
        case "HDR10+": "HDR10+"
        case "HDR12": "HDR (12-bit)"
        default: raw
        }
    }

    static func sampleRate(_ hz: Int) -> String {
        if hz % 1000 == 0 { return "\(hz / 1000) kHz" }
        return String(format: hz % 100 == 0 ? "%.1f kHz" : "%.2f kHz", Double(hz) / 1000)
    }

    static func primaries(_ p: String) -> String? {
        switch p {
        case "bt2020": "BT.2020"
        case "bt709": "BT.709"
        case "bt470bg": "BT.601 (PAL)"
        case "smpte170m": "BT.601 (NTSC)"
        case "smpte432": "Display P3"
        case "", "unknown", "reserved": nil
        default: p
        }
    }

    static func kbps(_ v: Double) -> String {
        v >= 1000 ? String(format: "%.1f Mbit/s", v / 1000) : "\(Int(v.rounded())) kbit/s"
    }
}

// MARK: - Audio tracks the site offers (before download)

struct SourceAudioTrack: Identifiable, Hashable {
    let id: String
    let language: String?
    let isOriginal: Bool
    let codec: String
    let channels: Int?
    let atmos: Bool
    let bitrate: Double?        // kbit/s
    let sampleRate: Int?
    let formatIDs: [String]

    var languageName: String? { MediaNames.language(language) }

    /// "Inglizça (original) — Opus — Stereo — 48 kHz — 129 kbit/s"
    var line: String {
        var parts: [String] = []
        if let n = languageName { parts.append(isOriginal ? "\(n) (\(L("aud.original")))" : n) }
        parts.append(codec)
        if let c = channels { parts.append(MediaNames.channels(c)) }
        if atmos { parts.append("Dolby Atmos") }
        if let s = sampleRate { parts.append(MediaNames.sampleRate(s)) }
        if let b = bitrate { parts.append(MediaNames.kbps(b)) }
        return parts.joined(separator: " — ")
    }

    /// Short text for a chip: "Inglizça (asl) · Opus · Stereo · 48 kHz · 129k".
    var chip: String {
        var parts: [String] = []
        if let n = languageName { parts.append(isOriginal ? "\(n) (\(L("aud.original")))" : n) }
        parts.append(Self.shortCodec(codec))
        if let c = channels { parts.append(c == 6 ? "5.1" : c == 8 ? "7.1" : MediaNames.channels(c)) }
        if let s = sampleRate { parts.append(MediaNames.sampleRate(s)) }
        if let b = bitrate { parts.append("\(Int(b.rounded()))k") }
        return parts.joined(separator: " · ")
    }

    /// Tracks with the same channel layout share one chip; the full lines go into its tooltip.
    static func channelGroups(_ tracks: [SourceAudioTrack]) -> [(title: String, details: String)] {
        var order: [Int] = []
        var groups: [Int: [SourceAudioTrack]] = [:]
        for t in tracks {
            let key = t.channels ?? 0
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(t)
        }
        return order.map { key in
            let list = groups[key] ?? []
            var codecs: [String] = []
            for t in list { let c = shortCodec(t.codec); if !codecs.contains(c) { codecs.append(c) } }
            let name: String = switch key {
            case 0: L("audio")
            case 6: "5.1"
            case 8: "7.1"
            default: MediaNames.channels(key)
            }
            return (([name] + codecs).joined(separator: " · "), list.map(\.line).joined(separator: "\n"))
        }
    }

    /// "Dolby Digital Plus (E-AC-3)" → "Dolby Digital Plus", "AAC (HE-AAC)" → "HE-AAC".
    static func shortCodec(_ c: String) -> String {
        guard let open = c.firstIndex(of: "(") else { return c }
        if c.hasPrefix("AAC") { return String(c[c.index(after: open)...].dropLast()) }
        return String(c[..<open]).trimmingCharacters(in: .whitespaces)
    }

    /// Groups the site's audio formats into tracks (language × codec × channels).
    static func tracks(from formats: [MediaFormat]) -> [SourceAudioTrack] {
        var pool = formats.filter { $0.hasAudio && !$0.hasVideo }
        if pool.isEmpty { pool = formats.filter(\.hasAudio) }
        let noDRC = pool.filter { !$0.id.contains("drc") }
        if !noDRC.isEmpty { pool = noDRC }

        var groups: [String: [MediaFormat]] = [:]
        var order: [String] = []
        for f in pool {
            let codec = MediaNames.audioCodec(site: f.acodec) ?? f.ext.uppercased()
            let key = "\(f.language ?? "")|\(codec)|\(f.audioChannels ?? 0)|\(f.isAtmos)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(f)
        }
        let tracks = order.compactMap { key -> SourceAudioTrack? in
            guard let fs = groups[key],
                  let best = fs.max(by: { ($0.abr ?? $0.tbr ?? 0) < ($1.abr ?? $1.tbr ?? 0) }) else { return nil }
            let original = fs.contains { ($0.note ?? "").lowercased().contains("original") }
            return SourceAudioTrack(id: key, language: best.language, isOriginal: original,
                                    codec: MediaNames.audioCodec(site: best.acodec) ?? best.ext.uppercased(),
                                    channels: best.audioChannels, atmos: best.isAtmos,
                                    bitrate: best.abr ?? (best.hasVideo ? nil : best.tbr),
                                    sampleRate: best.asr, formatIDs: fs.map(\.id))
        }
        let pref = Dictionary(pool.map { ($0.language ?? "", $0.languagePreference ?? -1) }, uniquingKeysWith: max)
        func rank(_ c: String) -> Int {
            ["FLAC", "ALAC", "Dolby TrueHD", "DTS-HD", "Opus", "Dolby Digital Plus (E-AC-3)", "Dolby Digital (AC-3)",
             "Vorbis", "AAC", "MP3"].firstIndex { c.hasPrefix($0) }.map { 20 - $0 } ?? 0
        }
        return tracks.sorted {
            if $0.isOriginal != $1.isOriginal { return $0.isOriginal }
            let p0 = pref[$0.language ?? ""] ?? -1, p1 = pref[$1.language ?? ""] ?? -1
            if p0 != p1 { return p0 > p1 }
            if ($0.language ?? "") != ($1.language ?? "") { return ($0.language ?? "") < ($1.language ?? "") }
            if ($0.channels ?? 0) != ($1.channels ?? 0) { return ($0.channels ?? 0) > ($1.channels ?? 0) }
            if rank($0.codec) != rank($1.codec) { return rank($0.codec) > rank($1.codec) }
            return ($0.bitrate ?? 0) > ($1.bitrate ?? 0)
        }
    }
}

extension MediaFormat {
    /// Dolby Atmos only when the site says so: the "ec+3" (E-AC-3 JOC) codec tag or an explicit note.
    var isAtmos: Bool {
        let c = (acodec ?? "").lowercased()
        let text = ((note ?? "") + " " + (formatText ?? "")).lowercased()
        return c.hasPrefix("ec+3") || c.contains("joc") || text.contains("atmos")
    }
}

// MARK: - What a downloaded file really contains (read with ffprobe)

struct FileMedia: Codable, Hashable {
    struct Video: Codable, Hashable {
        var codec: String
        var profile: String?
        var width: Int
        var height: Int
        var fps: Double
        var bitDepth: Int?
        var transfer: String?
        var primaries: String?
        var hdr: String?           // nil = SDR
        var mastering: Bool
        var maxCLL: Int?
        var maxFALL: Int?
        var masterNits: Double?
        var bitrate: Double?       // kbit/s
    }
    struct Audio: Codable, Hashable {
        var codec: String
        var profile: String?
        var channels: Int
        var layout: String?
        var sampleRate: Int?
        var bitrate: Double?       // kbit/s
        var language: String?
        var title: String?
        var atmos: Bool
    }

    var path: String
    var duration: Double
    var size: Int64
    var container: String
    var video: Video?
    var audio: [Audio]
    var subtitles: Int
    /// Time of the last packet actually present (only measured for integrity checks).
    var endTime: Double? = nil

    var fileName: String { (path as NSString).lastPathComponent }

    var resolutionName: String? {
        guard let v = video else { return nil }
        let r = min(v.width, v.height)
        let fps = v.fps > 31 ? "\(Int(v.fps.rounded()))" : ""
        let name = Fmt.resName(r)
        return name.hasSuffix("p") ? "\(r)p\(fps)" : "\(name) (\(r)p\(fps))"
    }

    /// One line for the queue: "4K (2160p60) · VP9 · HDR10 · 10-bit · Opus Stereo".
    var summary: String {
        var parts: [String] = []
        if let v = video {
            parts.append(resolutionName ?? "")
            parts.append(MediaNames.videoCodecShort(v.codec))
            if v.hdr != nil { parts.append("HDR") }
            if let b = v.bitDepth, b > 8 { parts.append("\(b)-bit") }
        }
        if let a = audio.first {
            var s = MediaNames.audioCodecShort(a.codec) + " " + MediaNames.layout(a.layout, channels: a.channels)
            if a.atmos { s += " · Atmos" }
            parts.append(s)
            if audio.count > 1 { parts.append(L("aud.more", "\(audio.count - 1)")) }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Readable lines for the details sheet.
    var detailLines: [(String, String)] {
        var rows: [(String, String)] = []
        rows.append((L("mi.container"), container))
        if let d = Fmt.duration(duration) { rows.append((L("mi.duration"), d)) }
        rows.append((L("mi.size"), Fmt.bytes(size)))
        if let v = video {
            rows.append((L("mi.quality"), "\(resolutionName ?? "") · \(v.width)×\(v.height)"
                         + (v.fps > 0 ? " · \(String(format: v.fps.rounded() == v.fps ? "%.0f" : "%.2f", v.fps)) fps" : "")))
            rows.append((L("mi.vcodec"), MediaNames.videoCodec(v.codec, profile: v.profile)
                         + (v.bitrate.map { " · " + MediaNames.kbps($0) } ?? "")))
            var hdr = v.hdr ?? L("mi.sdr")
            if let b = v.bitDepth { hdr += " · \(b)-bit" }
            if let p = v.primaries.flatMap(MediaNames.primaries) { hdr += " · " + p }
            rows.append(("HDR", hdr))
            if v.hdr != nil {
                var meta: [String] = []
                if v.mastering {
                    let nits = v.masterNits.flatMap { $0 >= 1 ? " \(Int($0.rounded())) nit" : nil } ?? ""
                    meta.append(L("mi.mastering") + nits)
                }
                if let c = v.maxCLL, c > 0 { meta.append("MaxCLL \(c)") }
                if let f = v.maxFALL, f > 0 { meta.append("MaxFALL \(f)") }
                rows.append((L("mi.hdrMeta"), meta.isEmpty ? L("mi.noMeta") : meta.joined(separator: " · ")))
            }
        }
        for (i, a) in audio.enumerated() {
            var parts: [String] = []
            if let n = MediaNames.language(a.language) { parts.append(n) }
            parts.append(MediaNames.audioCodec(a.codec, profile: a.profile))
            parts.append(MediaNames.layout(a.layout, channels: a.channels))
            if a.atmos { parts.append("Dolby Atmos") }
            if let s = a.sampleRate { parts.append(MediaNames.sampleRate(s)) }
            if let b = a.bitrate { parts.append(MediaNames.kbps(b)) }
            rows.append((audio.count > 1 ? "\(L("audio")) \(i + 1)" : L("audio"), parts.joined(separator: " — ")))
        }
        if audio.isEmpty { rows.append((L("audio"), L("enc.noAudio"))) }
        if subtitles > 0 { rows.append((L("subtitles"), "\(subtitles)")) }
        return rows
    }
}

enum MediaInspector {
    /// Reads streams, HDR metadata and audio layout of a file. nil = unreadable (damaged or not media).
    static func inspect(_ file: URL, ffprobe: URL, checkEnd: Bool = false) async -> FileMedia? {
        let args = ["-v", "error", "-show_format", "-show_streams", "-of", "json", file.path]
        guard let r = try? await ProcessRunner.run(ffprobe, args, environment: ToolLocator.environment), r.status == 0,
              let obj = try? JSONSerialization.jsonObject(with: r.stdout) as? [String: Any],
              let format = obj["format"] as? [String: Any] else { return nil }
        let streams = (obj["streams"] as? [[String: Any]]) ?? []
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0
        var m = FileMedia(path: file.path, duration: dbl(format["duration"]) ?? 0, size: size,
                          container: containerName(format, ext: file.pathExtension), video: nil, audio: [], subtitles: 0)

        for s in streams {
            let type = s["codec_type"] as? String
            let codec = (s["codec_name"] as? String) ?? "?"
            let tags = s["tags"] as? [String: Any] ?? [:]
            let disp = s["disposition"] as? [String: Any] ?? [:]
            switch type {
            case "video" where m.video == nil && (disp["attached_pic"] as? Int ?? 0) == 0:
                var v = FileMedia.Video(codec: codec, profile: s["profile"] as? String,
                                        width: s["width"] as? Int ?? 0, height: s["height"] as? Int ?? 0,
                                        fps: rate(s["avg_frame_rate"]) ?? rate(s["r_frame_rate"]) ?? 0,
                                        bitDepth: bitDepth(s), transfer: s["color_transfer"] as? String,
                                        primaries: s["color_primaries"] as? String, hdr: nil, mastering: false,
                                        maxCLL: nil, maxFALL: nil, masterNits: nil,
                                        bitrate: bitrate(s, tags: tags))
                let side = (s["side_data_list"] as? [[String: Any]]) ?? []
                var dv: [String: Any]?
                for d in side {
                    let t = (d["side_data_type"] as? String) ?? ""
                    if t.contains("DOVI") { dv = d }
                    readHDRSideData(d, into: &v)
                }
                // HDR10+ and (for some codecs) mastering data live in the frames.
                if dv == nil, v.transfer == "smpte2084" || v.transfer == "arib-std-b67" {
                    for d in await firstFrameSideData(file, ffprobe: ffprobe) {
                        let t = (d["side_data_type"] as? String) ?? ""
                        if t.contains("2094-40") || t.contains("HDR10+") { v.hdr = "HDR10+" }
                        if t.contains("DOVI") || t.contains("Dolby Vision") { dv = d }
                        readHDRSideData(d, into: &v)
                    }
                }
                if let dv {
                    let profile = dv["dv_profile"] as? Int
                    let compat = dv["dv_bl_signal_compatibility_id"] as? Int
                    var name = "Dolby Vision" + (profile.map { " \($0)" } ?? "")
                    if let compat, compat > 0 { name += profile == 8 ? ".\(compat)" : "" }
                    if compat == 1 || compat == 6 { name += " (HDR10)" } else if compat == 4 { name += " (HLG)" }
                    v.hdr = name
                } else if v.hdr == nil {
                    switch v.transfer {
                    case "smpte2084": v.hdr = "HDR10"
                    case "arib-std-b67": v.hdr = "HLG"
                    default: break
                    }
                }
                m.video = v
            case "audio":
                let profile = s["profile"] as? String
                let atmos = (profile ?? "").localizedCaseInsensitiveContains("atmos")
                    || ((s["codec_tag_string"] as? String) ?? "") == "ec+3"
                m.audio.append(FileMedia.Audio(codec: codec, profile: profile, channels: s["channels"] as? Int ?? 0,
                                               layout: s["channel_layout"] as? String,
                                               sampleRate: (s["sample_rate"] as? String).flatMap { Int($0) },
                                               bitrate: bitrate(s, tags: tags),
                                               language: tags["language"] as? String, title: tags["title"] as? String,
                                               atmos: atmos))
            case "subtitle":
                m.subtitles += 1
            default:
                break
            }
        }
        if m.video == nil && m.audio.isEmpty { return nil }
        // The header can claim the full length even when the data stops early: look at the real last packets.
        if checkEnd, m.duration > 10 {
            m.endTime = await lastPacketTime(file, duration: m.duration, ffprobe: ffprobe)
        }
        return m
    }

    /// The latest packet end in the last few seconds of the file; 0 when that part has no data at all.
    static func lastPacketTime(_ file: URL, duration: Double, ffprobe: URL) async -> Double? {
        let from = String(format: "%.3f", max(duration - 6, 0))
        let args = ["-v", "error", "-read_intervals", "\(from)%", "-show_entries", "packet=pts_time,duration_time",
                    "-of", "csv=p=0", file.path]
        guard let r = try? await ProcessRunner.run(ffprobe, args, environment: ToolLocator.environment) else { return nil }
        var end = 0.0
        for line in r.stdoutString.split(separator: "\n") {
            let parts = line.split(separator: ",").map(String.init)
            guard let pts = parts.first.flatMap(Double.init) else { continue }
            end = max(end, pts + (parts.count > 1 ? Double(parts[1]) ?? 0 : 0))
        }
        return end
    }

    private static func firstFrameSideData(_ file: URL, ffprobe: URL) async -> [[String: Any]] {
        let args = ["-v", "error", "-select_streams", "v:0", "-read_intervals", "%+#8", "-show_frames",
                    "-show_entries", "frame=side_data_list", "-of", "json", file.path]
        guard let r = try? await ProcessRunner.run(ffprobe, args, environment: ToolLocator.environment), r.status == 0,
              let obj = try? JSONSerialization.jsonObject(with: r.stdout) as? [String: Any],
              let frames = obj["frames"] as? [[String: Any]] else { return [] }
        return frames.flatMap { ($0["side_data_list"] as? [[String: Any]]) ?? [] }
    }

    private static func readHDRSideData(_ d: [String: Any], into v: inout FileMedia.Video) {
        let t = (d["side_data_type"] as? String) ?? ""
        if t.contains("Mastering display") {
            v.mastering = true
            if let s = d["max_luminance"] as? String {
                let p = s.split(separator: "/").compactMap { Double($0) }
                if p.count == 2, p[1] > 0 { v.masterNits = p[0] / p[1] }
            }
        } else if t.contains("Content light level") {
            v.maxCLL = d["max_content"] as? Int
            v.maxFALL = d["max_average"] as? Int
        }
    }

    private static func containerName(_ f: [String: Any], ext: String) -> String {
        let e = ext.lowercased()
        let known = ["mp4": "MP4", "m4v": "M4V", "mov": "MOV (QuickTime)", "mkv": "MKV (Matroska)", "webm": "WebM",
                     "avi": "AVI", "ts": "MPEG-TS", "flv": "FLV", "3gp": "3GP", "wmv": "WMV", "gif": "GIF",
                     "mp3": "MP3", "m4a": "M4A", "m4r": "M4R", "opus": "Opus", "ogg": "Ogg", "flac": "FLAC",
                     "wav": "WAV", "aiff": "AIFF", "ac3": "AC-3", "eac3": "E-AC-3", "wma": "WMA", "aac": "AAC"]
        return known[e] ?? (f["format_long_name"] as? String) ?? e.uppercased()
    }

    private static func dbl(_ v: Any?) -> Double? {
        if let s = v as? String { return Double(s) }
        return (v as? NSNumber)?.doubleValue
    }

    private static func rate(_ v: Any?) -> Double? {
        guard let s = v as? String else { return nil }
        let p = s.split(separator: "/").compactMap { Double($0) }
        guard p.count == 2, p[1] > 0, p[0] > 0 else { return nil }
        return p[0] / p[1]
    }

    private static func bitDepth(_ s: [String: Any]) -> Int? {
        if let b = (s["bits_per_raw_sample"] as? String).flatMap({ Int($0) }), b > 0 { return b }
        let pix = (s["pix_fmt"] as? String) ?? ""
        if pix.contains("p10") || pix == "p010le" || pix.contains("x2rgb10") { return 10 }
        if pix.contains("p12") { return 12 }
        if pix.contains("p16") { return 16 }
        return pix.isEmpty ? nil : 8
    }

    private static func bitrate(_ s: [String: Any], tags: [String: Any]) -> Double? {
        let raw = dbl(s["bit_rate"]) ?? dbl(tags["BPS"]) ?? dbl(tags["BPS-eng"])
        return raw.flatMap { $0 > 0 ? $0 / 1000 : nil }
    }
}

// MARK: - File names

enum FileNames {
    /// "Video (HEVC).mov" → "Video (HEVC) (2).mov" when the name is taken, so nothing is overwritten.
    static func unique(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let dir = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        for n in 2...999 {
            let candidate = dir.appendingPathComponent("\(base) (\(n))").appendingPathExtension(ext)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
        }
        return dir.appendingPathComponent("\(base) (\(UUID().uuidString.prefix(6)))").appendingPathExtension(ext)
    }
}
