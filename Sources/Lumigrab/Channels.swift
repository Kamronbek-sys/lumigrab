import Foundation
import Observation

/// A channel the user follows, with its latest videos as they were at the last look.
struct Channel: Codable, Identifiable, Hashable {
    var link: String
    var name: String
    var picture: URL?
    var followers: Int?
    /// New videos are downloaded by themselves.
    var auto = false
    /// Newest first.
    var videos: [FoundVideo] = []
    /// Videos that were there when the user last opened the channel.
    var seen: Set<String> = []
    /// Videos that must not be downloaded by themselves (any more).
    var handled: Set<String> = []
    var checked: Date?

    var id: String { link }
    var fresh: [FoundVideo] { videos.filter { !seen.contains($0.key) } }
}

/// The videos of all followed channels as one list, newest first. It ends where one of the channels isn't known any further:
/// what stands here stays in its place when older videos come.
struct News {
    /// What is known of one channel, newest first, and with which page each of them came.
    struct Run {
        let link: String
        let videos: [FoundVideo]
        var turns: [Int] = []
        /// The site itself has put them in order, whatever the dates look like.
        var certain = false
        /// There are older ones that nobody has asked for yet.
        var goesOn = false
    }

    private(set) var videos: [FoundVideo] = []
    /// The channels whose older videos belong right behind the last one here, the nearest first.
    private(set) var next: [String] = []

    /// So many more are wanted at once.
    static let step = 12

    init(_ runs: [Run]) {
        var all: [(video: FoundVideo, date: Date, turn: Int, place: Int)] = []
        var ends: [(link: String, date: Date)] = []
        for run in runs {
            let dates = run.videos.compactMap(\.date)
            // Somebody's own list may stand in any order; then only the dates count, and nobody knows what is behind it.
            let inOrder = run.certain || zip(dates, dates.dropFirst()).allSatisfy { $1 <= $0.addingTimeInterval(45 * 86400) }
            var date = dates.first ?? (run.certain ? .distantFuture : .distantPast)
            for (n, v) in run.videos.enumerated() where !v.upcoming {
                // Sites tell dates roughly ("3 months ago"), but the order of a channel is certain.
                date = inOrder ? min(date, v.date ?? date) : v.date ?? .distantPast
                all.append((v, date, run.turns.indices.contains(n) ? run.turns[n] : 0, n))
            }
            if run.goesOn, inOrder { ends.append((run.link, date)) }
        }
        all.sort { a, b in a.date != b.date ? a.date > b.date : a.turn != b.turn ? a.turn < b.turn : a.place < b.place }
        // A channel may be followed here and have a place in the account's list too.
        var there: Set<String> = []
        all.removeAll { !there.insert($0.video.key).inserted }
        ends.sort { $0.date > $1.date }
        func known(to end: Date) -> Int { all.firstIndex { $0.date < end } ?? all.count }
        videos = all.prefix(ends.first.map { known(to: $0.date) } ?? all.count).map(\.video)
        // Several at once, if one alone wouldn't bring enough.
        for e in ends.prefix(3) where next.isEmpty || known(to: e.date) < videos.count + Self.step { next.append(e.link) }
    }
}

/// The followed channels, kept in one file of the app.
@MainActor @Observable
final class ChannelStore {
    private(set) var all: [Channel] = []
    /// Being looked at right now.
    var busy: Set<String> = []
    @ObservationIgnored private let file: URL?
    static let kept = 30

    init(file: URL?) {
        self.file = file
        if let file, let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([Channel].self, from: data) { all = saved }
    }

    subscript(link: String?) -> Channel? { link.flatMap { l in all.first { Self.same($0.link, l) } } }

    /// "/channel/UC…", with or without "/videos" and "www." behind it.
    static func same(_ a: String, _ b: String) -> Bool { a == b || plain(a) == plain(b) }

    private static func plain(_ link: String) -> String {
        var s = Finder.videosPage(link)
        for p in ["https://", "http://", "www."] where s.hasPrefix(p) { s = String(s.dropFirst(p.count)) }
        return s.hasSuffix("/") ? String(s.dropLast()) : s
    }

    /// What is there on the first day isn't news.
    func follow(_ channel: Channel) {
        guard self[channel.link] == nil else { return }
        var c = channel
        c.seen = Set(c.videos.map(\.key))
        c.handled = c.seen
        c.checked = c.videos.isEmpty ? nil : Date()
        all.append(c)
        save()
    }

    func unfollow(_ link: String) {
        all.removeAll { Self.same($0.link, link) }
        save()
    }

    /// From now on: what the channel already has stays where it is.
    func setAuto(_ link: String, _ on: Bool) {
        change(link) {
            $0.auto = on
            if on { $0.handled.formUnion($0.videos.map(\.key)) }
        }
    }

    func opened(_ link: String) { change(link) { $0.seen.formUnion($0.videos.map(\.key)) } }

    /// Takes over what the channel has now; the videos to download by themselves come back.
    @discardableResult
    func update(_ link: String, with look: Channel) -> [FoundVideo] {
        var wanted: [FoundVideo] = []
        change(link) { c in
            let first = c.checked == nil
            c.checked = Date()
            if let p = look.picture { c.picture = p }
            if let n = look.followers { c.followers = n }
            guard !look.videos.isEmpty else { return }
            c.videos = Array(look.videos.prefix(Self.kept))
            let keys = Set(c.videos.map(\.key))
            if first { c.seen = keys; c.handled = keys }
            // Whatever has left the list will not come back; without this the sets would grow for ever.
            c.seen.formIntersection(keys)
            let out = c.videos.filter { !$0.upcoming }
            if c.auto { wanted = out.filter { !c.handled.contains($0.key) } }
            // A video that is only announced is taken once it is out.
            c.handled = c.handled.intersection(keys).union(out.map(\.key))
        }
        return wanted
    }

    private func change(_ link: String, _ edit: (inout Channel) -> Void) {
        guard let i = all.firstIndex(where: { Self.same($0.link, link) }) else { return }
        var c = all[i]
        edit(&c)
        guard c != all[i] else { return }
        all[i] = c
        save()
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(all) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
