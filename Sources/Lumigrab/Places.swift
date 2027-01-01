import AVFoundation
import Observation

/// Where each video was left, so that it goes on from there: tomorrow too, and as a file as well as from the site.
@MainActor @Observable
final class Places {
    struct Place: Codable, Equatable {
        var second: Double
        var length: Double
        var date: Date
    }
    private(set) var all: [String: Place] = [:]
    /// nil: only while the app is open.
    @ObservationIgnored private let key: String?
    private static let most = 400

    init(key: String?) {
        self.key = key
        if let key, let d = UserDefaults.standard.data(forKey: key), let old = try? JSONDecoder().decode([String: Place].self, from: d) { all = old }
    }

    /// Where to begin; a video that was seen to its end begins anew.
    func second(_ video: String) -> Double {
        guard let p = all[video], p.second < p.length - Self.tail(p.length) else { return 0 }
        return p.second
    }

    /// How much of it has been seen, for the line on its picture.
    func share(_ video: String) -> Double? {
        all[video].map { p in p.length > 0 ? p.second < p.length - Self.tail(p.length) ? p.second / p.length : 1 : 0 }
    }

    func put(_ video: String, _ second: Double, of length: Double) {
        guard length > 0 else { return }
        if second < min(10, length * 0.1) {
            // Only looked into: what was seen to its end stays seen.
            if share(video) != 1 { drop(video) }
            return
        }
        all[video] = Place(second: min(second, length), length: length, date: Date())
        if all.count > Self.most, let old = all.min(by: { $0.value.date < $1.value.date }) { all[old.key] = nil }
        save()
    }

    func drop(_ video: String) {
        guard all[video] != nil else { return }
        all[video] = nil
        save()
    }

    /// The names at the end of a video aren't worth coming back for.
    private static func tail(_ length: Double) -> Double { min(15, length * 0.1) }

    private func save() {
        if let key, let d = try? JSONEncoder().encode(all) { UserDefaults.standard.set(d, forKey: key) }
    }
}

/// Little pictures over the time line of a file on this Mac, made in the moment they are wanted.
@MainActor @Observable
final class Peeks {
    /// The last one that was made; it stays until the next one comes.
    private(set) var picture: CGImage?
    @ObservationIgnored private let maker: AVAssetImageGenerator
    @ObservationIgnored private let step: Double
    @ObservationIgnored private var made: [Int: CGImage] = [:]
    @ObservationIgnored private var wanted: Int?
    @ObservationIgnored private var job: Task<Void, Never>?

    init(_ file: URL, length: Double) {
        maker = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 320, height: 320)
        // Any complete picture nearby will do: that takes a fraction of the time.
        maker.requestedTimeToleranceBefore = CMTime(seconds: 6, preferredTimescale: 600)
        maker.requestedTimeToleranceAfter = CMTime(seconds: 2, preferredTimescale: 600)
        step = max(length / 240, 0.5)
    }

    func look(at second: Double) {
        let n = Int(second / step)
        guard n != wanted else { return }
        wanted = n
        if let ready = made[n] { picture = ready; return }
        guard job == nil else { return }
        // One at a time, and always the one the mouse is over now.
        job = Task { [weak self] in
            while let self, let n = self.wanted, self.made[n] == nil, !Task.isCancelled {
                guard let p = try? await self.maker.image(at: CMTime(seconds: (Double(n) + 0.5) * self.step, preferredTimescale: 600)).image else {
                    if self.wanted == n { break }
                    continue
                }
                self.made[n] = p
                self.picture = p
            }
            self?.job = nil
        }
    }

    func stop() {
        job?.cancel()
        maker.cancelAllCGImageGeneration()
    }
}

extension CaptionTrack {
    /// Subtitles that lie beside a file: "Name.en.srt" or "Name.srt" for "Name.mp4".
    static func beside(_ file: URL) -> [CaptionTrack] {
        let base = file.deletingPathExtension().lastPathComponent
        let all = (try? FileManager.default.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []
        return all.compactMap { f in
            let ext = f.pathExtension.lowercased(), name = f.deletingPathExtension().lastPathComponent
            guard ["srt", "vtt"].contains(ext), name.hasPrefix(base) else { return nil }
            let rest = name.dropFirst(base.count)
            guard rest.isEmpty || (rest.first == "." && rest.count > 2 && !rest.dropFirst().contains { $0 == "." || $0 == " " }) else { return nil }
            return CaptionTrack(id: "beside " + f.lastPathComponent, language: String(rest.dropFirst()), link: f, ext: ext)
        }.sorted { $0.language < $1.language }
    }
}

extension Library {
    /// What comes with this file in the player: the other videos of its playlist in their order, or the page it was opened from.
    func row(_ f: SavedFile, among shown: [SavedFile]? = nil) -> [SavedFile] {
        func folder(_ f: SavedFile) -> String { (f.path as NSString).deletingLastPathComponent }
        func name(_ f: SavedFile) -> String { (f.path as NSString).lastPathComponent }
        func numbered(_ f: SavedFile) -> Bool { name(f).range(of: "^\\d{3,} - ", options: .regularExpression) != nil }
        if numbered(f) {
            let here = folder(f)
            let all = files.filter { $0.isMusic == f.isMusic && folder($0) == here && numbered($0) }.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
            if all.count > 1, all.contains(where: { $0.path == f.path }) { return all }
        }
        let all = (shown ?? files).filter { $0.isMusic == f.isMusic }
        return all.count > 1 && all.contains { $0.path == f.path } ? all : []
    }
}
