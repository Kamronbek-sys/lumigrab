import Foundation

/// macOS can't open MKV and WebM, though it can show most of what is in them. For watching, the same picture
/// and sound are put into an MP4 of their own: nothing is encoded anew, and the file goes away with the player.
enum Repack {
    static let boxes: Set<String> = ["mkv", "webm", "mka", "opus", "ogg", "oga"]
    static func needed(_ f: URL) -> Bool { boxes.contains(f.pathExtension.lowercased()) }

    enum Trouble: Error { case cant, noRoom }

    struct Stream { let index: Int; let kind: String; let codec: String; let cover: Bool }

    static func streams(_ json: Data) -> [Stream] {
        let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any]
        return ((root?["streams"] as? [[String: Any]]) ?? []).compactMap { s in
            guard let i = (s["index"] as? NSNumber)?.intValue, let kind = s["codec_type"] as? String else { return nil }
            let cover = ((s["disposition"] as? [String: Any])?["attached_pic"] as? NSNumber)?.intValue == 1
            return Stream(index: i, kind: kind, codec: (s["codec_name"] as? String) ?? "", cover: cover)
        }
    }

    /// What ffmpeg has to do; nil when this Mac can't show the picture anyway.
    static func args(_ all: [Stream], from: String, to: String, clock: [String] = [], canPlay: (String) -> Bool = StreamList.canPlay) -> [String]? {
        let picture = all.first { $0.kind == "video" && !$0.cover }, sounds = all.filter { $0.kind == "audio" }
        guard picture != nil || !sounds.isEmpty else { return nil }
        var maps: [String] = [], how: [String] = []
        if let p = picture {
            let known = ["h264": "avc1", "hevc": "hvc1", "av1": "av01", "vp9": "vp09"]
            guard let name = known[p.codec], canPlay(name) else { return nil }
            maps += ["-map", "0:\(p.index)"]
            how += ["-c:v", "copy"] + (p.codec == "hevc" ? ["-tag:v", "hvc1"] : [])
        }
        for (n, s) in sounds.enumerated() {
            maps += ["-map", "0:\(s.index)"]
            // Vorbis and the like aren't for macOS: only then the sound is encoded.
            how += ["aac", "mp3", "alac", "ac3", "eac3", "opus", "flac"].contains(s.codec) ? ["-c:a:\(n)", "copy"] : ["-c:a:\(n)", "aac", "-b:a:\(n)", "256k"]
        }
        for s in all where s.kind == "subtitle" && ["subrip", "srt", "ass", "ssa", "webvtt", "mov_text", "text"].contains(s.codec) { maps += ["-map", "0:\(s.index)"] }
        return ["-v", "error", "-nostdin", "-y", "-i", from] + maps + how + ["-c:s", "mov_text", "-strict", "-2"] + clock + [to]
    }

    /// The app's own folder for such files.
    static var folder: URL { Traces.file("Watch") }
    static func clean() { try? FileManager.default.removeItem(at: folder) }

    static func run(_ file: URL, tools: Tools) async throws -> URL {
        guard let ffmpeg = tools.ffmpeg, let ffprobe = tools.ffprobe else { throw Trouble.cant }
        let seen = try await ProcessRunner.run(ffprobe, ["-v", "error", "-of", "json", "-show_entries", "stream=index,codec_type,codec_name:stream_disposition=attached_pic", file.path])
        let to = folder.appending(path: UUID().uuidString + ".mp4")
        guard let args = args(streams(seen.stdout), from: file.path, to: to.path, clock: tools.chapterClock) else { throw Trouble.cant }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)??.int64Value ?? 0
        let free = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
        // Some room has to stay for the Mac itself.
        guard free > size + size / 10 + 1_000_000_000 else { throw Trouble.noRoom }
        do {
            let r = try await ProcessRunner.run(ffmpeg, args)
            try Task.checkCancellation()
            guard r.status == 0 else { throw Trouble.cant }
            return to
        } catch {
            try? FileManager.default.removeItem(at: to)
            throw error
        }
    }
}
