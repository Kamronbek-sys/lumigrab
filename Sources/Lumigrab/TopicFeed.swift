import Foundation

/// The videos of a topic, in all languages, as one list with the newest on top.
///
/// YouTube's search doesn't put its results in order by date (it takes the wish and doesn't follow it), but it can be asked for
/// what isn't older than a week, a month, a year. So the newest come first as a whole and are put in order here, then the next
/// older ones, and at the end everything else there is, as far as somebody scrolls.
@MainActor final class TopicFeed {
    struct Window: Equatable {
        let mark: String
        let days: Double
        static let day = Window(mark: "EgQIAhAB", days: 1), week = Window(mark: "EgQIAxAB", days: 7), month = Window(mark: "EgQIBBAB", days: 31),
                   year = Window(mark: "EgQIBRAB", days: 366), any = Window(mark: "EgIQAQ==", days: .infinity)
    }

    /// A video with its place in its own search, and which of the searches that was.
    struct Found {
        let video: FoundVideo
        var place = 0
        var order = 0
    }

    /// Looks at the pages, all of them from one place to another.
    typealias Look = (_ pages: [String], _ places: ClosedRange<Int>) async throws -> [Found]

    private let searches: [String]
    private let windows: [Window]
    private let look: Look
    private var step = 0
    /// Newer than what is on the screen already: they wait, so that the order there stays.
    private var late: [Found] = []

    init(_ searches: [String], daily: Bool, look: @escaping Look) {
        self.searches = searches
        windows = (daily ? [.day] : []) + [.week, .month, .year, .any]
        self.look = look
    }

    /// The next videos; an empty list only means that this stretch had none. Nil: that was all.
    func next() async throws -> [FoundVideo]? {
        let last = windows.count - 1, n = min(step, last), w = windows[n], deep = step - last
        let places = n == last ? deep * 60 + 1 ... deep * 60 + 60 : 1 ... (n == 0 ? 20 : 40)
        var found = try await look(searches.map { Finder.results($0, w.mark) }, places)
        try Task.checkCancellation()
        step += 1
        if n == last {
            guard !found.isEmpty || !late.isEmpty else { return nil }
            found += late
            late = []
        } else if n > 0 {
            let floor = windows[n - 1].days * 24
            late += found.filter { Self.hours($0.video) < floor }
            found.removeAll { Self.hours($0.video) < floor }
        }
        return Self.inOrder(found).map(\.video)
    }

    private static func hours(_ v: FoundVideo, _ now: Date = Date()) -> Double { v.date.map { max(0, now.timeIntervalSince($0) / 3600) } ?? .infinity }

    /// The newest first. YouTube tells the age roughly ("3 days ago"): among those of the same age the best of every language come first.
    static func inOrder(_ all: [Found], now: Date = Date()) -> [Found] {
        func age(_ v: FoundVideo) -> Double { let h = hours(v, now); return h < 24 ? h.rounded(.down) : h.isFinite ? (h / 24).rounded(.down) * 24 : h }
        return all.map { (age($0.video), $0) }.sorted { a, b in a.0 != b.0 ? a.0 < b.0 : (a.1.place, a.1.order) < (b.1.place, b.1.order) }.map(\.1)
    }

    /// So many engines at the same time. Each goes through its pages one after another; starting one takes longer than a page.
    nonisolated static let engines = 6

    /// Asks the engine. A page that can't be read is left out as long as there are others.
    nonisolated static func ask(_ exe: URL, _ searches: [String], _ pages: [String], _ places: ClosedRange<Int>) async throws -> [Found] {
        let n = min(engines, pages.count)
        return try await withThrowingTaskGroup(of: Result<[Found], Error>.self) { group in
            for g in 0..<n {
                let mine = stride(from: g, to: pages.count, by: n).map { pages[$0] }
                group.addTask {
                    do {
                        let r = try PageReader(exe, Finder.manyArgs(mine, places), environment: ToolLocator.environment)
                        return try await withTaskCancellationHandler {
                            var all: [Found] = []
                            do {
                                while case let lines = try await r.next(200), !lines.isEmpty { all += lines.compactMap { found($0, searches) } }
                            } catch { if all.isEmpty { throw error } }
                            return .success(all)
                        } onCancel: { r.stop() }
                    } catch { return .failure(error) }
                }
            }
            var all: [Found] = [], problem: Error?
            for try await r in group {
                switch r {
                case .success(let some): all += some
                case .failure(let e): problem = problem ?? e
                }
            }
            if all.isEmpty, let problem { throw problem }
            return all
        }
    }

    /// So many questions at the same time, all over one connection.
    nonisolated static let questions = 10
    /// Once most languages have answered, the last ones are waited for so long, in seconds.
    nonisolated(unsafe) static var patience = 4.0

    /// The short way: YouTube is asked for all pages at once. What it has told is kept, so that the next places don't begin from the front.
    final class Straight: @unchecked Sendable {
        private final class Search: @unchecked Sendable {
            let pages: YouTubeLine.Pages
            var found: [Found] = [], hasEnded = false
            init(_ p: YouTubeLine.Pages) { pages = p }

            func look(_ places: ClosedRange<Int>, _ order: Int) async throws -> [Found] {
                while found.count < places.upperBound, !hasEnded {
                    guard let p = try await pages.more() else { hasEnded = true; break }
                    for var v in p.videos {
                        // What is on right now has no date yet, and nothing is newer.
                        if v.date == nil, p.live.contains(v.key) { v.date = Date() }
                        found.append(Found(video: v, place: found.count + 1, order: order))
                    }
                }
                return Array(found.dropFirst(places.lowerBound - 1).prefix(places.count))
            }
        }
        private let lock = NSLock()
        private var known: [String: Search] = [:]

        private func search(_ page: String) -> Search? {
            lock.withLock {
                if let s = known[page] { return s }
                known[page] = YouTubeLine.Pages(page).map(Search.init)
                return known[page]
            }
        }

        /// Throws `Strange` when the engine has to do it.
        func look(_ pages: [String], _ places: ClosedRange<Int>) async throws -> [Found] {
            let all = pages.compactMap(search)
            guard all.count == pages.count else { throw YouTubeLine.Strange() }
            return try await withThrowingTaskGroup(of: Result<[Found], Error>?.self) { group in
                func ask(_ n: Int) { group.addTask { do { return .success(try await all[n].look(places, n)) } catch { return .failure(error) } } }
                var next = 0, answers = 0, found: [Found] = [], problem: Error?, good = 0
                while next < min(questions, all.count) { ask(next); next += 1 }
                while answers < all.count, let r = try await group.next() {
                    guard let r else { break }   // the time is up
                    answers += 1
                    switch r {
                    case .success(let some): found += some; good += 1
                    case .failure(let e): if problem == nil || !(e is YouTubeLine.Strange) { problem = e }
                    }
                    if next < all.count { ask(next); next += 1 }
                    if good == max(1, all.count * 2 / 3), answers < all.count { group.addTask { try? await Task.sleep(for: .seconds(patience)); return nil } }
                }
                group.cancelAll()
                try Task.checkCancellation()
                if good == 0, let problem { throw problem }
                return found
            }
        }
    }

    nonisolated static func found(_ line: Data, _ searches: [String]) -> Found? {
        guard let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], var v = FoundVideo(entry: d) else { return nil }
        // What is on right now has no date yet, and nothing is newer.
        if v.date == nil, d["live_status"] as? String == "is_live" { v.date = Date() }
        return Found(video: v, place: (d["playlist_index"] as? NSNumber)?.intValue ?? 0, order: (d["playlist"] as? String).flatMap(searches.firstIndex) ?? searches.count)
    }
}
