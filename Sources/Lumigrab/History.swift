import Foundation

/// Remembers which video was saved in which quality, and where. A video counts as downloaded
/// only while its file is still there, and only for the same quality and format.
@MainActor
final class DownloadHistory {
    /// "youtube dQw4w9WgXcQ" → quality and format → file.
    private var files: [String: [String: String]] = [:]
    private let store: URL?

    init(store: URL?) {
        self.store = store
        if let store, let data = try? Data(contentsOf: store),
           let saved = try? JSONDecoder().decode([String: [String: String]].self, from: data) { files = saved }
    }

    /// The same key the engine uses for its own list of downloaded videos.
    nonisolated static func key(site: String, id: String) -> String { site.lowercased() + " " + id }

    func file(_ key: String, _ variant: String) -> String? {
        guard let path = files[key]?[variant], FileManager.default.fileExists(atPath: path) else { return nil }
        return path
    }

    /// Every file that was saved, whether it is still there or not.
    var all: [(path: String, key: String?)] { files.flatMap { key, kinds in kinds.values.map { (path: $0, key: key) } } }

    func keys(_ variant: String) -> [String] { files.keys.filter { file($0, variant) != nil } }

    func record(_ videos: [(key: String, path: String)], _ variant: String) {
        guard !videos.isEmpty else { return }
        for v in videos { files[v.key, default: [:]][variant] = v.path }
        guard let store, let data = try? JSONEncoder().encode(files) else { return }
        try? FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: store, options: .atomic)
    }

    var isNew: Bool { store.map { !FileManager.default.fileExists(atPath: $0.path) } ?? false }

    /// YouTube file names made by the app carry the video id: "Title [dQw4w9WgXcQ] [1080p H.264].mp4".
    nonisolated static func youtubeKey(fileName: String) -> String? {
        guard let r = fileName.range(of: "\\[[A-Za-z0-9_-]{11}\\](?= \\[|\\.)", options: .regularExpression) else { return nil }
        return key(site: "youtube", id: String(fileName[r].dropFirst().dropLast()))
    }
}

extension DownloadOptions {
    /// Everything that makes two downloads of one video different files.
    func variant(manualSpec: String?) -> String {
        if mode == .audioOnly {
            let lossy = !audioFormat.isLossless && audioFormat != .best
            return (["audio", audioFormat.rawValue, lossy ? audioQuality.rawValue : "-"] + part).joined(separator: "|")
        }
        var v = mode == .manual
            ? ["manual", manualSpec ?? ""]
            : [mode.rawValue, "\(quality.rawValue)", hdrMode.rawValue, codec.rawValue, fps.rawValue]
        if reencode {
            v += ["encode", outContainer.rawValue, outVideo.rawValue, outAudio.rawValue, encQuality.rawValue,
                  "\(outHeight)", hdrHandling.rawValue]
        } else {
            v += [container.rawValue, hdrConversion.rawValue]
        }
        return (v + part).joined(separator: "|")
    }

    /// Another language or only a part makes another file. Nothing for the usual case: older entries stay valid.
    private var part: [String] {
        (wantedLanguage.map { ["lang", $0] } ?? []) + (clip.map { ["part", $0.fileLabel] } ?? [])
    }

    /// Whether files are converted by the app after the engine has saved them.
    var convertsAfterDownload: Bool {
        mode == .audioOnly ? !audioFormat.engineNative : (reencode || hdrConversion != .none)
    }
}
