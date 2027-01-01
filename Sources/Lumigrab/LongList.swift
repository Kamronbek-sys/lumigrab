import Foundation
import Observation

/// What the end of a list shows: that more is on its way, that there is no more, or what went wrong.
struct ListTail: Equatable {
    var isBusy = false
    var hasEnded = false
    var error: String?
}

/// Reads a list of a site page by page. The engine writes one line for each video and waits while nobody reads,
/// so a page is asked for only when it is needed, and only once.
final class PageReader: @unchecked Sendable {
    /// How many lines are taken at a time. YouTube sends about 20 in one page.
    static let step = 24
    /// Nobody has scrolled for so long: the engine ends, and begins again at the same place when it is needed.
    nonisolated(unsafe) static var patience = 180.0
    /// So many pages have been read by all lists together.
    nonisolated(unsafe) fileprivate static var turn = 0

    private let process = Process()
    private let out = Pipe(), err = Pipe()
    private let queue = DispatchQueue(label: "lumigrab.pages")
    private let errors = LockedData()
    private let gone = DispatchSemaphore(value: 0)
    private var buffer = Data()
    private var isOver = false
    private var isLeft = false

    private let signedIn: Bool, own: Bool

    /// `left`: the engine has ended, and whether it had read everything.
    init(_ exe: URL, _ args: [String], environment: [String: String], left: (@Sendable (Bool) -> Void)? = nil) throws {
        signedIn = args.contains("--cookies")
        own = [Shelf.later, .liked].contains { $0.link == args.last }
        process.executableURL = exe
        process.arguments = args
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = err
        process.terminationHandler = { [gone] p in
            gone.signal()
            left?(p.terminationReason == .exit && p.terminationStatus == 0)
        }
        err.fileHandleForReading.readabilityHandler = { [errors] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { errors.append(d) }
        }
        do { try process.run() } catch {
            err.fileHandleForReading.readabilityHandler = nil
            throw error
        }
    }

    deinit { stop() }

    /// The next lines, at most `count`, or as many as came in one go. None: that was all.
    func next(_ count: Int) async throws -> [Data] {
        try await withCheckedThrowingContinuation { done in
            queue.async { done.resume(with: Result { try self.read(count) }) }
        }
    }

    /// The engine must not wait for ever for somebody who has gone on to something else.
    func stop() { if process.isRunning { process.terminate() } }

    private func read(_ count: Int) throws -> [Data] {
        let from = out.fileHandleForReading.fileDescriptor
        var lines: [Data] = [], bytes = [UInt8](repeating: 0, count: 1 << 16)
        while lines.count < count {
            if let cut = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[buffer.startIndex..<cut])
                buffer = Data(buffer[(cut + 1)...])
                if !line.isEmpty { lines.append(line) }
                continue
            }
            if isOver { break }
            // A page comes in one go. It is shown at once and doesn't wait for the one after it.
            if lines.count >= count / 2 {
                var p = pollfd(fd: from, events: Int16(POLLIN), revents: 0)
                if poll(&p, 1, 120) == 0 { break }
            }
            let n = Darwin.read(from, &bytes, bytes.count)
            if n > 0 { buffer.append(contentsOf: bytes[0..<n]) }
            else if n == 0 || errno != EINTR { isOver = true }
        }
        if lines.isEmpty, isOver, !isLeft {
            gone.wait()
            isLeft = true
            if process.terminationReason == .exit, process.terminationStatus != 0 {
                throw AppModel.EngineError(text: YTDLP.friendlyError(String(decoding: errors.value, as: UTF8.self), signedIn: signedIn, own: own))
            }
        }
        return lines
    }
}

/// A list without an end, as on the sites themselves: the next videos come while it is scrolled.
@MainActor @Observable
final class LongList<Item: Identifiable> {
    /// What was there before this list began.
    let before: [Item]
    /// Everything that has come so far.
    private(set) var items: [Item] = []
    /// For each of them the page it came with, counted over all lists.
    @ObservationIgnored private(set) var turns: [Int] = []
    private(set) var isBusy = false
    private(set) var hasEnded = false
    private(set) var error: String?
    var tail: ListTail { ListTail(isBusy: isBusy, hasEnded: hasEnded, error: error) }

