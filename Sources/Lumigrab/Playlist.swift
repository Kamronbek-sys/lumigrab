import Foundation

/// Which videos of an analysed playlist or channel to download.
/// Everything is ticked except the videos that are already saved; the user's own ticks win over that.
struct PlaylistChoice: Equatable {
    var count = 0
    /// Positions of the videos already saved in the chosen quality.
    var downloaded: Set<Int> = []
    var skipDownloaded = true
    private var off: Set<Int> = []
    private var on: Set<Int> = []

    init(count: Int = 0, skipDownloaded: Bool = true) {
        self.count = count
        self.skipDownloaded = skipDownloaded
    }

    func contains(_ position: Int) -> Bool {
        if on.contains(position) { return true }
        return !off.contains(position) && !(skipDownloaded && downloaded.contains(position))
    }

    mutating func set(_ positions: some Sequence<Int>, to value: Bool) {
        for p in positions {
            if value {
                off.remove(p)
                if downloaded.contains(p) { on.insert(p) }
            } else {
                on.remove(p)
                off.insert(p)
            }
        }
    }

    var chosen: [Int] { (0..<count).filter(contains) }
    var chosenCount: Int { (0..<count).reduce(0) { $0 + (contains($1) ? 1 : 0) } }
}

/// The part of a playlist the user picked. It is handed to the engine as a ready list, so a video
/// stays the same one even if the channel gets new videos before the download runs or continues.
struct PlaylistPick: Codable, Hashable {
    let json: String
    let count: Int

    /// `analysis` is the engine's own description of the playlist; `chosen` are positions in `VideoInfo.entries`.
    init?(analysis: Data, chosen: Set<Int>) {
        guard !chosen.isEmpty, let root = try? JSONSerialization.jsonObject(with: analysis) as? [String: Any] else { return nil }
        var position = 0
        var kept = 0
        guard let list = Self.keep(root, chosen, &position, &kept), kept == chosen.count,
              let data = try? JSONSerialization.data(withJSONObject: list, options: .withoutEscapingSlashes) else { return nil }
        json = String(decoding: data, as: UTF8.self)
        count = kept
    }

    /// Videos that weren't picked become null: the engine skips them and the others keep their numbers.
    private static func keep(_ list: [String: Any], _ chosen: Set<Int>, _ position: inout Int, _ kept: inout Int) -> [String: Any]? {
        var out = slim(list)
        // Without its own address the list can't be fetched again as a whole by mistake.
        out["webpage_url"] = nil
        out["original_url"] = nil
        out["requested_entries"] = nil
        var entries: [Any] = []
        var any = false
        for raw in (list["entries"] as? [Any]) ?? [] {
            guard let e = raw as? [String: Any] else { entries.append(NSNull()); continue }
            if e["entries"] is [Any] {
                let nested = keep(e, chosen, &position, &kept)
                entries.append(nested ?? NSNull())
                any = any || nested != nil
            } else {
                let picked = chosen.contains(position)
                entries.append(picked ? slim(e) : NSNull())
                if picked { kept += 1; any = true }
                position += 1
            }
        }
        out["entries"] = entries
        return any ? out : nil
    }

    private static func slim(_ d: [String: Any]) -> [String: Any] {
        d.filter { !($0.value is NSNull) && !["thumbnails", "description", "entries"].contains($0.key) }
    }
}
