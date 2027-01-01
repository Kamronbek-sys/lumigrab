import Foundation

/// What the lists showed the last time since the app was opened. It is on the screen at once, and the internet is asked behind it: on a poor
/// connection there is something to look at from the first moment. It goes when the app quits, see `Traces`.
final class KeptLists: @unchecked Sendable {
    private struct Kept<Item: Codable>: Codable { var key: String; var items: [Item] }

    private let folder: URL?
    private let queue = DispatchQueue(label: "lumigrab.kept", qos: .utility)
    /// Two screens full; the rest comes from the site by then.
    static let length = 48

    /// nil: nothing is kept (in the tests).
    init(folder: URL?) { self.folder = folder }

    /// Lists of the account have names of their own, so that they can go with it.
    private func file(_ key: String, _ own: Bool) -> URL? {
        // The words that were searched for must not stand in the name of a file, and may be too long for one.
        var h: UInt64 = 14_695_981_039_346_656_037
        for b in key.utf8 { h = (h ^ UInt64(b)) &* 1_099_511_628_211 }
        return folder?.appendingPathComponent((own ? "own-" : "") + String(h, radix: 36) + ".json")
    }

    func read<Item: Codable>(_ key: String, own: Bool = false, as type: Item.Type = FoundVideo.self) -> [Item] {
        guard let f = file(key, own), let data = try? Data(contentsOf: f), let k = try? JSONDecoder().decode(Kept<Item>.self, from: data), k.key == key else { return [] }
        return k.items
    }

    func keep<Item: Codable & Sendable>(_ key: String, _ items: [Item], own: Bool = false) {
        guard let f = file(key, own) else { return }
        let some = Array(items.prefix(Self.length))
        queue.async {
            guard !some.isEmpty else { try? FileManager.default.removeItem(at: f); return }
            try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(Kept(key: key, items: some)) { try? data.write(to: f, options: .atomic) }
        }
    }

    /// The user has signed out.
    func forgetOwn() {
        guard let folder else { return }
        queue.async { for f in Self.all(folder) where f.lastPathComponent.hasPrefix("own-") { try? FileManager.default.removeItem(at: f) } }
    }

    /// For the tests: everything that was to be written is written.
    func settle() { queue.sync {} }

    private static func all(_ folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
    }
}

/// The pictures of all lists: over one connection, and each of them fetched only once as long as the app is open.
enum Pictures {
    nonisolated(unsafe) static var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.timeoutIntervalForRequest = 30
        // The address of a picture changes with the picture.
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.urlCache = URLCache(memoryCapacity: 2 << 20, diskCapacity: 300 << 20, directory: Traces.file("Pictures"))
        let session = URLSession(configuration: c)
        Traces.writer = session
        return session
    }()
}
