import AVFoundation
import Foundation

/// Runs every output format / codec combination through the real encoder and checks the result.
/// Usage: lumigrab-encodetest <sdr-video> <hdr-video> <audio-file> <work-dir>
@main
struct EncodeTest {
    struct Stream { let type: String; let codec: String; let transfer: String; let width: Int; let height: Int }

    static let videoNames: [OutVideoCodec: String] = [
        .h264: "h264", .hevc: "hevc", .av1: "av1", .vp9: "vp9", .vp8: "vp8", .vvc: "vvc",
        .proresProxy: "prores", .proresLT: "prores", .prores: "prores", .proresHQ: "prores", .prores4444: "prores",
        .dnxhr: "dnxhd", .mpeg4: "mpeg4", .mpeg2: "mpeg2video", .mjpeg: "mjpeg", .wmv2: "wmv2", .gif: "gif",
    ]
    static let audioNames: [OutAudioCodec: String] = [
        .aac: "aac", .mp3: "mp3", .opus: "opus", .vorbis: "vorbis", .flac: "flac", .alac: "alac",
        .pcm16: "pcm_s16le", .pcm24: "pcm_s24le", .ac3: "ac3", .eac3: "eac3", .wma: "wmav2",
    ]

    static func main() async {
        let a = CommandLine.arguments
        guard a.count >= 5 else { print("usage: encodetest sdr hdr audio workdir"); exit(2) }
        let sdr = URL(fileURLWithPath: a[1]), hdr = URL(fileURLWithPath: a[2]), audio = URL(fileURLWithPath: a[3])
        let work = URL(fileURLWithPath: a[4], isDirectory: true)
        let only = a.count > 5 ? a[5] : nil
        let tools = await ToolLocator.locate()
        guard let ffmpeg = tools.ffmpeg, let ffprobe = tools.ffprobe else { print("no ffmpeg"); exit(2) }
        print("zscale=\(tools.hasZscale) hevc_vt=\(tools.hasHEVCVideoToolbox)")

        var cases: [(String, URL, EncodeSettings, Bool)] = []  // name, input, settings, expect HDR output
        func s(_ c: OutContainer, _ v: OutVideoCodec, _ au: OutAudioCodec, hw: Bool = false,
               hdr: HDRHandling = .keep, h: Int = 0) -> EncodeSettings {
            EncodeSettings(container: c, video: v, audio: au, quality: .medium, height: h, hardware: hw, hdr: hdr)
        }
        for c in OutContainer.allCases {
            for v in c.videoCodecs { cases.append(("\(c.rawValue)-\(v.rawValue)", sdr, s(c, v, c.audioCodecs[0]), false)) }
            for au in c.audioCodecs.dropFirst() {
                cases.append(("\(c.rawValue)-\(c.videoCodecs[0].rawValue)-\(au.rawValue)", sdr, s(c, c.videoCodecs[0], au), false))
            }
        }
        cases += [
            ("hw-mp4-h264", sdr, s(.mp4, .h264, .aac, hw: true), false),
            ("hw-mp4-hevc", sdr, s(.mp4, .hevc, .aac, hw: true), false),
            ("hdr-mp4-hevc-keep", hdr, s(.mp4, .hevc, .aac), true),
            ("hdr-mp4-hevc-hw-keep", hdr, s(.mp4, .hevc, .aac, hw: true), true),
            ("hdr-mov-hevc-hw-keep", hdr, s(.mov, .hevc, .aac, hw: true), true),
            ("hdr-mp4-av1-keep", hdr, s(.mp4, .av1, .aac), true),
            ("hdr-webm-vp9-sdr", hdr, s(.webm, .vp9, .opus), false),
            ("hdr-mov-dnxhr-sdr", hdr, s(.mov, .dnxhr, .pcm16), false),
            ("hdr-mkv-vvc-keep", hdr, s(.mkv, .vvc, .aac), true),
            ("hdr-mov-prores-keep", hdr, s(.mov, .proresHQ, .pcm24), true),
            ("hdr-mp4-h264-tonemap", hdr, s(.mp4, .h264, .aac), false),
            ("hdr-mp4-hevc-sdr", hdr, s(.mp4, .hevc, .aac, hdr: .sdr), false),
            ("hdr-mp4-hevc-240p", hdr, s(.mp4, .hevc, .aac, h: 240), true),
            ("hdr-gif", hdr, s(.gif, .gif, .none), false),
        ]
        if let only { cases = cases.filter { $0.0.contains(only) } }

        var failed: [String] = []
        for (name, input, st, expectHDR) in cases {
            let dir = work.appendingPathComponent(name, isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let src = dir.appendingPathComponent(input.lastPathComponent)
            try? FileManager.default.createSymbolicLink(at: src, withDestinationURL: input)
            guard let probe = await MediaProbe.probe(src, ffprobe: ffprobe) else { failed.append("\(name): probe"); continue }
            let plan = Encoder.videoPlan(input: src, probe: probe, s: st, tools: tools)
            let t0 = Date()
            let r = try? await ProcessRunner.run(ffmpeg, plan.args, environment: ToolLocator.environment)
            let secs = String(format: "%.1fs", Date().timeIntervalSince(t0))
            guard let r, r.status == 0 else {
                let lines = r?.stderr.split(separator: "\n") ?? []
                let errs = lines.filter { $0.localizedCaseInsensitiveContains("error") || $0.contains("Invalid") || $0.contains("not supported") }
                let err = (errs.isEmpty ? Array(lines.suffix(3)) : Array(errs.prefix(4))).joined(separator: " | ")
                if ProcessInfo.processInfo.environment["VERBOSE"] != nil { print("   args: " + plan.args.joined(separator: " ")) }
                print("✗ \(name) [\(secs)] ffmpeg: \(err)")
                failed.append(name)
                continue
            }
            let streams = await probeStreams(plan.output, ffprobe: ffprobe)
            var problems: [String] = []
            let v = streams.first { $0.type == "video" }
            if v?.codec != videoNames[st.video] { problems.append("video=\(v?.codec ?? "none")") }
            let au = streams.first { $0.type == "audio" }
            switch st.audio {
            case .none: if au != nil { problems.append("unexpected audio") }
            case .copy: if au == nil { problems.append("audio missing") }
            default: if au?.codec != audioNames[st.audio] { problems.append("audio=\(au?.codec ?? "none")") }
            }
            let isHDR = v?.transfer == "smpte2084" || v?.transfer == "arib-std-b67"
            if input == hdr && isHDR != expectHDR { problems.append("hdr=\(isHDR) transfer=\(v?.transfer ?? "")") }
            if st.height > 0, let v, min(v.width, v.height) != st.height { problems.append("size=\(v.width)x\(v.height)") }
            var avNote = ""
            if st.container.isISOBMFF, [.h264, .hevc].contains(st.video) || st.video.isProRes {
                let asset = AVURLAsset(url: plan.output)
                let playable = (try? await asset.load(.isPlayable)) ?? false
                avNote = playable ? " AV✓" : " AV✗"
                if !playable { problems.append("AVFoundation can't play") }
                if st.container.supportsChapters {
                    let n = await chapters(asset)
                    if n != 2 { problems.append("chapters=\(n)") }
                }
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: plan.output.path)[.size] as? Int) ?? 0
            if problems.isEmpty {
                print("✓ \(name) [\(secs), \(size / 1024) KB]\(avNote)\(plan.toneMapped ? " tonemapped" : "")")
            } else {
                print("✗ \(name) [\(secs)] " + problems.joined(separator: ", "))
                failed.append(name)
            }
        }

        // HDR for Apple's screens and for ordinary ones, as right after a download.
        for (name, mode) in [("convert-apple-hdr", HDRConversion.appleHDR), ("convert-sdr", .toneMapSDR)] {
            if let only, !name.contains(only) { continue }
            let dir = work.appendingPathComponent(name, isDirectory: true), out = dir.appendingPathComponent("out.mp4")
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            guard let probe = await MediaProbe.probe(hdr, ffprobe: ffprobe) else { failed.append("\(name): probe"); continue }
            let r = try? await ProcessRunner.run(ffmpeg, HDRConverter.arguments(input: hdr, output: out, probe: probe, mode: mode, tools: tools), environment: ToolLocator.environment)
            let streams = await probeStreams(out, ffprobe: ffprobe), v = streams.first { $0.type == "video" }, n = await chapters(AVURLAsset(url: out))
            let ok = r?.status == 0 && v?.transfer == (mode == .appleHDR ? "smpte2084" : "bt709") && streams.contains { $0.type == "audio" } && streams.contains { $0.type == "subtitle" } && n == 2
            print("\(ok ? "✓" : "✗") \(name) (\(v?.codec ?? "none"), \(v?.transfer ?? "-"), chapters \(n))\(r?.status == 0 ? "" : " " + String((r?.stderr ?? "").suffix(300)))")
            if !ok { failed.append(name) }
        }

        // Audio formats produced after download.
        for f in AudioFormat.allCases where !f.engineNative {
            if let only, !"audio-\(f.rawValue)".contains(only) { continue }
            let dir = work.appendingPathComponent("audio-\(f.rawValue)", isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let src = dir.appendingPathComponent(audio.lastPathComponent)
            try? FileManager.default.copyItem(at: audio, to: src)
            guard let plan = Encoder.audioPlan(input: src, format: f, quality: .k192) else {
                print("✗ audio-\(f.rawValue): no plan"); failed.append("audio-\(f.rawValue)"); continue
            }
            let r = try? await ProcessRunner.run(ffmpeg, plan.args, environment: ToolLocator.environment)
            let streams = await probeStreams(plan.output, ffprobe: ffprobe)
            let codec = streams.first { $0.type == "audio" }?.codec ?? "none"
            let ok = r?.status == 0 && codec != "none" && plan.output.pathExtension == f.rawValue
            print("\(ok ? "✓" : "✗") audio-\(f.rawValue) → \(plan.output.lastPathComponent) (\(codec))")
            if !ok { failed.append("audio-\(f.rawValue)") }
        }

        print("\n\(failed.isEmpty ? "ALL OK" : "FAILED: \(failed.joined(separator: ", "))")")
        exit(failed.isEmpty ? 0 : 1)
    }

    /// Chapters as the players of the Mac see them; ffprobe finds them in another place as well.
    static func chapters(_ asset: AVURLAsset) async -> Int {
        guard let there = try? await asset.load(.availableChapterLocales), let l = there.first else { return 0 }
        return (try? await asset.loadChapterMetadataGroups(withTitleLocale: l, containingItemsWithCommonKeys: []))?.count ?? 0
    }

    static func probeStreams(_ file: URL, ffprobe: URL) async -> [Stream] {
        let args = ["-v", "error", "-show_entries", "stream=codec_type,codec_name,color_transfer,width,height",
                    "-of", "json", file.path]
        guard let r = try? await ProcessRunner.run(ffprobe, args, environment: ToolLocator.environment),
              let obj = try? JSONSerialization.jsonObject(with: r.stdout) as? [String: Any],
              let list = obj["streams"] as? [[String: Any]] else { return [] }
        return list.map {
            Stream(type: $0["codec_type"] as? String ?? "", codec: $0["codec_name"] as? String ?? "",
                   transfer: $0["color_transfer"] as? String ?? "",
                   width: $0["width"] as? Int ?? 0, height: $0["height"] as? Int ?? 0)
        }
    }
}
