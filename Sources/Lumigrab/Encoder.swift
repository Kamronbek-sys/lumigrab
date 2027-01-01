import Foundation

// MARK: - Output choices for re-encoding

enum OutContainer: String, Codable, CaseIterable, Identifiable {
    case mp4, mkv, mov, webm, avi, m4v, ts, flv, threeGP = "3gp", wmv, gif
    var id: String { rawValue }
    var ext: String { rawValue }

    var title: String {
        switch self {
        case .mp4: "MP4"
        case .mkv: "MKV (Matroska)"
        case .mov: "MOV (QuickTime)"
        case .webm: "WebM"
        case .avi: "AVI"
        case .m4v: "M4V (Apple)"
        case .ts: "TS (MPEG-TS)"
        case .flv: "FLV"
        case .threeGP: L("enc.3gp")
        case .wmv: "WMV (Windows Media)"
        case .gif: L("enc.gif")
        }
    }

    /// ffmpeg muxer name when the extension alone isn't enough.
    var muxer: String? {
        switch self {
        case .m4v: "mp4"
        case .wmv: "asf"
        default: nil
        }
    }

    var videoCodecs: [OutVideoCodec] {
        switch self {
        case .mp4: [.h264, .hevc, .av1, .vp9, .vvc, .mpeg4, .mpeg2]
        case .mkv: [.h264, .hevc, .av1, .vp9, .vp8, .vvc, .proresProxy, .proresLT, .prores, .proresHQ, .prores4444,
                    .dnxhr, .mpeg4, .mpeg2, .mjpeg]
        case .mov: [.h264, .hevc, .proresProxy, .proresLT, .prores, .proresHQ, .prores4444, .dnxhr, .mpeg4, .mjpeg]
        case .webm: [.vp9, .av1, .vp8]
        case .avi: [.h264, .mpeg4, .mjpeg]
        case .m4v: [.h264, .hevc]
        case .ts: [.h264, .hevc, .mpeg2]
        case .flv: [.h264]
        case .threeGP: [.h264, .mpeg4]
        case .wmv: [.wmv2]
        case .gif: [.gif]
        }
    }

    var audioCodecs: [OutAudioCodec] {
        switch self {
        case .mp4: [.aac, .mp3, .opus, .ac3, .eac3, .alac, .flac, .none]
        case .mkv: [.copy, .aac, .mp3, .opus, .vorbis, .flac, .alac, .pcm16, .pcm24, .ac3, .eac3, .wma, .none]
        case .mov: [.aac, .alac, .pcm16, .pcm24, .mp3, .ac3, .none]
        case .webm: [.opus, .vorbis, .none]
        case .avi: [.mp3, .ac3, .pcm16, .none]
        case .m4v: [.aac, .ac3, .eac3, .alac, .none]
        case .ts: [.aac, .mp3, .ac3, .eac3, .none]
        case .flv: [.aac, .mp3, .none]
        case .threeGP: [.aac, .none]
        case .wmv: [.wma, .none]
        case .gif: [.none]
        }
    }

    /// Subtitle codec to convert embedded subtitles to, or nil when the container can't hold them.
    var subtitleCodec: String? {
        switch self {
        case .mkv: "copy"
        case .mp4, .mov, .m4v: "mov_text"
        case .webm: "webvtt"
        default: nil
        }
    }

    var supportsChapters: Bool { [.mp4, .mkv, .mov, .m4v, .webm].contains(self) }
    var isISOBMFF: Bool { [.mp4, .mov, .m4v, .threeGP].contains(self) }
}

enum OutVideoCodec: String, Codable, CaseIterable, Identifiable {
    case h264, hevc, av1, vp9, vp8, vvc
    case proresProxy, proresLT, prores, proresHQ, prores4444, dnxhr
    case mpeg4, mpeg2, mjpeg, wmv2, gif
    var id: String { rawValue }

