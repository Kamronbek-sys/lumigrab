import Foundation
import Observation

/// The names of videos in the language of the Mac, where their makers have translated them: as a rule those that
/// can also be heard in other languages. The lists themselves are asked for in English, because only then the engine
/// understands their dates and numbers, so the names come a moment later, for many videos at once.
@Observable
final class Titles: @unchecked Sendable {
    static let shared = Titles()

    /// What YouTube calls the languages it speaks.
    private static let spoken = Set("""
        af az id ms bs ca cs da de et en-IN en-GB en es es-419 es-US eu fil fr fr-CA gl hr zu is it sw lv lt hu nl no uz pl pt-PT pt ro sq sk sl \
        sr-Latn fi sv vi tr be bg ky kk mk mn ru sr uk el hy iw ur ar fa ne mr hi as bn pa gu or ta te kn ml si th lo my ka am km zh-CN zh-TW zh-HK ja ko
        """.split(separator: " ").map(String.init))

    /// A language of the Mac as YouTube writes it.
    static func code(_ language: String) -> String? {
        let own = ["zh-Hans": "zh-CN", "zh-Hant": "zh-TW"]
        return MacLanguages.names(language).lazy.map { own[$0] ?? $0 }.first(where: spoken.contains)
    }

    /// The language to ask for; nil when the lists are in it already.
    static var wanted: String? { MacLanguages.near.lazy.compactMap(code).first.flatMap { $0.hasPrefix("en") ? nil : $0 } }

    private var names: [String: String] = [:]
    /// Videos that have been looked at and have only one sound, with the names their makers gave them.
    private var single: [String: String] = [:]

    /// Asks YouTube for the names of these videos in a language: id → name.
    @ObservationIgnored var ask: (@MainActor (_ ids: [String], _ language: String) async throws -> [String: String])?
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var waiting: [FoundVideo] = []
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var language: String?
    /// After a failure nothing is asked for a while: the videos have names, only not translated ones.
    @ObservationIgnored private var rests = Date.distantPast

    /// Two pages of a list, and no longer an address than a server takes.
    static let bunch = 40

    /// What stands under the picture. The name follows the sound: a video that is there in one language only keeps its own.
    func name(of v: FoundVideo) -> String { single[v.key] ?? names[v.key] ?? v.title }

    /// This one is in sight: the names around it are wanted, not those of a whole long list.
    @MainActor func want(near v: FoundVideo, in list: @autoclosure () -> [FoundVideo]) {
        guard ask != nil, !asked.contains(v.key) || language != Self.wanted else { return }
        let all = list()
        guard let i = all.firstIndex(where: { $0.key == v.key }) else { return }
        let from = i / Self.bunch * Self.bunch
        want(Array(all[from..<min(from + Self.bunch, all.count)]))
    }

    /// For a notice: the name as soon as YouTube has told it, or the video's own after a few seconds.
    @MainActor func named(_ v: FoundVideo) async -> String {
        want([v])
        for _ in 0..<50 where job != nil && names[v.key] == nil { try? await Task.sleep(for: .milliseconds(100)) }
        return name(of: v)
    }

    /// These videos are on the screen or will soon be.
    @MainActor func want(_ videos: [FoundVideo]) {
        guard ask != nil, let l = Self.wanted, rests < Date() else { return }
        if l != language { forget(); language = l }
        let new = videos.filter { YTDLP.youtubeID($0.link) != nil && asked.insert($0.key).inserted }
        guard !new.isEmpty else { return }
        waiting += new
        guard job == nil else { return }
        job = Task {
            defer { job = nil }
            // What comes in the same moment is asked for together.
            try? await Task.sleep(for: .milliseconds(120))
            while !waiting.isEmpty, let ask, let l = language {
                let some = Array(waiting.prefix(Self.bunch))
                waiting.removeFirst(some.count)
                do {
                    let found = try await ask(some.compactMap { YTDLP.youtubeID($0.link) }, l)
                    guard language == l else { continue }
                    var all = names
                    for v in some { if let n = YTDLP.youtubeID(v.link).flatMap({ found[$0] })?.trimmed.nonEmpty, n != v.title { all[v.key] = n } }
                    if all != names { names = all }
                } catch {
                    rests = Date().addingTimeInterval(300)
                    asked.subtract((some + waiting).map(\.key))
                    waiting = []
                }
            }
        }
    }

    /// A video has been looked at closely: now it is known in how many languages it can be heard.
    @MainActor func looked(_ info: VideoInfo) {
        guard let key = info.historyKey, key.hasPrefix("youtube "), Self.wanted != nil else { return }
        // "en" and "en-US" are one sound.
        let sounds = Set(info.audioLanguages.map { $0.prefix { $0 != "-" } })
        let new = sounds.count > 1 ? nil : info.title.nonEmpty
        if single[key] != new { single[key] = new }
    }

    /// For the tests, and when the Mac speaks another language now.
    @MainActor func forget() {
        names = [:]; single = [:]; asked = []; waiting = []; rests = .distantPast
    }

    // MARK: One list out of many videos

    private final class Stop: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    /// YouTube makes a passing playlist out of any videos and answers with its address.
    static func list(_ ids: [String]) async throws -> String {
        let link = URL(string: "https://www.youtube.com/watch_videos?video_ids=" + ids.joined(separator: ","))!
        let (_, answer) = try await YouTubeLine.session.data(for: URLRequest(url: link), delegate: Stop())
        guard let to = (answer as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location"), let list = listID(to) else { throw URLError(.badServerResponse) }
        return list
    }

    static func listID(_ link: String) -> String? {
        URLComponents(string: link)?.queryItems?.first { $0.name == "list" }?.value.flatMap { $0.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil ? $0 : nil }
    }

    static func args(_ list: String, _ language: String) -> [String] {
        ["-j", "--flat-playlist", "--lazy-playlist", "--no-warnings", "--color", "never", "--extractor-args", "youtube:lang=\(language)", "--socket-timeout", "20",
         "--", "https://www.youtube.com/playlist?list=\(list)"]
    }

    /// One line for each video.
    static func read(_ data: Data) -> [String: String] {
        var found: [String: String] = [:]
        for line in data.split(separator: 0x0A) {
            if let e = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], let id = e["id"] as? String, let name = e["title"] as? String { found[id] = name }
        }
        return found
    }
}

extension FoundVideo {
    /// Its name as it is shown.
    var name: String { Titles.shared.name(of: self) }
}
