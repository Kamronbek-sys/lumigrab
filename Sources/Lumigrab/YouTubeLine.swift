import Foundation

/// The app's own questions to YouTube. One of its pages of results is large, and the app shows little of it: here only that little
/// is asked for (3 KB instead of 135), over one connection that stays open. Nothing about the user goes with it, no cookies and no account.
/// Whatever comes back in another shape than expected is left to the engine, as before.
enum YouTubeLine {
    /// YouTube answers, but not in a way that is understood here.
    struct Strange: Error {}

    /// The tests ask nobody, unless they say so, or a server of their own.
    nonisolated(unsafe) static var isOn = Bundle.main.bundlePath.hasSuffix(".app")
    nonisolated(unsafe) static var home = "https://www.youtube.com"
    /// How long to wait before the second and the third try, in seconds.
    nonisolated(unsafe) static var pauses = [0.6, 2.0]

    nonisolated(unsafe) static var session = make()

    static func make(_ change: (URLSessionConfiguration) -> Void = { _ in }) -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        // Counted from the last byte: a slow answer isn't given up as long as something comes.
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 90
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.urlCache = nil
        change(c)
        return URLSession(configuration: c)
    }

    /// Opens the connection before it is needed, so that the first question doesn't have to wait for it.
    static func wake() {
        guard isOn, woken.timeIntervalSinceNow < -50, let url = URL(string: home + "/generate_204") else { return }
        woken = Date()
        session.dataTask(with: URLRequest(url: url)).resume()
    }
    nonisolated(unsafe) private static var woken = Date.distantPast

    // MARK: Questions

    /// A poor connection loses an answer now and then: the question is repeated, and nobody has to press a button for it.
    static func ask(_ path: String, _ body: [String: Any], fields: String, language: String = "en") async throws -> Data {
        guard isOn, let url = URL(string: home + "/youtubei/v1/" + path + "?prettyPrint=false") else { throw Strange() }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(fields, forHTTPHeaderField: "X-Goog-FieldMask")
        r.httpBody = try JSONSerialization.data(withJSONObject: body.merging(["context": ["client": ["clientName": "WEB", "clientVersion": "2.20261120.01.00", "hl": language]]]) { a, _ in a })
        var tries = 0
        while true {
            do {
                let (data, answer) = try await session.data(for: r)
                switch (answer as? HTTPURLResponse)?.statusCode ?? 0 {
                case 200: return data
                // One of the fields isn't known there any more. The whole answer has the rest of them.
                case 400 where r.value(forHTTPHeaderField: "X-Goog-FieldMask") != nil: r.setValue(nil, forHTTPHeaderField: "X-Goog-FieldMask"); continue
                case 500...599 where tries < pauses.count: break
                default: throw Strange()
                }
            } catch let e as URLError {
                if e.code == .cancelled { throw CancellationError() }
                guard e.code != .notConnectedToInternet, tries < pauses.count else { throw AppModel.EngineError(text: L("yt.net") + "\n\n" + e.localizedDescription) }
            }
            try await Task.sleep(for: .seconds(pauses[tries]))
            tries += 1
        }
    }

    // MARK: Pages

    /// One page of a list.
    struct Page {
        var videos: [FoundVideo] = []
        /// What is on right now: it has no date.
        var live: Set<String> = []
        var channels: [Channel] = []
        /// Whose page it is, on the first page of a channel.
        var owner: Channel?
        /// Leads to the next page.
        var next: String?
    }

    /// A list that is read page by page. nil for an address that only the engine knows its way with.
    final class Pages: @unchecked Sendable {
        private enum Kind { case search(String, String), channel(String) }
        private let kind: Kind
        private var next: String?
        private var begun = false
        private(set) var owner: Channel?

        /// The addresses the engine takes: "ytsearch1000:words", a page of results, a channel's videos.
        init?(_ what: String) {
            guard isOn else { return nil }
            if let r = what.range(of: "^ytsearch[0-9]*:", options: .regularExpression) {
                // Videos only, as the engine asks for them.
                kind = .search(String(what[r.upperBound...]), "EgIQAfABAQ==")
                return
            }
            guard YouTubeAccount.isYouTube(what), let c = URLComponents(string: what) else { return nil }
            let parts = c.path.split(separator: "/").map(String.init)
            if parts == ["results"] {
                func item(_ n: String) -> String? { c.queryItems?.first { $0.name == n }?.value }
                guard let words = item("search_query") else { return nil }
                kind = .search(words, item("sp") ?? "")
            } else if parts.last == "videos", parts.count > 1 {
                kind = .channel(what)
            } else { return nil }
        }

        /// The next page; nil when there is none.
        func more() async throws -> Page? {
            if begun, next == nil { return nil }
            var page: Page
            switch kind {
            case .search(let words, let mark):
                page = try results(await ask("search", next.map { ["continuation": $0] } ?? ["query": words, "params": mark], fields: searchFields))
            case .channel(let link):
                let body: [String: Any]
                if let next { body = ["continuation": next] } else { body = ["browseId": try await id(of: link), "params": "EgZ2aWRlb3PyBgQKAjoA"] }
                page = try videos(await ask("browse", body, fields: channelFields), of: owner)
            }
            try Task.checkCancellation()
            // Nothing at all: either there is nothing, or YouTube calls its things differently now. The engine will know.
            if !begun, page.videos.isEmpty, page.channels.isEmpty { throw Strange() }
            begun = true
            next = page.next
            owner = owner ?? page.owner
            return page
        }
    }

    /// The id of a channel, which the address tells or YouTube knows.
    private static func id(of link: String) async throws -> String {
        let parts = URLComponents(string: link)?.path.split(separator: "/").map(String.init) ?? []
        if parts.first == "channel", parts.count > 1, parts[1].hasPrefix("UC") { return parts[1] }
        let plain = "https://www.youtube.com/" + parts.dropLast(parts.last == "videos" ? 1 : 0).joined(separator: "/")
        if let known = ids.value(plain) { return known }
        let root = try json(await ask("navigation/resolve_url", ["url": plain], fields: "endpoint.browseEndpoint.browseId"))
        guard let id = dig(root, "endpoint.browseEndpoint.browseId") as? String, id.hasPrefix("UC") else { throw Strange() }
        ids.set(plain, id)
        return id
    }
    private static let ids = Names()
    private final class Names: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String: String] = [:]
        func value(_ k: String) -> String? { lock.withLock { all[k] } }
        func set(_ k: String, _ v: String) { lock.withLock { all[k] = v } }
    }

    /// A channel with its latest videos; nil: the engine has to be asked.
    static func channel(_ link: String) async throws -> Channel? {
        do {
            guard let pages = Pages(Finder.videosPage(link)), let first = try await pages.more(), var c = first.owner else { return nil }
            c.videos = first.videos
            return c
        } catch is Strange { return nil }
    }

    /// The channels that are called like this; nil: the engine has to be asked.
    static func channels(_ words: String, count: Int) async throws -> [Channel]? {
        do { return try await Pages(Finder.channelsPage(words))?.more().map { Array($0.channels.prefix(count)) } } catch is Strange { return nil }
    }

    /// What the videos of a list are called in a language: id → name.
    static func names(inList list: String, _ language: String) async throws -> [String: String] {
        let item = "contents.itemSectionRenderer.contents(lockupViewModel(contentId,metadata.lockupMetadataViewModel.title.content),playlistVideoListRenderer.contents.playlistVideoRenderer(videoId,title.runs.text))"
        let root = try json(await ask("browse", ["browseId": "VL" + list], fields: "contents.twoColumnBrowseResultsRenderer.tabs.tabRenderer.content.sectionListRenderer." + item, language: language))
        var found: [String: String] = [:]
        func read(_ x: Any) {
            if let a = x as? [Any] { a.forEach(read) }
            guard let d = x as? [String: Any] else { return }
            if let v = d["lockupViewModel"] as? [String: Any] { found[v["contentId"] as? String ?? ""] = dig(v, "metadata.lockupMetadataViewModel.title.content") as? String }
            else if let v = d["playlistVideoRenderer"] as? [String: Any] { found[v["videoId"] as? String ?? ""] = text(v["title"]) }
            else { d.values.forEach(read) }
        }
        read(root)
        found[""] = nil
        guard !found.isEmpty else { throw Strange() }
        return found
    }

    // MARK: The fields

    private static let video = "videoRenderer(videoId,title(runs.text,simpleText),ownerText.runs(text,navigationEndpoint.browseEndpoint.browseId),lengthText.simpleText,publishedTimeText.simpleText,thumbnail.thumbnails(url,width),badges.metadataBadgeRenderer.style,upcomingEventData.startTime,thumbnailOverlays.thumbnailOverlayTimeStatusRenderer.style)"
    private static let card = "lockupViewModel(contentId,contentType,contentImage.thumbnailViewModel(image.sources(url,width),overlays.thumbnailBottomOverlayViewModel.badges.thumbnailBadgeViewModel(text,badgeStyle)),metadata.lockupMetadataViewModel(title.content,metadata.contentMetadataViewModel.metadataRows.metadataParts.text.content))"
    private static let person = "channelRenderer(channelId,title.simpleText,thumbnail.thumbnails(url,width),videoCountText.simpleText,subscriberCountText.simpleText)"
    private static let onward = "continuationItemRenderer.continuationEndpoint.continuationCommand.token"
    static let searchFields: String = {
        let part = "itemSectionRenderer.contents(\(video),\(card),\(person)),\(onward)"
        return "contents.twoColumnSearchResultsRenderer.primaryContents.sectionListRenderer.contents(\(part)),onResponseReceivedCommands.appendContinuationItemsAction.continuationItems(\(part))"
    }()
    static let channelFields: String = {
        let part = "richItemRenderer.content(\(video),\(card)),\(onward)"
        return "contents.twoColumnBrowseResultsRenderer.tabs.tabRenderer.content.richGridRenderer.contents(\(part)),onResponseReceivedActions.appendContinuationItemsAction.continuationItems(\(part)),"
            + "metadata.channelMetadataRenderer(title,externalId,avatar.thumbnails(url,width)),header.pageHeaderRenderer.content.pageHeaderViewModel.metadata.contentMetadataViewModel.metadataRows.metadataParts.text.content"
    }()
    static let ownerFields = "contents.twoColumnWatchNextResults.results.results.contents.videoSecondaryInfoRenderer.owner"

    // MARK: Reading the answers

    static func json(_ data: Data) throws -> [String: Any] {
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw Strange() }
        return d
    }

    /// Follows "a.b.c" down. In a list it takes the first element that leads on.
    static func dig(_ thing: Any?, _ path: String) -> Any? { dig(thing, path.split(separator: ".")[...]) }

    private static func dig(_ thing: Any?, _ path: ArraySlice<Substring>) -> Any? {
        guard let key = path.first else { return thing }
        if let d = thing as? [String: Any] { return d[String(key)].flatMap { dig($0, path.dropFirst()) } }
        if let a = thing as? [Any] { return a.lazy.compactMap { dig($0, path) }.first }
        return nil
    }

    /// YouTube writes words in one piece or in several.
    private static func text(_ thing: Any?) -> String? {
        guard let d = thing as? [String: Any] else { return nil }
        return ((d["simpleText"] as? String) ?? (d["runs"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined())?.trimmed.nonEmpty
    }

    static func results(_ answer: Data) throws -> Page {
        let root = try json(answer)
        guard let parts = (dig(root, "contents.twoColumnSearchResultsRenderer.primaryContents.sectionListRenderer.contents")
                           ?? dig(root, "onResponseReceivedCommands.appendContinuationItemsAction.continuationItems")) as? [[String: Any]] else { throw Strange() }
        return page(parts) { ($0["itemSectionRenderer"] as? [String: Any])?["contents"] as? [[String: Any]] ?? [] }
    }

    /// The videos of a channel. `owner`: whose they are, once the first page has told it.
    static func videos(_ answer: Data, of known: Channel?) throws -> Page {
        let root = try json(answer)
        guard let parts = (dig(root, "contents.twoColumnBrowseResultsRenderer.tabs.tabRenderer.content.richGridRenderer.contents")
                           ?? dig(root, "onResponseReceivedActions.appendContinuationItemsAction.continuationItems")) as? [[String: Any]] else { throw Strange() }
        var owner = known
        if let m = dig(root, "metadata.channelMetadataRenderer") as? [String: Any], let id = m["externalId"] as? String, let name = m["title"] as? String {
            var followers: Int?
            for row in (dig(root, "header.pageHeaderRenderer.content.pageHeaderViewModel.metadata.contentMetadataViewModel.metadataRows") as? [[String: Any]]) ?? [] {
                for p in (row["metadataParts"] as? [[String: Any]]) ?? [] { followers = followers ?? (dig(p, "text.content") as? String).flatMap(Makers.count) }
            }
            owner = Channel(link: address(id), name: name, picture: FoundVideo.cover(dig(m, "avatar.thumbnails"), width: 160), followers: followers)
        }
        var page = page(parts, of: owner) { ($0["richItemRenderer"] as? [String: Any])?["content"].flatMap { $0 as? [String: Any] }.map { [$0] } ?? [] }
        page.owner = owner
        return page
    }

    private static func address(_ id: String) -> String { "https://www.youtube.com/channel/" + id }

    private static func page(_ parts: [[String: Any]], of owner: Channel? = nil, inside: ([String: Any]) -> [[String: Any]]) -> Page {
        var page = Page(), there: Set<String> = []
        let now = Date()
        for part in parts {
            if let token = dig(part, "continuationItemRenderer.continuationEndpoint.continuationCommand.token") as? String { page.next = token }
            for thing in inside(part) {
                if let p = thing["channelRenderer"] as? [String: Any] {
                    guard let id = p["channelId"] as? String, let name = text(p["title"]) else { continue }
                    // The number of followers stands where the number of videos is meant to be.
                    let followers = [p["videoCountText"], p["subscriberCountText"]].lazy.compactMap { text($0).flatMap(Makers.count) }.first
                    page.channels.append(Channel(link: address(id), name: name, picture: FoundVideo.cover(dig(p, "thumbnail.thumbnails"), width: 160), followers: followers))
                } else if let (entry, several) = (thing["videoRenderer"] as? [String: Any]).flatMap({ old($0, now) }) ?? (thing["lockupViewModel"] as? [String: Any]).flatMap({ new($0, now) }),
                          var v = FoundVideo(entry: entry, channel: (owner?.name, owner?.link)), there.insert(v.key).inserted {
                    // Somebody else has a part in it: then nobody's address stands for all of them.
                    if several { v.channelLink = nil }
                    if entry["live_status"] as? String == "is_live" { page.live.insert(v.key) }
                    page.videos.append(v)
                }
            }
        }
        return page
    }

    /// A video in the words of the engine, so that both ways lead to the same.
    private static func entry(_ id: String, _ title: String, length: String?, age: String?, covers: Any?, status: String?, starts: Double?, short: Bool, now: Date) -> [String: Any] {
        var e: [String: Any] = ["id": id, "ie_key": "Youtube", "title": title, "url": "https://www.youtube.com/" + (short ? "shorts/" : "watch?v=") + id]
        if let s = length.flatMap(seconds) { e["duration"] = s }
        if let t = starts ?? age.flatMap({ date($0, now)?.timeIntervalSince1970 }) { e["timestamp"] = t }
        if let covers { e["thumbnails"] = covers }
        if let status { e["live_status"] = status }
        return e
    }

    private static func old(_ v: [String: Any], _ now: Date) -> (entry: [String: Any], several: Bool)? {
        guard let id = v["videoId"] as? String, let title = text(v["title"]) else { return nil }
        let styles = ((v["badges"] as? [Any]) ?? []).compactMap { dig($0, "metadataBadgeRenderer.style") as? String }
            + ((v["thumbnailOverlays"] as? [Any]) ?? []).compactMap { dig($0, "thumbnailOverlayTimeStatusRenderer.style") as? String }
        let starts = (dig(v, "upcomingEventData.startTime") as? String).flatMap(Double.init)
        let status = starts != nil || styles.contains("UPCOMING") ? "is_upcoming" : styles.contains { $0 == "LIVE" || $0.hasSuffix("LIVE_NOW") } ? "is_live" : nil
        var e = entry(id, title, length: text(v["lengthText"]), age: text(v["publishedTimeText"]), covers: dig(v, "thumbnail.thumbnails"), status: status, starts: starts, short: styles.contains("SHORTS"), now: now)
        if let name = text(v["ownerText"]) { e["channel"] = name }
        if let c = dig(v, "ownerText.runs.navigationEndpoint.browseEndpoint.browseId") as? String { e["channel_url"] = address(c) }
        return (e, false)
    }

    private static func new(_ v: [String: Any], _ now: Date) -> (entry: [String: Any], several: Bool)? {
        let kind = v["contentType"] as? String ?? "VIDEO"
        guard let id = v["contentId"] as? String, kind.hasSuffix("VIDEO") || kind.hasSuffix("SHORTS"), let title = (dig(v, "metadata.lockupMetadataViewModel.title.content") as? String)?.trimmed.nonEmpty else { return nil }
        let badges = ((dig(v, "contentImage.thumbnailViewModel.overlays") as? [Any]) ?? []).flatMap { (dig($0, "thumbnailBottomOverlayViewModel.badges") as? [Any]) ?? [] }.compactMap { dig($0, "thumbnailBadgeViewModel") as? [String: Any] }
        let words = badges.compactMap { $0["text"] as? String }, length = words.first { seconds($0) != nil }
        let rows = ((dig(v, "metadata.lockupMetadataViewModel.metadata.contentMetadataViewModel.metadataRows") as? [[String: Any]]) ?? [])
            .map { (($0["metadataParts"] as? [Any]) ?? []).compactMap { dig($0, "text.content") as? String } }
        let parts = rows.flatMap { $0 }, age = parts.first { date($0, now) != nil }
        let live = badges.contains { ($0["badgeStyle"] as? String)?.contains("LIVE") == true }
        let soon = !live && length == nil && (words.contains { ["UPCOMING", "PREMIERE"].contains($0.uppercased()) } || parts.contains { $0.hasPrefix("Scheduled for") || $0.hasPrefix("Premieres ") })
        var e = entry(id, title, length: length, age: age, covers: dig(v, "contentImage.thumbnailViewModel.image.sources"), status: live ? "is_live" : soon ? "is_upcoming" : nil, starts: nil, short: kind.hasSuffix("SHORTS"), now: now)
        // With others in it, a line with all names stands above the one with the numbers.
        let names = rows.count > 1 && rows[0].count == 1 ? rows[0][0] : nil
        if let names { e["channel"] = names }
        return (e, names != nil)
    }

    /// "1:02:03"
    static func seconds(_ text: String) -> Double? {
        let parts = text.trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...4).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        return parts.reduce(0) { $0 * 60 + (Double($1) ?? 0) }
    }

    private static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

    /// "Streamed 3 days ago". Roughly, as YouTube tells it, and the same a minute later: a quarter of an hour is the smallest step between two time zones,
    /// so the day stays the same everywhere.
    static func date(_ text: String, _ now: Date) -> Date? {
        guard let r = text.range(of: "[0-9]+ (second|minute|hour|day|week|month|year)s? ago$", options: .regularExpression) else { return nil }
        let words = text[r].split(separator: " ")
        guard let n = Int(words[0]) else { return nil }
        func down(_ d: Date, _ step: Double) -> Date { Date(timeIntervalSince1970: (d.timeIntervalSince1970 / step).rounded(.down) * step) }
        switch words[1].prefix(3) {
        case "sec": return down(now.addingTimeInterval(-Double(n)), 60)
        case "min": return down(now.addingTimeInterval(-Double(n) * 60), 60)
        case "hou": return down(now.addingTimeInterval(-Double(n) * 3600), 900)
        case "day": return down(now.addingTimeInterval(-Double(n) * 86400), 900)
        case "wee": return down(now.addingTimeInterval(-Double(n) * 7 * 86400), 900)
        case "mon": return utc.date(byAdding: .month, value: -n, to: now).map { down($0, 900) }
        default: return utc.date(byAdding: .year, value: -n, to: now).map { down($0, 900) }
        }
    }
}