    var title: String {
        switch self {
        case .h264: "H.264 / AVC"
        case .hevc: "H.265 / HEVC"
        case .av1: "AV1"
        case .vp9: "VP9"
        case .vp8: "VP8"
        case .vvc: L("enc.vvc")
        case .proresProxy: "Apple ProRes 422 Proxy"
        case .proresLT: "Apple ProRes 422 LT"
        case .prores: "Apple ProRes 422"
        case .proresHQ: "Apple ProRes 422 HQ"
        case .prores4444: "Apple ProRes 4444"
        case .dnxhr: "Avid DNxHR HQ"
        case .mpeg4: "MPEG-4 Part 2 (Xvid)"
        case .mpeg2: "MPEG-2"
        case .mjpeg: "Motion JPEG"
        case .wmv2: "WMV 8"
        case .gif: "GIF"
        }
    }

    /// Short name used in file names and summaries.
    var short: String {
        switch self {
        case .h264: "H.264"
        case .hevc: "HEVC"
        case .av1: "AV1"
        case .vp9: "VP9"
        case .vp8: "VP8"
        case .vvc: "VVC"
        case .proresProxy: "ProRes Proxy"
        case .proresLT: "ProRes LT"
        case .prores: "ProRes 422"
        case .proresHQ: "ProRes HQ"
        case .prores4444: "ProRes 4444"
        case .dnxhr: "DNxHR"
        case .mpeg4: "MPEG-4"
        case .mpeg2: "MPEG-2"
        case .mjpeg: "MJPEG"
        case .wmv2: "WMV"
        case .gif: "GIF"
        }
    }

    var isProRes: Bool { [.proresProxy, .proresLT, .prores, .proresHQ, .prores4444].contains(self) }
    /// 10-bit HDR output. (VP9 stays 8-bit: the bundled FFmpeg's VP9 encoder has no high bit depth.)
    var supportsHDR: Bool { [.hevc, .av1, .vvc].contains(self) || isProRes }
    var hasHardware: Bool { self == .h264 || self == .hevc }
    /// ProRes and DNxHR have fixed quality per profile.
    var usesQuality: Bool { !isProRes && self != .dnxhr }
}

enum OutAudioCodec: String, Codable, CaseIterable, Identifiable {
    case copy, aac, mp3, opus, vorbis, flac, alac, pcm16, pcm24, ac3, eac3, wma, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .copy: L("aud.orig")
        case .aac: "AAC"
        case .mp3: "MP3"
        case .opus: "Opus"
        case .vorbis: "Vorbis"
        case .flac: "FLAC (\(L("af.lossless")))"
        case .alac: "ALAC (Apple, \(L("af.lossless")))"
        case .pcm16: "PCM 16-bit (\(L("af.lossless")))"
        case .pcm24: "PCM 24-bit (\(L("af.lossless")))"
        case .ac3: "AC-3 (Dolby Digital)"
        case .eac3: "E-AC-3 (Dolby Digital Plus)"
        case .wma: "WMA"
        case .none: L("enc.noAudio")
        }
    }
    var short: String {
        switch self {
        case .copy: ""
        case .none: ""
        case .pcm16, .pcm24: "PCM"
        case .ac3: "AC-3"
        case .eac3: "E-AC-3"
        default: title.components(separatedBy: " ").first ?? title
        }
    }
}

enum EncodeQuality: String, Codable, CaseIterable, Identifiable {
    case max, high, medium, small
    var id: String { rawValue }
    var title: String {
        switch self {
        case .max: L("enc.q.max")
        case .high: L("enc.q.high")
        case .medium: L("enc.q.medium")
        case .small: L("enc.q.small")
        }
    }
    /// Picks one of four values, best quality first.
    func pick<T>(_ a: T, _ b: T, _ c: T, _ d: T) -> T {
        switch self {
        case .max: a
        case .high: b
        case .medium: c
        case .small: d
        }
    }
}

enum HDRHandling: String, Codable, CaseIterable, Identifiable {
    case keep, sdr
    var id: String { rawValue }
    var title: String { self == .keep ? L("enc.hdrKeep") : L("enc.hdrSDR") }
}

/// Everything the encoder needs, taken from DownloadOptions when the download starts.
struct EncodeSettings {
    var container: OutContainer
    var video: OutVideoCodec
    var audio: OutAudioCodec
    var quality: EncodeQuality
    var height: Int          // 0 = original
    var hardware: Bool
    var hdr: HDRHandling

