import Foundation
import Observation

/// A file the app has saved.
struct SavedFile: Identifiable, Hashable {
    var path: String
    /// Finds the video on its site and in the history.
    var key: String?
    var title: String
    /// "2160p60 HDR10 VP9" from the file's name.
    var quality: String?
    var size: Int64
    var date: Date
    var isMusic: Bool
    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }

    var cover: URL? {
        guard let key, key.hasPrefix("youtube ") else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(key.dropFirst(8))/hq720.jpg")
    }
    /// The page of the video.
    var link: String? { key.flatMap { $0.hasPrefix("youtube ") ? "https://www.youtube.com/watch?v=" + $0.dropFirst(8) : nil } }

    private static let sound: Set<String> = ["mp3", "m4a", "aac", "opus", "ogg", "flac", "alac", "wav", "aiff", "aif", "ac3", "eac3", "wma", "m4r", "mka", "oga"]

    init?(path: String, key: String?) {
        guard let a = try? FileManager.default.attributesOfItem(atPath: path), a[.type] as? FileAttributeType == .typeRegular else { return nil }
        self.path = path
        self.key = key ?? DownloadHistory.youtubeKey(fileName: (path as NSString).lastPathComponent)
        size = (a[.size] as? NSNumber)?.int64Value ?? 0
        date = (a[.creationDate] as? Date) ?? (a[.modificationDate] as? Date) ?? .distantPast
        isMusic = Self.sound.contains((path as NSString).pathExtension.lowercased())
        (title, quality) = Self.read((path as NSString).lastPathComponent)
    }

    /// "Title [dQw4w9WgXcQ] [1080p H.264].mp4" → the title and the quality. A playlist's number in front stays out too.
    static func read(_ name: String) -> (title: String, quality: String?) {
        var s = (name as NSString).deletingPathExtension
        var quality: String?
        // The parts in brackets that the app adds begin with the video's id; a title may have brackets of its own.
        let tail = "(?: \\[[^\\[\\]]+\\]| \\([^()]+\\))*$"
        if let r = s.range(of: " \\[[A-Za-z0-9_-]{11}\\]" + tail, options: .regularExpression)
            ?? s.range(of: " \\[[^\\[\\] ]+\\]" + tail, options: .regularExpression) {
            var inside: [String] = [], converted: String?
            var rest = s[r]
            while let part = rest.range(of: "\\[[^\\[\\]]+\\]|\\([^()]+\\)", options: .regularExpression) {
                let word = String(rest[part].dropFirst().dropLast())
                if rest[part].hasPrefix("[") { inside.append(word) } else if converted == nil, Int(word) == nil { converted = word }
                rest = rest[part.upperBound...]
            }
            quality = converted ?? (inside.count > 1 ? inside.dropFirst().joined(separator: ", ") : nil)
            s = String(s[..<r.lowerBound])
        }
        if let r = s.range(of: "^\\d{3,} - ", options: .regularExpression) { s.removeSubrange(r) }
        return (s.isEmpty ? name : s, quality)
    }
}

/// Everything the app has saved that is still there, newest first.
@MainActor @Observable
final class Library {
    private(set) var files: [SavedFile] = []
    /// The newest file of each video.
    private(set) var newest: [String: SavedFile] = [:]
    private(set) var ready = false
    @ObservationIgnored private var run = 0

    var total: Int64 { files.reduce(0) { $0 + $1.size } }

    /// Reading a thousand files takes a moment, so not on the main thread.
    func reload(_ list: [(path: String, key: String?)]) {
        run += 1
        let mine = run
        Task {
            let found = await Task.detached(priority: .userInitiated) {
                var seen: Set<String> = []
                return list.filter { seen.insert($0.path).inserted }.compactMap { SavedFile(path: $0.path, key: $0.key) }.sorted { $0.date > $1.date }
            }.value
            guard mine == run else { return }
            if found != files {
                files = found
                newest = Dictionary(found.compactMap { f in f.key.map { ($0, f) } }, uniquingKeysWith: { a, _ in a })
            }
            ready = true
        }
    }
}

/// Little pictures from the whole length of a video, as YouTube shows them over its time line.
struct FilmStrip: Equatable {
    struct Frame: Equatable { let sheet: URL; let column: Int; let row: Int; var id: String { "\(sheet.absoluteString) \(column) \(row)" } }
    let columns: Int
    let rows: Int
    /// Of one little picture, in pixels.
    let height: Int
    let frames: [Frame]

    /// `count` frames spread evenly, from the size that needs the fewest pictures but isn't a blur.
    init?(analysis: Data, count: Int, width: Int = 80) {
        guard count > 0, let root = try? JSONSerialization.jsonObject(with: analysis) as? [String: Any],
              let length = (root["duration"] as? NSNumber)?.doubleValue, length > 0 else { return nil }
        let boards = ((root["formats"] as? [[String: Any]]) ?? []).filter { ($0["format_note"] as? String) == "storyboard" || ($0["format_id"] as? String)?.hasPrefix("sb") == true }
            .sorted { (($0["width"] as? NSNumber)?.intValue ?? 0) < (($1["width"] as? NSNumber)?.intValue ?? 0) }
        guard let b = boards.first(where: { (($0["width"] as? NSNumber)?.intValue ?? 0) >= width }) ?? boards.last,
              let c = (b["columns"] as? NSNumber)?.intValue, let r = (b["rows"] as? NSNumber)?.intValue, c > 0, r > 0,
              let fps = (b["fps"] as? NSNumber)?.doubleValue, fps > 0,
              let sheets = (b["fragments"] as? [[String: Any]])?.map({ ($0["url"] as? String).flatMap(URL.init(string:)) }), !sheets.isEmpty else { return nil }
        let all = max(1, min(Int((length * fps).rounded()), sheets.count * c * r))
        columns = c
        rows = r
        height = (b["height"] as? NSNumber)?.intValue ?? 0
        frames = (0..<count).compactMap { i in
            let n = min(Int((Double(i) + 0.5) / Double(count) * Double(all)), all - 1)
            return sheets[n / (c * r)].map { Frame(sheet: $0, column: n % (c * r) % c, row: n % (c * r) / c) }
        }
        guard frames.count == count else { return nil }
    }
}
