import Foundation
import Observation

/// Who a video is by. YouTube's lists tell the address of a channel only when there is one: with two they say
/// "A and B", with more "A and 2 more". Who exactly they are, with their pictures, is asked for when somebody wants to know.
@Observable
final class Makers: @unchecked Sendable {
    static let shared = Makers()

    /// The channels of a video, and how many others there are whose names aren't known yet.
    struct Names: Equatable {
        var channels: [Channel] = []
        var more = 0
    }

    private var known: [String: [Channel]] = [:]
    /// Those of which everything is known, also the pictures.
    private var whole: Set<String> = []
    private(set) var busy: Set<String> = []
    /// YouTube didn't tell.
    private(set) var failed: Set<String> = []

    /// What the page of a video says about it: the id → YouTube's answer.
    @ObservationIgnored var ask: @MainActor (String) async throws -> Data = { try await Makers.askYouTube($0) }
    /// The channels with such a name, when there is no other way.
    @ObservationIgnored var find: @MainActor (String) async -> [Channel] = { _ in [] }

    func of(_ v: FoundVideo) -> Names {
        if let k = known[v.key] { return Names(channels: k) }
        guard let line = v.channel?.trimmed.nonEmpty else { return Names() }
        if let p = v.people, p.count > 1 {
            return Names(channels: p.enumerated().map { Channel(link: $0.offset == 0 ? v.channelLink ?? "" : "", name: $0.element) })
        }
        if v.channelLink != nil || YTDLP.youtubeID(v.link) == nil { return Names(channels: [Channel(link: v.channelLink ?? "", name: line)]) }
        let (names, more) = Self.names(in: line)
        return Names(channels: names.map { Channel(link: "", name: $0) }, more: more)
    }

    /// "A and B", "A and 2 more". A channel may have an "and" in its own name: then nobody can tell where to cut.
    static func names(in line: String) -> ([String], more: Int) {
        if let r = line.range(of: " and \\d+ more$", options: .regularExpression) {
            return ([String(line[..<r.lowerBound])], Int(line[r].filter(\.isNumber)) ?? 0)
        }
        let parts = line.components(separatedBy: " and ")
        return parts.count == 2 && !parts.contains("") ? (parts, 0) : ([line], 0)
    }

    func isWhole(_ v: FoundVideo) -> Bool { whole.contains(v.key) }

    /// Somebody wants to know more about them.
    @MainActor func look(_ v: FoundVideo) async {
        guard let id = YTDLP.youtubeID(v.link), !whole.contains(v.key), busy.insert(v.key).inserted else { return }
        defer { busy.remove(v.key) }
        failed.remove(v.key)
        var found = (try? await ask(id)).map(Self.read) ?? []
        if found.isEmpty {
            // By their names then; the one that is really called so.
            for c in of(v).channels {
                let same = await find(c.name).first { c.link.isEmpty ? $0.name.compare(c.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame : ChannelStore.same($0.link, c.link) }
                found.append(same ?? c)
            }
            guard found.contains(where: { !$0.link.isEmpty && $0.picture != nil }) else { failed.insert(v.key); return }
        }
        if known.count > 600 { known = [:]; whole = [] }
        known[v.key] = found
        whole.insert(v.key)
    }

    /// A video has been looked at closely: the engine tells all the names, and the address of the first one.
    @MainActor func looked(_ info: VideoInfo) {
        guard let key = info.historyKey, known[key] == nil, info.creators.count > 1 else { return }
        known[key] = info.creators.enumerated().map { Channel(link: $0.offset == 0 ? info.channelLink ?? "" : "", name: $0.element) }
    }

    /// For the tests.
    @MainActor func forget() { known = [:]; whole = []; failed = []; busy = [] }

    // MARK: YouTube's answer

    private static func askYouTube(_ id: String) async throws -> Data {
        try await YouTubeLine.ask("next", ["videoId": id], fields: YouTubeLine.ownerFields)
    }

    /// One channel stands under the video itself; several stand in a list behind their names.
    static func read(_ answer: Data) -> [Channel] {
        guard let root = try? JSONSerialization.jsonObject(with: answer), let owner = first("videoOwnerRenderer", in: root) as? [String: Any] else { return [] }
        if let list = first("listItems", in: owner["navigationEndpoint"] ?? [:]) as? [[String: Any]] ?? first("listItems", in: owner["attributedTitle"] ?? [:]) as? [[String: Any]] {
            let all = list.compactMap { item -> Channel? in
                guard let v = item["listItemViewModel"] as? [String: Any], let title = v["title"] as? [String: Any], let name = (title["content"] as? String)?.trimmed.nonEmpty,
                      let id = first("browseId", in: title) as? String ?? first("browseId", in: v["leadingAccessory"] ?? [:]) as? String, id.hasPrefix("UC") else { return nil }
                return Channel(link: page(id), name: name, picture: picture((first("sources", in: v["leadingAccessory"] ?? [:]))),
                               followers: (v["subtitle"] as? [String: Any]).flatMap { $0["content"] as? String }.flatMap(count))
            }
            if !all.isEmpty { return all }
        }
        guard let runs = (owner["title"] as? [String: Any])?["runs"] as? [[String: Any]], let id = first("browseId", in: owner["navigationEndpoint"] ?? [:]) as? String, id.hasPrefix("UC") else { return [] }
        let many = owner["subscriberCountText"] as? [String: Any]
        return [Channel(link: page(id), name: runs.compactMap { $0["text"] as? String }.joined(), picture: picture((owner["thumbnail"] as? [String: Any])?["thumbnails"]),
                        followers: (many?["simpleText"] as? String).flatMap(count))]
    }

    private static func page(_ id: String) -> String { "https://www.youtube.com/channel/" + id }

    private static func picture(_ list: Any?) -> URL? { FoundVideo.cover(list, width: 160) }

    /// "@somebody • 6.78M subscribers"
    static func count(_ text: String) -> Int? {
        guard let r = text.range(of: "[0-9][0-9.,]*[KMB]?(?= subscriber)", options: .regularExpression) else { return nil }
        let word = text[r].replacingOccurrences(of: ",", with: "")
        let times: Double = switch word.last { case "K": 1_000; case "M": 1_000_000; case "B": 1_000_000_000; default: 1 }
        return Double(word.trimmingCharacters(in: .letters)).map { Int(($0 * times).rounded()) }
    }

    /// The first thing with this name, wherever it is.
    private static func first(_ key: String, in thing: Any) -> Any? {
        if let d = thing as? [String: Any] {
            if let hit = d[key] { return hit }
            for v in d.values { if let hit = first(key, in: v) { return hit } }
        } else if let a = thing as? [Any] {
            for v in a { if let hit = first(key, in: v) { return hit } }
        }
        return nil
    }
}