    var label: String {
        let a = audio.short.isEmpty ? "" : " + \(audio.short)"
        return "\(video.short)\(a) · \(container.ext.uppercased())"
    }
}

// MARK: - ffmpeg command builder

enum Encoder {
    struct Plan {
        let args: [String]
        let output: URL
        /// Source was HDR but the result is SDR.
        let toneMapped: Bool
        /// Source was HDR, the codec can't keep it and tone mapping isn't available.
        let hdrLost: Bool
    }

    static func outputURL(for input: URL, suffix: String, ext: String) -> URL {
        let base = input.deletingPathExtension().lastPathComponent
        return input.deletingLastPathComponent().appendingPathComponent("\(base) (\(suffix))").appendingPathExtension(ext)
    }

    /// Target size after optional downscaling (never upscales).
    static func targetSize(_ p: MediaProbe, height: Int) -> (w: Int, h: Int, filter: String?) {
        let w = max(p.width, 2), h = max(p.height, 2)
        let short = min(w, h)
        guard height > 0, short > height else { return (w, h, nil) }
        let scale = Double(height) / Double(short)
        let nw = Int((Double(w) * scale / 2).rounded()) * 2
        let nh = Int((Double(h) * scale / 2).rounded()) * 2
        let filter = w >= h ? "scale=-2:\(height):flags=lanczos" : "scale=\(height):-2:flags=lanczos"
        return (nw, nh, filter)
    }

    static func bitrate(w: Int, h: Int, fps: Double, bpp: Double) -> String {
        let bps = Double(w * h) * max(min(fps, 120), 24) * bpp
        let kbps = min(max(bps / 1000, 300), 200_000)
        return "\(Int(kbps.rounded()))k"
    }

    static func toneMapFilter(_ p: MediaProbe) -> String {
        let tin = p.transfer == "arib-std-b67" ? "arib-std-b67" : "smpte2084"
        return "zscale=tin=\(tin):min=bt2020nc:pin=bt2020:rin=tv:t=linear:npl=100,format=gbrpf32le,"
            + "zscale=p=bt709,tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p"
    }

