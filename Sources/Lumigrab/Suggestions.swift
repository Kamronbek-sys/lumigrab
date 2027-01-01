import Foundation
import Observation

/// One line of what YouTube offers while words are being typed.
struct Suggestion: Identifiable, Equatable {
    /// What is searched for once it is chosen.
    let words: String
    /// A singer, a series or a game is written its own way, with a word about it and a picture.
    var name: String?
    var about: String?
    var picture: URL?

    var id: String { words }
    var title: String { name ?? words }

    /// YouTube's own address for the lines below its search field. Nothing but the words, the language and the country is sent.
    static func link(_ words: String, language: String, country: String?) -> URL? {
        var c = URLComponents(string: "https://suggestqueries-clients6.youtube.com/complete/search")!
        let hl = ["zh-Hans": "zh-CN", "zh-Hant": "zh-TW", "he": "iw"][language] ?? language
        c.queryItems = [("client", "youtube"), ("ds", "yt"), ("gs_ri", "youtube"), ("ie", "utf-8"), ("oe", "utf-8"), ("hl", hl), ("gl", country), ("q", words)]
            .compactMap { name, value in value.map { URLQueryItem(name: name, value: $0) } }
        // A plus sign would arrive as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }

    /// The answer is a line of script with a list in it: name(["typed",[["words",0,[…],{"zaf":"about","zai":"picture","zao":"name"}],…]]).
    static func read(_ answer: Data) -> [Suggestion] {
        guard let text = String(data: answer, encoding: .utf8), let from = text.firstIndex(of: "("), let to = text.lastIndex(of: ")"), from < to,
              let all = try? JSONSerialization.jsonObject(with: Data(text[text.index(after: from)..<to].utf8)) as? [Any],
              all.count > 1, let lines = all[1] as? [[Any]] else { return [] }
        var seen: Set<String> = []
        return lines.compactMap { line in
            guard let words = (line.first as? String)?.trimmed.nonEmpty, seen.insert(words).inserted else { return nil }
            let more = line.count > 3 ? line[3] as? [String: Any] : nil
            func text(_ key: String) -> String? { (more?[key] as? String)?.trimmed.nonEmpty }
            return Suggestion(words: words, name: text("zao"), about: text("zaf"), picture: text("zai").flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil })
        }
    }
}

/// What hangs below the search field while the user types: words from YouTube at once, channels after a short rest.
@MainActor @Observable
final class Suggester {
    enum Row: Identifiable, Equatable {
        case words(Suggestion), channel(Channel)
        var id: String {
            switch self {
            case .words(let s): "w " + s.id
            case .channel(let c): "c " + c.id
            }
        }
    }

    static let key = "suggestions"
    /// The user may not want every letter to go to YouTube.
    var isOn = UserDefaults.standard.object(forKey: key) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isOn, forKey: Self.key)
            if !isOn { close() }
        }
    }
    private(set) var words: [Suggestion] = []
    private(set) var channels: [Channel] = []
    private(set) var isOpen = false
    /// What the user has typed, also while the arrow keys put other words into the field.
    private(set) var typed = ""
    /// The line reached with the arrow keys.
    private(set) var marked: Row?
    /// As many as there is room for, in the order they are on the screen; the list on the screen tells it.
    @ObservationIgnored var shown: [Row] = []

    @ObservationIgnored var ask: (String) async -> [Suggestion]? = Suggester.askYouTube
    @ObservationIgnored var findChannels: (String) async -> [Channel] = { _ in [] }
    @ObservationIgnored var followed: () -> [Channel] = { [] }
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var channelTask: Task<Void, Never>?
    @ObservationIgnored private var known: [String: [Suggestion]] = [:]
    @ObservationIgnored private var knownChannels: [String: [Channel]] = [:]
    /// Words that are in the field because they were searched for, not because somebody is typing them.
    @ObservationIgnored private var settled = ""

    var isEmpty: Bool { words.isEmpty && channels.isEmpty }

    /// The words in the field have changed under the user's hands.
    func type(_ text: String) {
        if case .words(let s) = marked, s.words == text { return }
        guard isOn, text != settled, case .words(let wanted) = Finder.meaning(text) else { close(); return }
        settled = ""
        guard wanted != typed || !isOpen else {
            // Back at what was typed. On a channel's line the field shows just that.
            if case .words = marked { marked = nil }
            return
        }
        marked = nil
        typed = wanted
        isOpen = true
        task?.cancel()
        channelTask?.cancel()
        let mine = followed().filter { Self.fits($0.name, wanted) }
        channels = Array((mine + (knownChannels[wanted.lowercased()] ?? [])).uniqued().prefix(3))
        if let hit = known[wanted.lowercased()] { words = hit } else {
            // The old lines stay until the new ones are there, so nothing flickers.
            task = Task {
                try? await Task.sleep(for: .milliseconds(70))
                guard !Task.isCancelled, let found = await ask(wanted), !Task.isCancelled else { return }
                if known.count > 80 { known = [:] }
                known[wanted.lowercased()] = found
                words = found
            }
        }
        guard wanted.count > 2, knownChannels[wanted.lowercased()] == nil else { return }
        channelTask = Task {
            // The engine has to be started for it, so not at every letter.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            let found = await findChannels(wanted)
            guard !Task.isCancelled else { return }
            if knownChannels.count > 40 { knownChannels = [:] }
            if !found.isEmpty { knownChannels[wanted.lowercased()] = Array(found.prefix(3)) }
            channels = Array((mine + found).uniqued().prefix(3))
        }
    }

    /// The words are being searched for, or the field is not about words any more.
    func close(settled text: String? = nil) {
        if let text { settled = text }
        task?.cancel()
        channelTask?.cancel()
        isOpen = false
        marked = nil
        typed = ""
        words = []
        channels = []
        shown = []
    }

    /// Up and down in the list, and out of it back to what was typed. Gives the words for the field.
    func move(_ step: Int) -> String? {
        guard isOpen, !shown.isEmpty else { return nil }
        let now = marked.flatMap { shown.firstIndex(of: $0) } ?? (step > 0 ? -1 : shown.count)
        let next = now + step
        marked = shown.indices.contains(next) ? shown[next] : nil
        if case .words(let s) = marked { return s.words }
        return typed
    }

    /// Any word of the name begins like what was typed.
    static func fits(_ name: String, _ typed: String) -> Bool {
        let how: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .anchored]
        return name.range(of: typed, options: how) != nil || name.split(separator: " ").contains { $0.range(of: typed, options: how) != nil }
    }

    /// Remembers nothing between two questions: no cookies, no cache on disk.
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 5
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        return URLSession(configuration: c)
    }()

    /// nil when YouTube can't be reached; the search itself will say so.
    static func askYouTube(_ words: String) async -> [Suggestion]? {
        guard let link = Suggestion.link(words, language: Localizer.shared.code, country: Locale.current.region?.identifier),
              let (data, answer) = try? await session.data(from: link), (answer as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return Suggestion.read(data)
    }
}

