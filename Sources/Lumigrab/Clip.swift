import Foundation

/// A part of a video, in seconds from its beginning.
struct ClipRange: Codable, Equatable {
    var start: Double
    var end: Double

    var length: Double { max(end - start, 0) }
    /// "12:30 – 13:10"
    var title: String { ClipTime.text(start) + " – " + ClipTime.text(end) }
    /// The same for a file name, where a colon isn't welcome: "12.30-13.10".
    var fileLabel: String { title.replacingOccurrences(of: ":", with: ".").replacingOccurrences(of: " – ", with: "-") }

    /// The range moved inside a video that long; nil when that is the whole video.
    func inside(_ total: Double) -> ClipRange? {
        let last = total.rounded(.down)
        guard last > 1 else { return nil }
        var r = self
        r.start = min(max(r.start, 0), last - 1)
        // A start behind the end: from there to the end of the video.
        r.end = r.end <= r.start ? last : min(r.end, last)
        return r.start <= 0 && r.end >= last ? nil : r
    }
}

enum ClipTime {
    static func text(_ s: Double) -> String { Fmt.duration(s) ?? "0:00" }

    /// "1:02:03", "12:30", "12.30" or "90" (seconds) → seconds.
    static func parse(_ raw: String) -> Double? {
        let parts = raw.trimmed.split(omittingEmptySubsequences: false) { ":., ".contains($0) }.map(String.init)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for (i, p) in parts.enumerated() {
            guard (1...6).contains(p.count), p.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Double(p), i == 0 || n < 60 else { return nil }
            total = total * 60 + n
        }
        return total
    }
}

/// A named part that the video's author has marked.
struct Chapter: Identifiable, Hashable {
    let id: Int
    let title: String
    let start: Double
    let end: Double

    static func list(_ raw: Any?) -> [Chapter] {
        ((raw as? [[String: Any]]) ?? []).enumerated().compactMap { i, c in
            guard let from = (c["start_time"] as? NSNumber)?.doubleValue, let to = (c["end_time"] as? NSNumber)?.doubleValue, to > from else { return nil }
            return Chapter(id: i, title: (c["title"] as? String) ?? "\(i + 1)", start: from, end: to)
        }
    }
}

/// Where a stream of the video can be read from.
struct StreamLink {
    let url: String
    let headers: [String: String]

    /// The format with this id in a saved analysis.
    init?(analysis: Data, format: String) {
        guard let root = try? JSONSerialization.jsonObject(with: analysis) as? [String: Any],
              let f = (root["formats"] as? [[String: Any]])?.first(where: { $0["format_id"] as? String == format }),
              let link = f["url"] as? String, link.hasPrefix("http") else { return nil }
        url = link
        headers = (f["http_headers"] as? [String: String]) ?? [:]
    }

    /// A video can only be cut without re-encoding at a frame that is complete in itself, and there is one every
    /// few seconds. Starting the sound at that very frame too keeps both together; otherwise the part would begin
    /// with a picture and no sound. nil = couldn't be found out.
    func cleanStart(before time: Double, ffprobe: URL) async -> Double? {
        var args = ["-v", "error", "-rw_timeout", "8000000"]
        let lines = headers.filter { !$0.key.contains("\n") && !$0.value.contains("\n") }.map { "\($0.key): \($0.value)\r\n" }
        if !lines.isEmpty { args += ["-headers", lines.sorted().joined()] }
        args += ["-select_streams", "v:0", "-read_intervals", String(format: "%.3f%%+#1", time),
                 "-show_entries", "packet=pts_time", "-of", "csv=p=0", url]
        guard let r = try? await ProcessRunner.run(ffprobe, args, environment: ToolLocator.environment), r.status == 0,
              let found = r.stdoutString.split(whereSeparator: { ",\n\r".contains($0) }).first.flatMap({ Double($0) }),
              found >= 0, found <= time + 0.01, found > time - 60 else { return nil }
        return found
    }
}

/// What ffmpeg says while it saves a part: the engine leaves that work to it.
struct ClipProgress {
    let seconds: Double
    let bytes: Double?

    init?(_ line: String) {
        guard line.contains("time="), line.contains("bitrate="),
              let r = line.range(of: "time=\\d+:\\d\\d:\\d\\d(\\.\\d+)?", options: .regularExpression) else { return nil }
        let p = line[r].dropFirst(5).split(separator: ":").compactMap { Double($0) }
        guard p.count == 3 else { return nil }
        seconds = p[0] * 3600 + p[1] * 60 + p[2]
        bytes = line.range(of: "size=\\s*\\d+", options: .regularExpression)
            .flatMap { Double(line[$0].drop { !$0.isNumber }) }.map { $0 * 1024 }
    }
}