    static func videoPlan(input: URL, probe p: MediaProbe, s: EncodeSettings, tools: Tools) -> Plan {
        let c = s.video
        let q = s.quality
        let keepHDR = p.isHDR && c.supportsHDR && s.hdr == .keep
        let toneMap = p.isHDR && !keepHDR && tools.hasZscale
        let hdrLost = p.isHDR && !keepHDR && !tools.hasZscale
        let output = FileNames.unique(outputURL(for: input, suffix: c.short, ext: s.container.ext))

        var a = ["-hide_banner", "-nostdin", "-y", "-i", input.path, "-map", "0:V:0"]
        if s.audio != .none { a += ["-map", "0:a:0?"] }
        // Embedded subtitles stay switchable in the converted file when the container can hold them.
        if let sub = s.container.subtitleCodec, c != .gif { a += ["-map", "0:s?", "-c:s", sub] }
        a += ["-map_metadata", "0", "-map_chapters", s.container.supportsChapters ? "0" : "-1"]

        // Filters
        var filters: [String] = []
        if toneMap { filters.append(toneMapFilter(p)) }
        let gifHeight = s.height > 0 ? s.height : 360
        let size = targetSize(p, height: c == .gif ? gifHeight : s.height)
        if let f = size.filter { filters.append(f) }
        let (w, h) = (size.w, size.h)

        // Video codec
        switch c {
        case .h264:
            if s.hardware && tools.hasH264VideoToolbox {
                a += ["-c:v", "h264_videotoolbox", "-profile:v", "high", "-pix_fmt", "yuv420p",
                      "-b:v", bitrate(w: w, h: h, fps: p.fps, bpp: q.pick(0.16, 0.10, 0.065, 0.04))]
            } else {
                a += ["-c:v", "libx264", "-preset", q == .max ? "slow" : "medium",
                      "-crf", q.pick("16", "19", "23", "28"), "-profile:v", "high", "-pix_fmt", "yuv420p"]
            }
        case .hevc:
            if s.hardware && tools.hasHEVCVideoToolbox {
                a += ["-c:v", "hevc_videotoolbox",
                      "-profile:v", keepHDR ? "main10" : "main", "-pix_fmt", keepHDR ? "p010le" : "yuv420p",
                      "-b:v", bitrate(w: w, h: h, fps: p.fps, bpp: q.pick(0.11, 0.07, 0.045, 0.028))]
            } else {
                a += ["-c:v", "libx265", "-preset", "medium", "-crf", q.pick("18", "22", "26", "31"),
                      "-pix_fmt", keepHDR ? "yuv420p10le" : "yuv420p"]
                var params = "log-level=error"
                if keepHDR {
                    let trc = p.transfer == "arib-std-b67" ? "arib-std-b67" : "smpte2084"
                    params += ":repeat-headers=1:colorprim=bt2020:transfer=\(trc):colormatrix=bt2020nc"
                    if trc == "smpte2084" { params += ":hdr10=1" }
                }
                a += ["-x265-params", params]
            }
            if s.container.isISOBMFF { a += ["-tag:v", "hvc1"] }
        case .av1:
            a += ["-c:v", "libsvtav1", "-preset", q == .max ? "6" : "8", "-crf", q.pick("22", "28", "35", "43"),
                  "-pix_fmt", keepHDR ? "yuv420p10le" : "yuv420p"]
        case .vp9:
            a += ["-c:v", "libvpx-vp9", "-crf", q.pick("20", "28", "34", "42"), "-b:v", "0", "-row-mt", "1",
                  "-deadline", "good", "-cpu-used", q == .max ? "2" : "4", "-pix_fmt", "yuv420p"]
        case .vp8:
            a += ["-c:v", "libvpx", "-crf", q.pick("6", "10", "16", "24"),
                  "-b:v", bitrate(w: w, h: h, fps: p.fps, bpp: 0.3), "-deadline", "good", "-cpu-used", "4",
                  "-pix_fmt", "yuv420p"]
        case .vvc:
            a += ["-c:v", "libvvenc", "-preset", q == .max ? "fast" : "faster", "-qp", q.pick("22", "27", "32", "37"),
                  "-pix_fmt", "yuv420p10le"]
        case .proresProxy, .proresLT, .prores, .proresHQ, .prores4444:
            let profiles: [OutVideoCodec: String] = [.proresProxy: "0", .proresLT: "1", .prores: "2", .proresHQ: "3", .prores4444: "4"]
            let profile = profiles[c] ?? "2"
            a += ["-c:v", "prores_ks", "-profile:v", profile, "-vendor", "apl0",
                  "-pix_fmt", c == .prores4444 ? "yuv444p10le" : "yuv422p10le"]
        case .dnxhr:
            // DNxHR needs at least 256×120; tiny videos are scaled up.
            if w < 256 || h < 120 {
                let f = max(256.0 / Double(w), 120.0 / Double(h))
                let nw = Int((Double(w) * f / 2).rounded(.up)) * 2, nh = Int((Double(h) * f / 2).rounded(.up)) * 2
                filters.append("scale=\(nw):\(nh):flags=lanczos")
            }
            a += ["-c:v", "dnxhd", "-profile:v", "dnxhr_hq", "-pix_fmt", "yuv422p"]
        case .mpeg4:
            a += ["-c:v", "mpeg4", "-q:v", q.pick("2", "3", "5", "8"), "-pix_fmt", "yuv420p"]
            if s.container == .avi { a += ["-vtag", "XVID"] }
        case .mpeg2:
            a += ["-c:v", "mpeg2video", "-q:v", q.pick("2", "3", "5", "8"), "-pix_fmt", "yuv420p"]
        case .mjpeg:
            a += ["-c:v", "mjpeg", "-q:v", q.pick("2", "3", "5", "8"), "-pix_fmt", "yuvj420p"]
        case .wmv2:
            a += ["-c:v", "wmv2", "-b:v", bitrate(w: w, h: h, fps: p.fps, bpp: q.pick(0.25, 0.16, 0.1, 0.06)),
                  "-pix_fmt", "yuv420p"]
        case .gif:
            let fps = q.pick("24", "20", "15", "10")
            filters.insert("fps=\(fps)", at: 0)
            filters.append("split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4")
            a += ["-c:v", "gif", "-loop", "0"]
        }
        if !filters.isEmpty { a += ["-vf", filters.joined(separator: ",")] }

        // Colour tags
        if keepHDR {
            a += ["-color_primaries", "bt2020", "-color_trc", p.transfer, "-colorspace", "bt2020nc", "-color_range", "tv"]
        } else if toneMap {
            a += ["-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709"]
        }

        a += audioArgs(s.audio, quality: q)
        if s.container.isISOBMFF { a += ["-movflags", "+faststart"] + tools.chapterClock }
        if let m = s.container.muxer { a += ["-f", m] }
        a += ["-progress", "pipe:1", "-nostats", output.path]
        return Plan(args: a, output: output, toneMapped: toneMap, hdrLost: hdrLost)
    }