/// The channels in the window where one is added. They come while the name is being typed; the engine finds them by half a name too.
@MainActor @Observable
final class ChannelPicker {
    /// nil until there is a first answer.
    private(set) var found: [Channel]?
    private(set) var isAsking = false
    private(set) var problem: String?
    /// The line reached with the arrow keys.
    private(set) var marked: Channel?
    /// The words that led to `found`.
    private(set) var answered = ""

    @ObservationIgnored var find: (String) async throws -> [Channel] = { _ in [] }
    /// How the answer to these words goes on behind the channels that are there.
    @ObservationIgnored var older: ((_ words: String, _ after: [Channel]) -> LongList<Channel>)?
    private(set) var tail: LongList<Channel>?
    /// The engine has to be started for every question, so not at every letter.
    @ObservationIgnored var rest = Duration.milliseconds(350)
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var asked = ""
    @ObservationIgnored private var started = false
    @ObservationIgnored private var known: [String: [Channel]] = [:]

    /// The field has changed. Without `live` only a pasted link is looked at before the user says so.
    func type(_ text: String, before old: String, live: Bool) {
        switch Finder.meaning(text) {
        case .nothing: stop()
        case .words(let words):
            if live, words.count > 1 { ask(words, after: rest) } else { pause() }
        // A link that came in one piece was pasted. One written by hand leads nowhere until it is whole.
        case .link, .links:
            if text.count > old.count + 8 { ask(text.trimmed, after: .zero) } else { pause() }
        }
    }

    /// Return, or the button.
    func now(_ text: String) {
        if !text.trimmed.isEmpty { ask(text.trimmed, after: .zero) }
    }

    private func ask(_ text: String, after rest: Duration) {
        // Capital letters mean something in a link only.
        let isLink = if case .words = Finder.meaning(text) { false } else { true }
        let key = isLink ? text : text.lowercased()
        if key == asked, problem == nil, !isAsking || started || rest > .zero { return }
        pause()
        tail?.stop()
        problem = nil
        marked = nil
        asked = key
        if let hit = known[key] {
            tail = nil
            found = hit
            answered = text
            if isLink { marked = hit.first }
            return
        }
        isAsking = true
        // The old lines stay until the new ones are there, so nothing flickers.
        task = Task {
            if rest > .zero { try? await Task.sleep(for: rest) }
            guard !Task.isCancelled else { return }
            started = true
            do {
                let all = try await find(text).uniqued()
                guard !Task.isCancelled else { return }
                if known.count > 40 { known = [:] }
                if !all.isEmpty { known[key] = all }
                tail = nil
                found = all
                answered = text
                // A link leads to one channel: Return follows it.
                marked = isLink ? all.first : nil
            } catch {
                guard !Task.isCancelled else { return }
                problem = error.localizedDescription
            }
            isAsking = false
        }
    }

    /// The end of the list comes into sight.
    func more(again: Bool = false) {
        guard !isAsking, problem == nil, let found, found.count >= 8, case .words = Finder.meaning(answered), let older else { return }
        let list = tail ?? older(answered, found)
        if tail == nil {
            tail = list
            let key = answered.lowercased()
            list.came = { [weak self, weak list] new in
                guard let self, let list, tail === list else { return }
                self.found = ((self.found ?? []) + new).uniqued()
                known[key] = self.found
            }
        }
        list.more(again: again)
    }

    /// Nothing more is asked; what is there stays.
    private func pause() {
        task?.cancel()
        isAsking = false
        started = false
        asked = ""
    }

    func stop() {
        pause()
        tail?.stop()
        tail = nil
        found = nil
        problem = nil
        marked = nil
        answered = ""
    }

    /// Up and down in the list, and out of it back to the field.
    func move(_ step: Int) -> Bool {
        guard problem == nil, let found, !found.isEmpty else { return false }
        let next = (marked.flatMap { found.firstIndex(of: $0) } ?? (step > 0 ? -1 : found.count)) + step
        marked = found.indices.contains(next) ? found[next] : nil
        return true
    }
}

private extension Array where Element == Channel {
    @MainActor func uniqued() -> [Channel] {
        var out: [Channel] = []
        for c in self where !out.contains(where: { ChannelStore.same($0.link, c.link) }) { out.append(c) }
        return out
    }
}
