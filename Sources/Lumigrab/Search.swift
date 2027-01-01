import Foundation

/// A video in a list of results: its name and picture, before it has been looked at closely.
struct FoundVideo: Identifiable, Hashable, Codable {
    var link: String
    var title: String
    var channel: String?
    var channelLink: String?
    var duration: Double?
    var cover: URL?
    /// Sites tell it roughly in their lists ("2 days ago").
    var date: Date?
    /// Finds the video in the queue: the same for every way to write its link.
    var key: String
    /// Finds it among the saved files; nil when the site gives no id in its list.
    var historyKey: String?
    /// Announced, but not out yet.
    var upcoming = false
    /// Everybody it is credited to, when there are several and the list names them.
    var people: [String]?
    /// Place in the playlist that is on the screen.
    var position: Int?

    var id: String { position.map { "\($0) " + key } ?? key }

    static func key(of link: String) -> String {
        YTDLP.youtubeID(link).map { DownloadHistory.key(site: "youtube", id: $0) } ?? link
    }

    /// One entry of the engine's list; nil for something that isn't a video.
    init?(entry e: [String: Any], channel owner: (name: String?, link: String?) = (nil, nil)) {
        guard e["entries"] == nil, let link = (e["url"] as? String) ?? (e["webpage_url"] as? String), link.hasPrefix("http") else { return nil }
        let site = (e["extractor_key"] as? String) ?? (e["ie_key"] as? String)
        if site == "YoutubeTab" || site == "YoutubePlaylist" { return nil }
        self.link = link
        title = (e["title"] as? String) ?? link
        channel = (e["channel"] as? String) ?? (e["uploader"] as? String) ?? owner.name
        channelLink = (e["channel_url"] as? String) ?? (e["uploader_url"] as? String) ?? owner.link
        duration = (e["duration"] as? NSNumber)?.doubleValue
        cover = Self.cover(e["thumbnails"])
        date = (e["timestamp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        key = Self.key(of: link)
        historyKey = site.flatMap { s in (e["id"] as? String).map { DownloadHistory.key(site: s, id: $0) } }
        upcoming = (e["live_status"] as? String) == "is_upcoming"
        people = (e["creators"] as? [String]).flatMap { $0.count > 1 ? $0 : nil }
    }

    /// A bare link, nothing else known yet.
    init(link: String) {
        self.link = link
        title = link
        key = Self.key(of: link)
        if let id = YTDLP.youtubeID(link) {
            cover = URL(string: "https://i.ytimg.com/vi/\(id)/hq720.jpg")
            historyKey = key
        }
    }

    /// The video behind a link that has been looked at.
    init(info: VideoInfo, link: String) {
        self.link = link
        title = info.title
        channel = info.uploader
        channelLink = info.channelLink
        duration = info.duration
        cover = info.thumbnail
        key = Self.key(of: link)
        historyKey = info.historyKey
        people = info.creators.count > 1 ? info.creators : nil
        date = info.uploadDate.flatMap { d in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyyMMdd"
            return f.date(from: d)
        }
    }

    /// A video of the playlist on the screen.
    init(_ e: PlaylistEntry) {
        link = e.link ?? ""
        title = e.title
        channel = e.channel
        duration = e.duration
        cover = e.cover ?? e.thumbnail
        historyKey = e.historyKey
        key = e.link.map(Self.key) ?? e.historyKey ?? "\(e.position)"
        position = e.position
    }

    /// Big enough for a card on a sharp screen, and not bigger. Addresses without "https:" are YouTube's habit.
    static func cover(_ list: Any?, width: Double = 700) -> URL? {
        let all = ((list as? [[String: Any]]) ?? []).compactMap { d -> (Double, String)? in
            (d["url"] as? String).map { ((d["width"] as? NSNumber)?.doubleValue ?? 0, $0.hasPrefix("//") ? "https:" + $0 : $0) }
        }
        let best = all.filter { $0.0 >= width }.min { $0.0 < $1.0 } ?? all.max { $0.0 < $1.0 }
        return best.flatMap { URL(string: $0.1) }
    }
}

/// Looks for videos by name, for channels, and for what is new in a channel. The engine does the asking.
enum Finder {
    /// What was typed or pasted into the one field there is.
    enum Meaning: Equatable { case nothing, link(String), links([String]), words(String) }

    static func meaning(_ text: String) -> Meaning {
        let t = text.trimmed
        if t.isEmpty { return .nothing }
        let links = YTDLP.links(in: t)
        if links.count > 1 { return .links(links) }
        if !t.contains(where: \.isWhitespace) {
            if t.contains("://") || t.range(of: "^[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)*\\.[A-Za-z]{2,}(/.*)?$", options: .regularExpression) != nil {
                return .link(YTDLP.normalize(t))
            }
            // An eleven-letter word is a word; the id of a video has digits, dashes or capitals in the middle.
            if t.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil,
               t.dropFirst().contains(where: { $0.isUppercase || $0.isNumber || $0 == "_" || $0 == "-" }), t != t.uppercased() {
                return .link(YTDLP.normalize(t))
            }
        }
        // A message with one link in it.
        if let only = links.first { return .link(only) }
        return .words(t)
    }

    private static func listArgs(_ what: String, _ count: Int) -> [String] {
        ["-J", "--flat-playlist", "--no-warnings", "--color", "never", "--playlist-end", "\(count)",
         "--extractor-args", "youtubetab:approximate_date", "--socket-timeout", "20", "--", what]
    }

    /// The same question, asked by the signed-in account.
    static func signed(_ args: [String], _ session: URL?) -> [String] {
        guard let session, let i = args.lastIndex(of: "--") else { return args }
        return Array(args[..<i]) + ["--cookies", session.path] + Array(args[i...])
    }

    /// Nobody is subscribed to more channels than YouTube allows.
    static let subscriptionArgs = listArgs(Shelf.subscriptions, 5000)

    /// A list to be read bit by bit (`PageReader`), behind so many videos.
    static func pagesArgs(_ what: String, from: Int = 0) -> [String] {
        ["-j", "--flat-playlist", "--lazy-playlist", "--no-warnings", "--color", "never", "--playlist-start", "\(from + 1)",
         "--extractor-args", "youtubetab:approximate_date", "--socket-timeout", "20", "--", what]
    }

    /// Nobody scrolls through more than that, and the engine reads only as far as it is asked to.
    static func search(_ words: String) -> String { "ytsearch1000:\(words)" }

    /// Several pages one after another, and from each of them the same places.
    static func manyArgs(_ pages: [String], _ places: ClosedRange<Int>) -> [String] {
        ["-j", "--flat-playlist", "--lazy-playlist", "--ignore-errors", "--no-warnings", "--color", "never", "--playlist-items", "\(places.lowerBound):\(places.upperBound)",
         "--extractor-args", "youtubetab:approximate_date", "--socket-timeout", "20", "--"] + pages
    }

    static func channelArgs(_ words: String, count: Int = 20) -> [String] { listArgs(channelsPage(words), count) }

    static func channelsPage(_ words: String) -> String { results(words, "EgIQAg==") }

    /// YouTube's page of results with one of its own marks: channels only, or only what is new.
    static func results(_ words: String, _ mark: String) -> String {
        var c = URLComponents(string: "https://www.youtube.com/results")!
        c.queryItems = [URLQueryItem(name: "search_query", value: words)]
        return c.string!.replacingOccurrences(of: "+", with: "%2B") + "&sp=" + mark.replacingOccurrences(of: "=", with: "%3D")
    }

    static func latestArgs(_ channel: String, count: Int = 24) -> [String] { listArgs(videosPage(channel), count) }

    /// The page with a YouTube channel's videos, without its shorts and streams. Other links stay as they are.
    static func videosPage(_ link: String) -> String {
        guard YouTubeAccount.isYouTube(link), var c = URLComponents(string: link) else { return link }
        let parts = c.path.split(separator: "/").map(String.init)
        guard let first = parts.first else { return link }
        let length = first.hasPrefix("@") ? 1 : ["channel", "c", "user"].contains(first) ? 2 : 0
        guard length > 0, parts.count >= length else { return link }
        c.path = "/" + parts.prefix(length).joined(separator: "/") + "/videos"
        c.query = nil
        return c.string ?? link
    }

    private static func root(_ data: Data) throws -> [String: Any] {
        guard let line = YTDLP.jsonLine(data), let d = try JSONSerialization.jsonObject(with: line) as? [String: Any] else { throw YTDLP.ParseError() }
        return d
    }

    /// One line of a list that is read bit by bit.
    static func video(_ line: Data, channel owner: (name: String?, link: String?)) -> FoundVideo? {
        ((try? JSONSerialization.jsonObject(with: line)) as? [String: Any]).flatMap { FoundVideo(entry: $0, channel: owner) }
    }

    static func videos(_ data: Data) throws -> [FoundVideo] {
        let d = try root(data)
        let owner = ((d["channel"] as? String) ?? (d["uploader"] as? String), (d["channel_url"] as? String) ?? (d["uploader_url"] as? String))
        var seen: Set<String> = []
        // A site's page may list the same video twice.
        return ((d["entries"] as? [Any]) ?? []).compactMap { ($0 as? [String: Any]).flatMap { FoundVideo(entry: $0, channel: owner) } }
            .filter { seen.insert($0.key).inserted }
    }

    /// The channels in the results of a search for channels.
    static func channels(_ data: Data) throws -> [Channel] {
        ((try root(data)["entries"] as? [Any]) ?? []).compactMap { ($0 as? [String: Any]).flatMap(channel(entry:)) }
    }

    static func channel(entry e: [String: Any]) -> Channel? {
        guard let link = (e["channel_url"] as? String) ?? (e["url"] as? String), let name = (e["title"] as? String) ?? (e["channel"] as? String) else { return nil }
        return Channel(link: link, name: name, picture: FoundVideo.cover(e["thumbnails"], width: 160), followers: (e["channel_follower_count"] as? NSNumber)?.intValue)
    }

    /// One line of such a search that is read bit by bit.
    static func channel(line: Data) -> Channel? {
        ((try? JSONSerialization.jsonObject(with: line)) as? [String: Any]).flatMap(channel(entry:))
    }

    /// The channel (or any other list) behind a link, with its latest videos.
    static func channel(_ data: Data, link: String) throws -> Channel {
        let d = try root(data)
        let list = (d["thumbnails"] as? [[String: Any]]) ?? []
        // Among a channel's pictures the round one is a square, the rest are wide banners.
        let square = list.filter { p in
            let w = (p["width"] as? NSNumber)?.doubleValue ?? 0, h = (p["height"] as? NSNumber)?.doubleValue ?? 0
            return (w > 0 && w == h) || (p["id"] as? String) == "avatar_uncropped"
        }
        var name = (d["channel"] as? String) ?? (d["uploader"] as? String) ?? (d["title"] as? String) ?? link
        if name.hasSuffix(" - Videos") { name = String(name.dropLast(9)) }
        var c = Channel(link: (d["channel_url"] as? String) ?? link, name: name, picture: FoundVideo.cover(square, width: 160), followers: (d["channel_follower_count"] as? NSNumber)?.intValue)
        c.videos = try videos(data)
        if c.videos.isEmpty, (d["entries"] as? [Any]) == nil { throw YTDLP.ParseError() }
        return c
    }
}

/// How big a file will be when only the length of the video is known. The rates are medians of what YouTube
/// sent for nine videos in December 2026; one video may well be half or twice that, so it is always shown with "≈".
/// Nothing is said about the best quality: 4K alone went from 8 to 23 Mbit/s.
enum SizeGuess {
    static func bytes(_ seconds: Double?, _ o: DownloadOptions) -> Int64? {
        guard let seconds, seconds > 0, o.clip == nil, !o.willReencode else { return nil }
        let mbit: Double
        if o.mode == .audioOnly {
            guard !o.audioFormat.isLossless else { return nil }
            switch o.audioQuality {
            case .best: mbit = o.audioFormat == .mp3 ? 0.24 : 0.13
            case .k320: mbit = 0.32
            case .k256: mbit = 0.256
            case .k192: mbit = 0.192
            case .k128: mbit = 0.128
            }
        } else {
            guard o.mode.hasVideo, o.codec == .h264 else { return nil }
            let picture: Double
            switch o.quality {
            case .p1080: picture = 3.2
            case .p720: picture = 1.0
            case .p480: picture = 0.63
            case .p360: picture = 0.38
            default: return nil
            }
            mbit = picture + (o.mode == .videoOnly ? 0 : 0.13)
        }
        return Int64(seconds * mbit * 125_000)
    }
}