    static func audioArgs(_ codec: OutAudioCodec, quality q: EncodeQuality) -> [String] {
        switch codec {
        case .none: ["-an"]
        case .copy: ["-c:a", "copy"]
        case .aac: ["-c:a", "aac", "-b:a", q.pick("320k", "256k", "192k", "128k")]
        case .mp3: ["-c:a", "libmp3lame", "-b:a", q.pick("320k", "256k", "192k", "128k")]
        case .opus: ["-c:a", "libopus", "-b:a", q.pick("256k", "192k", "128k", "96k"), "-ar", "48000"]
        case .vorbis: ["-c:a", "libvorbis", "-q:a", q.pick("9", "7", "5", "3")]
        case .flac: ["-c:a", "flac"]
        case .alac: ["-c:a", "alac"]
        case .pcm16: ["-c:a", "pcm_s16le"]
        case .pcm24: ["-c:a", "pcm_s24le"]
        case .ac3: ["-c:a", "ac3", "-b:a", q.pick("640k", "448k", "384k", "192k")]
        case .eac3: ["-c:a", "eac3", "-b:a", q.pick("768k", "640k", "448k", "256k")]
        case .wma: ["-c:a", "wmav2", "-b:a", q.pick("192k", "160k", "128k", "96k")]
        }
    }

    // MARK: Audio-only formats that the download engine can't produce by itself

    /// `native`: also the formats the engine makes itself, for a file that didn't come from it just now.
    static func audioPlan(input: URL, format: AudioFormat, quality: AudioQuality, native: Bool = false) -> Plan? {
        let q: EncodeQuality = switch quality {
        case .best, .k320: .max
        case .k256: .high
        case .k192: .medium
        case .k128: .small
        }
        let codecArgs: [String]
        var muxer: String? = nil
        switch format {
        case .aiff: codecArgs = ["-c:a", "pcm_s16be"]
        case .ac3: codecArgs = audioArgs(.ac3, quality: q)
        case .eac3: codecArgs = audioArgs(.eac3, quality: q)
        case .wma: codecArgs = audioArgs(.wma, quality: q); muxer = "asf"
        case .m4r: codecArgs = ["-c:a", "aac", "-b:a", q.pick("256k", "256k", "192k", "128k")]; muxer = "ipod"
        case .mp3 where native: codecArgs = audioArgs(.mp3, quality: q)
        case .m4a where native: codecArgs = audioArgs(.aac, quality: q); muxer = "ipod"
        case .opus where native: codecArgs = audioArgs(.opus, quality: q)
        case .flac where native: codecArgs = audioArgs(.flac, quality: q)
        case .wav where native: codecArgs = audioArgs(.pcm16, quality: q)
        default: return nil
        }
        let output = FileNames.unique(input.deletingPathExtension().appendingPathExtension(format.fileExtension))
        var a = ["-hide_banner", "-nostdin", "-y", "-i", input.path, "-map", "0:a:0", "-map_metadata", "0", "-vn"]
        a += codecArgs
        if let muxer { a += ["-f", muxer] }
        a += ["-progress", "pipe:1", "-nostats", output.path]
        return Plan(args: a, output: output, toneMapped: false, hdrLost: false)
    }
}
