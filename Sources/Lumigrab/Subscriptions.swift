import Foundation
import Observation

/// What the signed-in YouTube account has of its own. The app only reads it.
enum Shelf: String, CaseIterable, Identifiable {
    case forYou, later, liked, history, playlists
    var id: String { rawValue }

    /// In the sidebar; "For you" stands with the topics.
    static let own: [Shelf] = [.later, .liked, .history, .playlists]
    /// What is new in the channels the account is subscribed to.
    static let feed = "https://www.youtube.com/feed/subscriptions"
    static let subscriptions = "https://www.youtube.com/feed/channels"

    var link: String {
        switch self {
        case .forYou: "https://www.youtube.com/feed/recommended"
        case .later: "https://www.youtube.com/playlist?list=WL"
        case .liked: "https://www.youtube.com/playlist?list=LL"
        case .history: "https://www.youtube.com/feed/history"
        case .playlists: "https://www.youtube.com/feed/playlists"
        }
    }

    var icon: String {
        switch self {
        case .forYou: "sparkles"
        case .later: "clock"
        case .liked: "hand.thumbsup"
        case .history: "clock.arrow.circlepath"
        case .playlists: "list.and.film"
        }
    }

    var title: String { L("yt." + rawValue) }
}

/// A playlist of the account.
struct FoundList: Identifiable, Hashable, Codable {
    let link: String
    let title: String
    let cover: URL?
    var id: String { link }

    init?(line: Data) {
        guard let e = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], let link = e["url"] as? String, link.contains("list="), let title = e["title"] as? String else { return nil }
        self.link = link
        self.title = title
        cover = FoundVideo.cover(e["thumbnails"])
    }
}

/// The channels the account is subscribed to, as they were at the last look. They are kept on this Mac until the user signs out.
@MainActor @Observable
final class Subscriptions {
    private(set) var channels: [Channel] = []
    private(set) var checked: Date?
    var isBusy = false
    @ObservationIgnored private let file: URL?

    private struct Saved: Codable { var channels: [Channel]; var checked: Date }

    init(file: URL?) {
        self.file = file
        if let file, let data = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Saved.self, from: data) { channels = s.channels; checked = s.checked }
    }

    func contains(_ link: String) -> Bool { !link.isEmpty && channels.contains { ChannelStore.same($0.link, link) } }

    func take(_ found: [Channel]) {
        checked = Date()
        // An account doesn't lose all of its channels at once; a page that couldn't be read has none.
        guard !found.isEmpty else { return }
        if found != channels { channels = found }
        // Nobody else on this Mac has to know what somebody watches.
        guard let file, let data = try? JSONEncoder().encode(Saved(channels: channels, checked: Date())) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    func forget() {
        channels = []
        checked = nil
        if let file { try? FileManager.default.removeItem(at: file) }
    }
}