    /// The short way to the next ones; nil: there are no more. Once it leads nowhere, the engine goes on behind what it has brought.
    @ObservationIgnored private var straight: (() async throws -> [Item]?)?
    @ObservationIgnored private var brought = 0
    /// Starts the engine behind so many videos.
    @ObservationIgnored private let open: (Int) throws -> PageReader
    @ObservationIgnored private let read: (Data) -> Item?
    /// Or somebody else brings the next ones; nil: there are no more.
    @ObservationIgnored private let bring: (() async throws -> [Item]?)?
    /// Tells what is new, also when that is nothing.
    @ObservationIgnored var came: ([Item]) -> Void = { _ in }
    @ObservationIgnored private var passed: Int
    @ObservationIgnored private var known: Set<Item.ID>
    @ObservationIgnored private var reader: PageReader?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var rest: Task<Void, Never>?

    /// `after`: what is on the screen already. `but`: something that isn't wanted in this list.
    init(after: [Item] = [], but: Item? = nil, read: @escaping (Data) -> Item?, straight: (() async throws -> [Item]?)? = nil, open: @escaping (Int) throws -> PageReader) {
        self.straight = straight
        self.open = open
        self.read = read
        bring = nil
        before = after
        known = Set(after.map(\.id))
        if let but { known.insert(but.id) }
        // A few are read twice: one of them may have been taken away in the meantime.
        passed = max(after.count - 3, 0)
    }

    init(bring: @escaping () async throws -> [Item]?) {
        self.bring = bring
        open = { _ in throw CancellationError() }
        read = { _ in nil }
        before = []
        known = []
        passed = 0
    }

    /// `again`: somebody has pressed “Try Again”. Scrolling alone doesn't repeat what went wrong.
    func more(again: Bool = false) {
        guard !isBusy, !hasEnded, error == nil || again else { return }
        isBusy = true
        error = nil
        rest?.cancel()
        task = Task {
            var new: [Item] = []
            do {
                // A page may hold nothing that isn't there already.
                while let bring, new.isEmpty, !hasEnded {
                    let some = try await bring()
                    if Task.isCancelled { return }
                    if some == nil { hasEnded = true }
                    new = (some ?? []).filter { known.insert($0.id).inserted }
                }
                while let way = straight, new.isEmpty, !hasEnded {
                    do {
                        let some = try await way()
                        if Task.isCancelled { return }
                        if some == nil { hasEnded = true }
                        brought += some?.count ?? 0
                        new = (some ?? []).filter { known.insert($0.id).inserted }
                    } catch is YouTubeLine.Strange {
                        straight = nil
                        passed = max(passed, brought - 3)
                    }
                }
                let r = try bring == nil && straight == nil ? reader ?? open(passed) : nil
                reader = r
                while let r, new.isEmpty, !hasEnded {
                    let lines = try await r.next(PageReader.step)
                    if Task.isCancelled { return }
                    passed += lines.count
                    if lines.isEmpty { hasEnded = true; reader = nil }
                    new = lines.compactMap(read).filter { known.insert($0.id).inserted }
                }
            } catch {
                if Task.isCancelled { return }
                reader = nil
                self.error = error.localizedDescription
            }
            isBusy = false
            PageReader.turn += 1
            turns += new.map { _ in PageReader.turn }
            items += new
            came(new)
            rest = Task {
                try? await Task.sleep(for: .seconds(PageReader.patience))
                if !Task.isCancelled { stop() }
            }
        }
    }

    /// What has come stays, and `more` goes on from there.
    func stop() {
        task?.cancel()
        rest?.cancel()
        reader?.stop()
        reader = nil
        isBusy = false
    }
}
