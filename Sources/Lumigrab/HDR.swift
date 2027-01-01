import AppKit
import Foundation

/// Basic stream facts read with ffprobe.
struct MediaProbe {
    var width = 0
    var height = 0
    var fps = 30.0
    var transfer = ""
    var primaries = ""
    var codec = ""
    var duration = 0.0

    var isHDR: Bool { transfer == "smpte2084" || transfer == "arib-std-b67" }

    static func probe(_ file: URL, ffprobe: URL) async -> MediaProbe? {
        let args = ["-v", "error", "-select_streams", "V:0",
                    "-show_entries", "stream=codec_name,width,height,avg_frame_rate,r_frame_rate,color_transfer,color_primaries:format=duration",
                    "-of", "json", file.path]
        guard let r = try? await ProcessRunner.run(ffprobe, args, environment: ToolLocator.environment), r.status == 0,
              let obj = try? JSONSerialization.jsonObject(with: r.stdout) as? [String: Any] else { return nil }
        var p = MediaProbe()
        if let s = (obj["streams"] as? [[String: Any]])?.first {
            p.width = (s["width"] as? Int) ?? 0
            p.height = (s["height"] as? Int) ?? 0
            p.transfer = (s["color_transfer"] as? String) ?? ""
            p.primaries = (s["color_primaries"] as? String) ?? ""
            p.codec = (s["codec_name"] as? String) ?? ""
            for key in ["avg_frame_rate", "r_frame_rate"] {
                if let fr = s[key] as? String {
                    let parts = fr.split(separator: "/").compactMap { Double($0) }
                    if parts.count == 2, parts[1] > 0, parts[0] > 0 { p.fps = parts[0] / parts[1]; break }
                }
            }
        }
        if let f = obj["format"] as? [String: Any], let d = f["duration"] as? String { p.duration = Double(d) ?? 0 }
        return p
    }
}

/// ffmpeg recipes for making YouTube HDR (VP9.2 / AV1 PQ or HLG) usable everywhere.
enum HDRConverter {
    static func outputURL(for file: URL, mode: HDRConversion) -> URL {
        let base = file.deletingPathExtension().lastPathComponent
        let suffix = mode == .appleHDR ? " (Apple HDR)" : " (SDR)"
        return FileNames.unique(file.deletingLastPathComponent().appendingPathComponent(base + suffix).appendingPathExtension("mp4"))
    }

    /// Target bitrate from pixel rate; VideoToolbox needs more bits than AV1/VP9.
    static func bitrate(_ p: MediaProbe, bitsPerPixel: Double) -> String {
        let pixels = Double(max(p.width, 1) * max(p.height, 1))
        let bps = pixels * max(min(p.fps, 120), 24) * bitsPerPixel
        let kbps = min(max(bps / 1000, 400), 120_000)
        return "\(Int(kbps.rounded()))k"
    }

    static func arguments(input: URL, output: URL, probe p: MediaProbe, mode: HDRConversion, tools: Tools) -> [String] {
        var a = ["-hide_banner", "-nostdin", "-y", "-i", input.path,
                 "-map", "0:V:0", "-map", "0:a?", "-map", "0:s?", "-c:s", "mov_text",
                 "-map_metadata", "0", "-map_chapters", "0"]
        switch mode {
        case .appleHDR:
            a += ["-c:v", "hevc_videotoolbox", "-profile:v", "main10", "-pix_fmt", "p010le",
                  "-b:v", bitrate(p, bitsPerPixel: 0.09), "-tag:v", "hvc1",
                  "-color_primaries", "bt2020", "-color_trc", p.transfer, "-colorspace", "bt2020nc", "-color_range", "tv",
                  "-c:a", "aac", "-b:a", "256k"]
        case .toneMapSDR:
            let tin = p.transfer == "arib-std-b67" ? "arib-std-b67" : "smpte2084"
            let vf = "zscale=tin=\(tin):min=bt2020nc:pin=bt2020:rin=tv:t=linear:npl=100,format=gbrpf32le,"
                + "zscale=p=bt709,tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p"
            a += ["-vf", vf,
                  "-c:v", "h264_videotoolbox", "-profile:v", "high", "-b:v", bitrate(p, bitsPerPixel: 0.1),
                  "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
                  "-c:a", "aac", "-b:a", "192k"]
        case .none:
            break
        }
        a += tools.chapterClock + ["-movflags", "+faststart", "-progress", "pipe:1", "-nostats", output.path]
        return a
    }
}

enum Display {
    /// True when any connected screen can show extended dynamic range (HDR).
    static var supportsHDR: Bool {
        NSScreen.screens.contains { $0.maximumPotentialExtendedDynamicRangeColorComponentValue > 1.0 }
    }
}
