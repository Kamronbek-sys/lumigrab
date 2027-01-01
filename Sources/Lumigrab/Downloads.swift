import AppKit
import Foundation
import Network
import Observation

/// What the finished file should contain, worked out from the analysis before downloading.
struct DownloadExpectation: Codable, Hashable {
    var video = true
    var audio = true
    /// true = the result must be HDR, false = SDR, nil = unknown (playlists, no analysis).
    var hdr: Bool? = nil
    var duration: Double? = nil
}

/// Watches the Mac's network connection.
@MainActor @Observable
final class NetworkMonitor {
    static let shared = NetworkMonitor()
    private(set) var isOnline = true
    @ObservationIgnored var onChange: ((Bool) -> Void)?
    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.update(online) } }
        }
        monitor.start(queue: DispatchQueue(label: "lumigrab.network"))
    }

    private func update(_ online: Bool) {
        guard online != isOnline else { return }
        isOnline = online
        onChange?(online)
    }
}

@MainActor @Observable
final class DownloadTask: Identifiable {
    enum Status: String, Codable, Equatable {
        case queued, downloading, processing, converting, paused, waiting, done, failed, cancelled
    }

    let id: UUID
    let url: String
    var title: String
    let thumbnail: URL?
    let summary: String
    let options: DownloadOptions
    let manualSpec: String?
    let isPlaylist: Bool
    /// format id → has video, to label streams while downloading.
    let formatKinds: [String: Bool]
    let expect: DownloadExpectation
    /// The videos picked from a playlist; nil = all of them.
    let pick: PlaylistPick?

    var status: Status = .queued
    var progress = 0.0
    var indeterminate = true
    var stage = L("queued")
    var speed = ""
    /// The same in bytes a second, for the sum of all.
    @ObservationIgnored var rate = 0.0
    var eta = ""
    var sizeText = ""
    var playlistText = ""
    var currentItem = ""
    var errorMessage: String?
    var warning: String?
    var outputFiles: [URL] = []
    var log: [String] = []
    /// What the finished files really contain (read with ffprobe).
    var media: [FileMedia] = []
    /// HDR type confirmed in the finished file.
    var hdrVerified: String?
    /// Neutral information ("continued from 45 MB", "file already existed").
    var note: String?
    /// When a download waiting for the network is tried again.
    var retryAt: Date?

    @ObservationIgnored var runner: StreamingProcess?
    /// The run under way uses the YouTube account signed in inside the app.
    @ObservationIgnored var usesAccount = false
    /// YouTube doesn't give this video to somebody it doesn't know.
    @ObservationIgnored var needsAccount = false
    var asksAlone: Bool { !needsAccount && pick == nil && YTDLP.asksAlone(url, playlist: isPlaylist) }
    @ObservationIgnored var cancelRequested = false
    @ObservationIgnored var pauseRequested = false
    /// Files the engine writes to ("Destination:" lines); used to remove leftovers on cancel.
    @ObservationIgnored var partials: [String] = []
    @ObservationIgnored var lastError: String?
    @ObservationIgnored var streamIndex = 0
    @ObservationIgnored var retryCount = 0
    @ObservationIgnored var retryToken = UUID()
    @ObservationIgnored var runCount = 0
    @ObservationIgnored var freshStart = false
    @ObservationIgnored var integrityRetried = false
    @ObservationIgnored var existingFile = false
    /// Finished files that were there before this download: they belong to the user and are never cleaned up.
    @ObservationIgnored var foundFiles: Set<String> = []
    /// Leave out playlist videos that are already saved (when the list wasn't shown to choose from).
    @ObservationIgnored var skipsDownloaded = false
    @ObservationIgnored var skippedCount = 0
    /// Playlist videos the engine has reached in this run.
    @ObservationIgnored var itemsReached = 0
    @ObservationIgnored var lastLineWasItem = false
    /// History key of the video in each saved file (path → key); follows the file through conversions.
    @ObservationIgnored var videoKeys: [String: String] = [:]
    /// Where the picture can be read from, to find a clean frame to start a part at.
    @ObservationIgnored var picture: StreamLink?
    /// The clean frame that was found; later runs start at the same place.
    @ObservationIgnored var cutFrom: Double?
    /// Set while that frame is being looked for.
    @ObservationIgnored var seeking: UUID?
    /// Analysis saved when the task was created; used for the first run only.
    @ObservationIgnored var infoJSON: URL?
    /// The device it was asked for with one click.
    @ObservationIgnored var destination: Destination?
    /// A file on this Mac to convert: nothing is downloaded then.
    @ObservationIgnored var source: URL?
    /// The history key of the video in that file.
    @ObservationIgnored var sourceKey: String?
    /// Doesn't wait for the night: the user started it, or it was under way already.
    @ObservationIgnored var startsNow = false
    /// The same video, however its link is written.
    @ObservationIgnored private(set) lazy var key = FoundVideo.key(of: url)

    init(url: String, title: String, thumbnail: URL?, summary: String, options: DownloadOptions,
         manualSpec: String?, isPlaylist: Bool, formatKinds: [String: Bool],
         expect: DownloadExpectation = DownloadExpectation(), id: UUID = UUID(), pick: PlaylistPick? = nil) {
        self.id = id
        self.pick = pick
        self.expect = expect
        self.url = url
        self.title = title
        self.thumbnail = thumbnail
        self.summary = summary
        self.options = options
        self.manualSpec = manualSpec
        self.isPlaylist = isPlaylist
        self.formatKinds = formatKinds
    }

    var isActive: Bool { [.downloading, .processing, .converting].contains(status) }
    var isFinished: Bool { [.done, .failed, .cancelled].contains(status) }
    /// Downloading can be paused and continued later from the same point.
    var canPause: Bool { [.queued, .downloading, .processing, .waiting].contains(status) && !pauseRequested && !cancelRequested }

    /// The app has turned `file` into `new`. Without `new` the conversion failed: the file isn't what was asked for.
    func converted(_ file: URL, to new: URL?) {
        guard let key = videoKeys.removeValue(forKey: file.path), let new else { return }
        videoKeys[new.path] = key
    }

    func appendLog(_ line: String) {
        log.append(line)
        if log.count > 400 { log.removeFirst(log.count - 400) }
    }

    /// What the engine said in its last run. Without the order it was given: that has words like "--socket-timeout" in it,
    /// and a video that is gone would look like a broken connection.
    var answer: ArraySlice<String> { log.suffix(from: (log.lastIndex { $0.hasPrefix("▶") } ?? -1) + 1) }

    func resetForRetry() {
        status = .queued; progress = 0; indeterminate = true; stage = L("queued")
        speed = ""; eta = ""; sizeText = ""; playlistText = ""; currentItem = ""
        errorMessage = nil; warning = nil; outputFiles = []; media = []; hdrVerified = nil; note = nil; retryAt = nil
        cancelRequested = false; pauseRequested = false; lastError = nil; streamIndex = 0
        retryCount = 0; retryToken = UUID(); freshStart = false; integrityRetried = false; existingFile = false
    }
}

@MainActor @Observable
final class DownloadManager {
    var tasks: [DownloadTask] = []
    @ObservationIgnored var tools = Tools()
    @ObservationIgnored var maxConcurrent = 2
    /// Bytes per second for each download that starts or continues from now on; 0 = no limit.
    @ObservationIgnored var speedLimit = 0
    /// Browser whose cookies are used from the next start on: after "confirm you're not a bot" the user picks one
    /// in the settings and starts the same download again.
    @ObservationIgnored var cookies = CookieBrowser.none
    @ObservationIgnored var account: YouTubeAccount?
    @ObservationIgnored let history: DownloadHistory
    @ObservationIgnored var onHistoryChange: (() -> Void)?
    @ObservationIgnored let keepAwake = KeepAwake()
    /// The queue waits for two o'clock at night.
    var nightOnly = false {
        didSet {
            guard nightOnly != oldValue else { return }
            nightOpen = false
            armNight()
            pump()
        }
    }
    /// The night's work has begun; it goes on until the queue is empty, also into the morning.
    @ObservationIgnored private var nightOpen = false
    @ObservationIgnored private var nightTimer: Timer?
    /// The tests have a clock of their own.
    @ObservationIgnored var now: () -> Date = Date.init
    /// What to do once everything is downloaded. For this time only, so it is never a surprise on another day.
    var afterAll = AfterAll.nothing
    @ObservationIgnored var onAllDone: ((AfterAll) -> Void)?
    /// One download is through, well or not.
    @ObservationIgnored var onEnd: ((DownloadTask) -> Void)?
    @ObservationIgnored var onNetwork: ((_ online: Bool) -> Void)?

    init(history: DownloadHistory? = nil) {
        self.history = history ?? DownloadHistory(store: Self.persistenceAvailable ? Self.historyFile : nil)
        NetworkMonitor.shared.onChange = { [weak self] online in self?.networkChanged(online) }
    }

    var activeCount: Int { tasks.filter(\.isActive).count }
    var hasFinished: Bool { tasks.contains(where: \.isFinished) }
    var hasPausable: Bool { tasks.contains(where: \.canPause) }
    var hasPaused: Bool { tasks.contains { $0.status == .paused } }
    /// In the order they are worked on: under way, waiting for their turn, then the ones that need the user.
    var open: [DownloadTask] {
        func rank(_ t: DownloadTask) -> Int {
            switch t.status {
            case .downloading, .processing, .converting: 0
            case .waiting: 1
            case .queued: 2
            case .paused: 3
            default: 4
            }
        }
        return tasks.reversed().filter { $0.status != .done && $0.status != .cancelled }.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
    var closed: [DownloadTask] { tasks.filter { $0.status == .done || $0.status == .cancelled } }
    /// The unfinished (or failed) download of a video.
    func job(_ key: String) -> DownloadTask? { tasks.first { $0.key == key && $0.status != .done && $0.status != .cancelled && $0.source == nil } }

    func enqueue(_ t: DownloadTask) {
        tasks.insert(t, at: 0)
        pump()
    }

    func pump() {
        let open = !nightOnly || isNightOpen()
        var running = activeCount
        for t in tasks.reversed() where t.status == .queued && running < maxConcurrent && (open || t.startsNow) {
            start(t)
            running += 1
        }
        queueChanged()
    }

    /// The next one in the queue.
    func moveToFront(_ t: DownloadTask) {
        guard t.status == .queued, let i = tasks.firstIndex(where: { $0.id == t.id }) else { return }
        // The oldest is started first, and it is the last in the list.
        tasks.append(tasks.remove(at: i))
        save()
    }

    /// At once, even if as many as allowed are running already or the queue waits for the night.
    func startNow(_ t: DownloadTask) {
        t.startsNow = true
        switch t.status {
        case .queued:
            start(t)
            queueChanged()
        case .paused, .waiting: resume(t)
        default: break
        }
    }

    // MARK: At night

    enum AfterAll: String, CaseIterable, Identifiable { case nothing, sleep, quit; var id: String { rawValue } }
    static let nightHours = 2..<6

    static func isNight(_ d: Date, _ calendar: Calendar = .current) -> Bool { nightHours.contains(calendar.component(.hour, from: d)) }

    static func nextNight(after d: Date, _ calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: d, matching: DateComponents(hour: nightHours.lowerBound, minute: 0), matchingPolicy: .nextTime) ?? d.addingTimeInterval(24 * 3600)
    }

    private func isNightOpen() -> Bool {
        if Self.isNight(now()) { nightOpen = true }
        else if nightOpen, !tasks.contains(where: { $0.isActive || $0.status == .queued || $0.status == .waiting }) { nightOpen = false }
        return nightOpen
    }

    private func armNight() {
        nightTimer?.invalidate()
        nightTimer = nil
        guard nightOnly else { return }
        // Goes off right after waking up if the Mac slept through it.
        let timer = Timer(fire: Self.nextNight(after: now()), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.pump()
                self?.armNight()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        nightTimer = timer
    }

    /// The last one is through, well or not.
    private func checkAllDone() {
        guard afterAll != .nothing, !tasks.contains(where: { $0.isActive || $0.status == .queued || $0.status == .waiting }) else { return }
        let what = afterAll
        afterAll = .nothing
        onAllDone?(what)
    }

    func cancel(_ t: DownloadTask) {
        t.cancelRequested = true
        if let r = t.runner {
            t.stage = L("st.stopping")
            r.stop()
        } else if [.queued, .paused, .waiting].contains(t.status) || t.seeking != nil {
            t.seeking = nil
            t.retryToken = UUID()
            cleanupPartials(t)
            t.status = .cancelled
            t.stage = L("cancelled")
            t.speed = ""
            t.eta = ""
            pump()
        }
    }

    // MARK: Pause / resume

    /// Stops the engine but keeps the partly downloaded data, so `resume` continues from the same point.
    func pause(_ t: DownloadTask) {
        guard t.canPause else { return }
        if t.status == .queued || t.status == .waiting || t.seeking != nil {
            setPaused(t)
            pump()
        } else if let r = t.runner {
            t.pauseRequested = true
            t.stage = L("st.pausing")
            r.stop()
        }
    }

    func resume(_ t: DownloadTask) {
        guard t.status == .paused || t.status == .waiting else { return }
        t.retryToken = UUID()
        t.retryAt = nil
        t.status = .queued
        t.stage = L("queued")
        t.startsNow = true
        pump()
    }

    func pauseAll() { tasks.forEach { pause($0) } }
    func resumeAll() { tasks.reversed().forEach { resume($0) } }

    private func setPaused(_ t: DownloadTask) {
        t.pauseRequested = false
        t.seeking = nil
        t.retryToken = UUID()
        t.retryAt = nil
        t.status = .paused
        t.stage = L("paused")
        t.indeterminate = false
        t.speed = ""
        t.eta = ""
    }

    /// Before quitting: pause everything that is running and wait (briefly) for the engine to stop.
    func suspendAll(then done: @escaping @MainActor () -> Void) {
        var runners: [StreamingProcess] = []
        for t in tasks where t.isActive || t.status == .queued || t.status == .waiting {
            if let r = t.runner { runners.append(r); r.stop() }
            setPaused(t)
            t.pauseRequested = t.runner != nil
        }
        queueChanged()
        let deadline = Date().addingTimeInterval(4.5)
        func check() {
            if runners.allSatisfy({ !$0.isRunning }) || Date() > deadline {
                save()
                done()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated { check() } }
            }
        }
        check()
    }

    func retry(_ t: DownloadTask) {
        guard t.isFinished else { return }
        // Downloading a finished playlist again means all of it.
        if t.status == .done { t.skipsDownloaded = false }
        t.resetForRetry()
        t.startsNow = true
        pump()
    }

    func remove(_ t: DownloadTask) {
        if !t.isFinished { cancel(t) }
        tasks.removeAll { $0.id == t.id }
        queueChanged()
    }

    func clearFinished() {
        tasks.removeAll(where: \.isFinished)
        queueChanged()
    }

    private func queueChanged() {
        updateKeepAwake()
        save()
    }

    /// Awake while something is downloading or converting, and between retries. Not while the network is gone:
    /// that can take all night.
    private func updateKeepAwake() {
        keepAwake.set(tasks.contains { $0.isActive || ($0.status == .waiting && NetworkMonitor.shared.isOnline) || ($0.status == .queued && nightOnly) })
    }

    /// Removes the engine's partial files (".part", ".ytdl" and unmerged ".f123." streams).
    private func cleanupPartials(_ t: DownloadTask) {
        let fm = FileManager.default
        for path in t.partials {
            let u = URL(fileURLWithPath: path)
            let dir = u.deletingLastPathComponent()
            let name = u.lastPathComponent
            for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
            where f.hasPrefix(name + ".part") || f == name + ".ytdl" {
                try? fm.removeItem(at: dir.appendingPathComponent(f))
            }
            if name.range(of: "\\.f[0-9A-Za-z_-]+\\.[A-Za-z0-9]+$", options: .regularExpression) != nil,
               !t.outputFiles.contains(u) {
                try? fm.removeItem(at: u)
            }
        }
        t.partials = []
    }

    // MARK: Network loss: wait, then continue from the same byte

    private static let maxOnlineRetries = 10

    /// Puts a failed run on hold and tries again later. Returns false when it's time to give up.
    @discardableResult
    private func scheduleRetry(_ t: DownloadTask, kind: YTDLP.FailureKind) -> Bool {
        let online = NetworkMonitor.shared.isOnline
        if online {
            // Offline time doesn't count; repeated failures with a working connection do.
            guard t.retryCount < (kind == .server ? 4 : Self.maxOnlineRetries) else { return false }
            t.retryCount += 1
        }
        let delay = online ? min(5 * pow(2, Double(t.retryCount - 1)), 60) : 30
        t.status = .waiting
        t.startsNow = true
        t.speed = ""
        t.eta = ""
        t.indeterminate = false
        t.stage = online ? L("st.retry", "\(t.retryCount)") : L("st.waitNet")
        t.retryAt = Date().addingTimeInterval(delay)
        let token = UUID()
        t.retryToken = token
        t.appendLog("↻ " + (online ? "retry \(t.retryCount) in \(Int(delay)) s" : "offline, waiting for the network"))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak t] in
            MainActor.assumeIsolated {
                guard let self, let t, t.status == .waiting, t.retryToken == token else { return }
                self.retryWaiting(t)
            }
        }
        pump()
        return true
    }

    private func retryWaiting(_ t: DownloadTask) {
        guard t.status == .waiting else { return }
        if !NetworkMonitor.shared.isOnline {
            scheduleRetry(t, kind: .network)   // still offline: look again later
            return
        }
        t.retryAt = nil
        t.status = .queued
        t.stage = L("st.reconnect")
        pump()
    }

    private func networkChanged(_ online: Bool) {
        defer {
            updateKeepAwake()
            onNetwork?(online)
        }
        for t in tasks where t.status == .waiting {
            if online {
                // Give the connection a moment to settle, then continue.
                t.stage = L("st.reconnect")
                let token = UUID()
                t.retryToken = token
                t.retryAt = Date().addingTimeInterval(2)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self, weak t] in
                    MainActor.assumeIsolated {
                        guard let self, let t, t.status == .waiting, t.retryToken == token else { return }
                        self.retryWaiting(t)
                    }
                }
            } else {
                t.stage = L("st.waitNet")
            }
        }
    }

    // MARK: Running yt-dlp

    /// A file that is already here goes straight to the part that converts.
    private func startConversion(_ t: DownloadTask, _ source: URL) {
        t.status = .converting
        t.stage = L("st.check")
        t.indeterminate = true
        t.pauseRequested = false
        t.cancelRequested = false
        t.errorMessage = nil
        t.warning = nil
        guard FileManager.default.fileExists(atPath: source.path) else {
            fail(t, L("lib.gone"))
            return
        }
        t.outputFiles = [source]
        // It is the user's own: whatever happens, it stays.
        t.foundFiles = [source.path]
        t.videoKeys = t.sourceKey.map { [source.path: $0] } ?? [:]
        postProcess(t)
    }

    private func start(_ t: DownloadTask) {
        if let source = t.source {
            startConversion(t, source)
            return
        }
        guard let ytdlp = tools.ytdlp else {
            fail(t, L("e.engineMissing"))
            return
        }
        t.status = .downloading
        t.stage = L("st.fetching")
        t.indeterminate = true
        t.pauseRequested = false
        t.cancelRequested = false
        t.lastError = nil
        t.errorMessage = nil
        t.warning = nil
        t.streamIndex = 0
        t.retryAt = nil
        t.runCount += 1
        t.existingFile = false
        t.foundFiles = []
        t.skippedCount = 0
        t.itemsReached = 0
        t.lastLineWasItem = false

        guard let clip = t.options.clip, clip.start > 0, let picture = t.picture, let ffprobe = tools.ffprobe else {
            launch(t, ytdlp)
            return
        }
        // Once is enough: the answer stays with the task.
        t.picture = nil
        let search = UUID()
        t.seeking = search
        Task {
            let found = await picture.cleanStart(before: clip.start, ffprobe: ffprobe)
            t.cutFrom = found
            t.appendLog("✂︎ " + (found.map { "clean frame at \($0) s" } ?? "no clean frame found") + " for \(clip.start) s")
            // Stopped or paused in the meantime.
            guard t.seeking == search else { return }
            t.seeking = nil
            launch(t, ytdlp)
        }
    }

    private func launch(_ t: DownloadTask, _ ytdlp: URL) {
        try? FileManager.default.createDirectory(at: t.options.outputURL, withIntermediateDirectories: true)
        let printFile = Traces.file("\(t.id.uuidString).txt")
        let idFile = printFile.appendingPathExtension("ids")
        for f in [printFile, idFile] { try? FileManager.default.removeItem(at: f) }

        // Only the first run uses the saved analysis; later runs (resume, retry) fetch fresh links.
        var infoFile = t.infoJSON.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        t.infoJSON = nil
        if let pick = t.pick {
            // Picked videos: every run gets the same list, never the whole playlist.
            let f = printFile.appendingPathExtension("list.json")
            do { try Data(pick.json.utf8).write(to: f) } catch {
                fail(t, error.localizedDescription)
                return
            }
            infoFile = f
        }
        var archive: URL?
        if t.skipsDownloaded {
            let keys = history.keys(t.options.variant(manualSpec: t.manualSpec))
            let f = printFile.appendingPathExtension("archive")
            if !keys.isEmpty, (try? Data((keys.joined(separator: "\n") + "\n").utf8).write(to: f)) != nil { archive = f }
        }
        let leftovers = [infoFile, archive].compactMap { $0 }
        var options = t.options
        // As the video was looked at: then the formats are the same ones.
        let alone = t.asksAlone
        options.cookies = alone ? .none : cookies
        let session = alone ? nil : account?.lend(for: t.url)
        let args = YTDLP.downloadArgs(url: t.url, o: options, manualSpec: t.manualSpec,
                                      isPlaylist: t.isPlaylist, tools: tools, printFile: printFile,
                                      freshStart: t.freshStart, infoJSON: infoFile,
                                      idFile: idFile, archive: archive, speedLimit: speedLimit, session: session,
                                      cutFrom: t.cutFrom)
        t.usesAccount = session != nil
        t.appendLog("▶ download " + args.map { $0.contains(" ") ? "'\($0)'" : $0 }.joined(separator: " "))

        let sp = StreamingProcess(executable: ytdlp, arguments: args, environment: ToolLocator.environment)
        sp.onLine = { [weak self, weak t] line in
            guard let self, let t else { return }
            self.handle(line, t)
        }
        sp.onExit = { [weak self, weak t] code in
            for f in leftovers { try? FileManager.default.removeItem(at: f) }
            if let session {
                if let account = self?.account { account.takeBack(session, worked: code == 0) }
                else { try? FileManager.default.removeItem(at: session) }
            }
            guard let self, let t else { return }
            self.downloadFinished(t, code: code, printFile: printFile, idFile: idFile)
        }
        t.runner = sp
        do {
            try sp.start()
        } catch {
            t.runner = nil
            if let session { account?.takeBack(session, worked: false) }
            fail(t, L("e.engineStart", error.localizedDescription))
        }
    }

    private func handle(_ line: String, _ t: DownloadTask) {
        if t.status == .paused || t.status == .cancelled || t.status == .waiting {
            if !line.hasPrefix(YTDLP.progressPrefix) { t.appendLog(line) }
            return
        }
        if line.hasPrefix(YTDLP.progressPrefix) {
            let p = line.dropFirst(YTDLP.progressPrefix.count)
                .split(separator: "|", maxSplits: 8, omittingEmptySubsequences: false).map(String.init)
            guard p.count >= 6 else { return }
            if t.status != .downloading { t.status = .downloading }
            let done = Double(p[1])
            let total = Double(p[2]) ?? Double(p[3])
            if let done, let total, total > 0 {
                if done > 0 { t.retryCount = 0 }   // data is flowing again
                t.progress = min(done / total, 1)
                t.indeterminate = false
                t.sizeText = Fmt.bytes(total)
            }
            if let sp = Double(p[4]), sp > 0 { t.rate = sp; t.speed = Fmt.bytes(sp) + "/s" } else { t.speed = "" }
            if let e = Double(p[5]), e >= 0, p[0] != "finished" { t.eta = Fmt.duration(max(e, 1)) ?? "" } else { t.eta = "" }
            if t.pick == nil, p.count >= 8, let i = Int(p[6]), let n = Int(p[7]) { t.playlistText = "\(i)/\(n)" }
            if t.isPlaylist, p.count >= 9, p[8] != "NA" { t.currentItem = p[8] }
            // Added without an analysis: its name comes with the download.
            if !t.isPlaylist, t.title == t.url, p.count >= 9, p[8] != "NA", !p[8].isEmpty { t.title = p[8] }
            return
        }

        // A part is saved by ffmpeg, which counts in its own way.
        if let clip = t.options.clip, let p = ClipProgress(line) {
            guard t.status == .downloading, !t.pauseRequested, !t.cancelRequested else { return }
            t.progress = min(p.seconds / max(clip.end - (t.cutFrom ?? clip.start), 1), 1)
            t.indeterminate = false
            if let b = p.bytes, b > 0 { t.sizeText = Fmt.bytes(b) }
            return
        }

        t.appendLog(line)

        let isItem = line.hasPrefix("[download] Downloading item ")
        if isItem { t.itemsReached += 1 }
        // That item was a list of its own (a channel's "Shorts"), not a video.
        if line.hasPrefix("[download] Downloading playlist:"), t.lastLineWasItem { t.itemsReached -= 1 }
        t.lastLineWasItem = isItem

        if line.contains("has already been recorded in the archive") {
            t.skippedCount += 1
        } else if line.hasPrefix("[download] Destination:") {
            t.streamIndex += 1
            t.progress = 0
            t.indeterminate = true
            let path = String(line.dropFirst("[download] Destination:".count)).trimmed
            if !t.partials.contains(path) { t.partials.append(path) }
            if !t.pauseRequested { t.stage = streamLabel(path, t) }
        } else if isItem {
            // "[download] Downloading item 3 of 12"
            let nums = line.split(separator: " ").compactMap { Int($0) }
            if let pick = t.pick { t.playlistText = "\(min(t.itemsReached, pick.count))/\(pick.count)" }
            else if nums.count >= 2 { t.playlistText = "\(nums[0])/\(nums[1])" }
            t.streamIndex = 0
        } else if line.contains("has already been downloaded") {
            t.progress = 1
            t.indeterminate = false
            t.stage = L("st.already")
            // The finished file (not a leftover stream) was already there before this download.
            let intermediate = line.range(of: "\\.f[0-9A-Za-z_-]+\\.[A-Za-z0-9]+ has already", options: .regularExpression) != nil
            if !intermediate && t.runCount == 1 && t.partials.isEmpty { t.existingFile = true }
            if !intermediate, let r = line.range(of: " has already been downloaded") {
                let path = String(line[..<r.lowerBound].dropFirst("[download] ".count)).trimmed
                if !t.partials.contains(path) { t.foundFiles.insert(path) }
            }
        } else if line.contains("Resuming download at byte") {
            if let n = line.split(separator: " ").last.flatMap({ Int64($0) }), n > 0 {
                t.note = L("n.resumed", Fmt.bytes(n))
            }
        } else if line.contains("Unable to resume") {
            // The server ignores HTTP Range: the engine restarts this file from the beginning.
            t.note = L("n.noResume")
        } else if line.hasPrefix("[Merger]") {
            setProcessing(t, L("st.merging"))
        } else if line.hasPrefix("[ExtractAudio]") {
            setProcessing(t, L("st.audioConv"))
        } else if line.hasPrefix("[VideoRemuxer]") {
            setProcessing(t, L("st.remux"))
        } else if line.hasPrefix("[EmbedSubtitle]") {
            setProcessing(t, L("st.subs"))
        } else if line.hasPrefix("[EmbedThumbnail]") {
            setProcessing(t, L("st.thumbEmbed"))
        } else if line.hasPrefix("[ThumbnailsConvertor]") {
            t.stage = L("st.thumbPrep")
        } else if line.hasPrefix("[Metadata]") {
            setProcessing(t, L("st.meta"))
        } else if line.hasPrefix("[SponsorBlock]") || line.hasPrefix("[ModifyChapters]") {
            setProcessing(t, L("st.sponsor"))
        } else if line.hasPrefix("[Fixup") {
            setProcessing(t, L("st.fix"))
        } else if line.hasPrefix("ERROR:") {
            t.lastError = line
        } else if line.hasPrefix("[info]") && line.contains("Downloading") && line.contains("format") {
            t.stage = L("st.start")
        }
    }

    private func setProcessing(_ t: DownloadTask, _ stage: String) {
        guard !t.pauseRequested, !t.cancelRequested else { return }
        t.status = .processing
        t.stage = stage
        t.indeterminate = true
        t.speed = ""
        t.eta = ""
    }

    private func streamLabel(_ path: String, _ t: DownloadTask) -> String {
        // Partial streams look like "Title [id].f401.mp4".
        if let r = path.range(of: "\\.f([0-9A-Za-z_-]+)\\.[A-Za-z0-9]+$", options: .regularExpression) {
            let id = String(path[r]).dropFirst(2).split(separator: ".").first.map(String.init) ?? ""
            if let hasVideo = t.formatKinds[id] {
                return (hasVideo ? L("st.video") : L("st.audioStream"))
            }
            if t.options.mode == .videoAudio || t.options.mode == .manual {
                return (t.streamIndex <= 1 ? L("st.video") : L("st.audioStream"))
            }
        }
        if t.options.mode == .audioOnly { return L("st.audio") }
        return L("st.dl")
    }

    private func downloadFinished(_ t: DownloadTask, code: Int32, printFile: URL, idFile: URL) {
        t.runner = nil
        let lines = (try? String(contentsOf: printFile, encoding: .utf8))?
            .split(separator: "\n").map { String($0).trimmed }.filter { !$0.isEmpty } ?? []
        try? FileManager.default.removeItem(at: printFile)
        var files: [URL] = []
        for l in lines {
            let u = URL(fileURLWithPath: l)
            if FileManager.default.fileExists(atPath: u.path), !files.contains(u) { files.append(u) }
        }
        t.videoKeys = [:]
        for l in ((try? String(contentsOf: idFile, encoding: .utf8)) ?? "").split(separator: "\n") {
            let p = l.split(separator: "|", maxSplits: 1).map(String.init)
            guard p.count == 2 else { continue }
            let id = p[0].split(separator: " ", maxSplits: 1).map(String.init)
            if id.count == 2, FileManager.default.fileExists(atPath: p[1]) {
                t.videoKeys[p[1]] = DownloadHistory.key(site: id[0], id: id[1])
            }
        }
        try? FileManager.default.removeItem(at: idFile)

        if t.cancelRequested {
            t.status = .cancelled
            t.stage = L("cancelled")
            t.speed = ""
            t.eta = ""
            t.outputFiles = files
            // The videos a playlist had finished before it was stopped are complete.
            if !t.options.convertsAfterDownload { remember(t) }
            cleanupPartials(t)
            pump()
            return
        }
        // Paused: the engine continues from the ".part" files next time.
        // (If it managed to finish anyway, just carry on.)
        if t.pauseRequested, !(code == 0 && !files.isEmpty) {
            setPaused(t)
            pump()
            return
        }
        t.pauseRequested = false
        t.outputFiles = files
        // Made by this download: a later run, after a pause, must not take them for the user's own.
        for f in files where !t.foundFiles.contains(f.path) && !t.partials.contains(f.path) { t.partials.append(f.path) }

        // Connection problems: wait and continue from the ".part" file instead of failing.
        if code != 0 {
            let raw = (t.lastError ?? "") + "\n" + t.answer.suffix(8).joined(separator: "\n")
            if t.asksAlone, files.isEmpty, YTDLP.needsAccount(raw), account?.signedIn == true || cookies.isUsable {
                t.needsAccount = true
                start(t)
                return
            }
            let kind = YTDLP.failureKind(raw)
            if kind != .permanent, scheduleRetry(t, kind: kind) { return }
        }
        if files.isEmpty {
            if code == 0 {
                complete(t)
                if t.skippedCount > 0 { t.note = L("pl.downloaded", "\(t.skippedCount)") }
                else { t.warning = L("w.noFile") }
            } else {
                fail(t, YTDLP.friendlyError(t.lastError ?? t.answer.suffix(5).joined(separator: "\n"), signedIn: t.usesAccount))
            }
            return
        }
        if code != 0 {
            t.warning = L("w.someFailed", YTDLP.friendlyError(t.lastError ?? ""))
        }
        t.freshStart = false
        if t.skippedCount > 0 { t.note = L("pl.downloaded", "\(t.skippedCount)") }
        Task { await self.verifyDownload(t) }
    }

    // MARK: Integrity

    /// Checks every downloaded file with ffprobe before going on. A damaged file is downloaded
    /// once more from scratch; if that fails too, the task fails instead of reporting a broken file.
    private func verifyDownload(_ t: DownloadTask) async {
        guard let ffprobe = tools.ffprobe, !t.cancelRequested else { postProcess(t); return }
        t.status = .processing
        t.stage = L("st.verify")
        t.indeterminate = true
        var problems: [String] = []
        var media: [FileMedia] = []
        var unreadable = false
        for f in t.outputFiles {
            let m = await MediaInspector.inspect(f, ffprobe: ffprobe, checkEnd: true)
            if let p = integrityProblem(m, t) { problems.append("\(f.lastPathComponent): \(p)") }
            if let m { media.append(m) } else { unreadable = true }
        }
        if t.cancelRequested || t.pauseRequested { postProcess(t); return }
        if !problems.isEmpty {
            t.appendLog("⚠︎ integrity: " + problems.joined(separator: "; "))
            if !t.integrityRetried {
                t.integrityRetried = true
                for f in t.outputFiles { try? FileManager.default.trashItem(at: f, resultingItemURL: nil) }
                cleanupPartials(t)
                t.outputFiles = []
                t.freshStart = true
                t.progress = 0
                t.note = L("n.redownload")
                t.status = .queued
                t.stage = L("queued")
                pump()
                return
            }
            if unreadable {
                fail(t, L("v.failed") + "\n" + problems.joined(separator: "\n"))
                return
            }
            // Same result after a clean second download: the file is readable, so keep it but say so.
            t.warning = L("w.checkFile", problems.joined(separator: "; "))
        }
        t.media = media
        if t.existingFile { t.note = L("n.exists") }
        postProcess(t)
    }

    private func integrityProblem(_ m: FileMedia?, _ t: DownloadTask) -> String? {
        guard let m else { return L("v.unreadable") }
        let e = t.expect
        if e.video && m.video == nil { return L("v.noVideo") }
        if e.audio && m.audio.isEmpty && t.options.mode != .videoOnly { return L("v.noAudio") }
        if let d = e.duration, d > 20, !t.isPlaylist, !t.options.sponsorBlock, m.duration > 0, m.duration < d * 0.95 - 2 {
            return L("v.short", Fmt.duration(m.duration) ?? "?", Fmt.duration(d) ?? "?")
        }
        if let end = m.endTime, end < m.duration - max(3, m.duration * 0.03) {
            return L("v.short", Fmt.duration(end) ?? "0:00", Fmt.duration(m.duration) ?? "?")
        }
        return nil
    }

    /// Reads what the finished files contain and confirms HDR in the file itself.
    private func finalize(_ t: DownloadTask) async {
        if let ffprobe = tools.ffprobe, !t.cancelRequested {
            var media: [FileMedia] = []
            for f in t.outputFiles {
                if let m = t.media.first(where: { $0.path == f.path }) { media.append(m) }
                else if let m = await MediaInspector.inspect(f, ffprobe: ffprobe) { media.append(m) }
            }
            t.media = media
            let hdr = media.first(where: { $0.video != nil })?.video?.hdr
            t.hdrVerified = hdr
            if t.expect.hdr == true && hdr == nil && t.warning == nil {
                t.warning = L("w.hdrLost")
            }
        }
        complete(t)
    }

    private enum PostStep { case none, encode, hdr, audio }

    /// Conversion after the download: re-encode, HDR conversion or extra audio formats.
    private func postProcess(_ t: DownloadTask) {
        let o = t.options
        let step: PostStep =
            if o.willReencode { .encode }
            else if o.mode != .audioOnly && o.hdrConversion != .none { .hdr }
            else if o.mode == .audioOnly && (!o.audioFormat.engineNative || t.source != nil) { .audio }
            else { .none }
        guard step != .none else { Task { await self.finalize(t) }; return }
        Task {
            switch step {
            case .encode: await self.encodeAll(t)
            case .hdr: await self.convertAll(t)
            case .audio: await self.convertAudioAll(t)
            case .none: break
            }
            if t.pauseRequested && !t.cancelRequested {
                self.setPaused(t)
                self.pump()
            } else if let source = t.source, t.outputFiles.isEmpty || t.outputFiles == [source], !t.cancelRequested {
                // Nothing new has come out of it.
                t.outputFiles = []
                self.fail(t, t.warning ?? L("w.convFailed"))
                t.warning = nil
            } else {
                if t.source != nil, t.cancelRequested { t.outputFiles = [] }
                await self.finalize(t)
            }
        }
    }

    private func complete(_ t: DownloadTask) {
        if t.cancelRequested {
            t.status = .cancelled
            t.stage = L("cancelled")
        } else {
            t.status = .done
            t.progress = 1
            t.indeterminate = false
            t.speed = ""
            t.eta = ""
            t.stage = L("done")
            // After a pause the site may have named the video differently: what was begun under the old name is of no use.
            cleanupPartials(t)
            if let clip = t.options.clip, let from = t.cutFrom, clip.start - from >= 1, t.note == nil {
                t.note = L("clip.note", ClipTime.text(from))
            }
            remember(t)
            if let f = t.outputFiles.first,
               let size = (try? FileManager.default.attributesOfItem(atPath: f.path)[.size] as? NSNumber)?.int64Value,
               t.outputFiles.count == 1 {
                t.sizeText = Fmt.bytes(size)
            } else if t.outputFiles.count > 1 {
                t.sizeText = L("files", "\(t.outputFiles.count)")
            }
        }
        pump()
        onEnd?(t)
        checkAllDone()
    }

    private func remember(_ t: DownloadTask) {
        guard !t.videoKeys.isEmpty else { return }
        history.record(t.videoKeys.map { (key: $0.value, path: $0.key) }, t.options.variant(manualSpec: t.manualSpec))
        onHistoryChange?()
    }

    private func fail(_ t: DownloadTask, _ message: String) {
        t.status = .failed
        t.errorMessage = message
        t.stage = L("error")
        t.indeterminate = false
        t.speed = ""
        t.eta = ""
        pump()
        onEnd?(t)
        checkAllDone()
    }

    // MARK: HDR conversion

    private func convertAll(_ t: DownloadTask) async {
        guard let ffmpeg = tools.ffmpeg, let ffprobe = tools.ffprobe else { return }
        let mode = t.options.hdrConversion
        var result: [URL] = []
        var skipped = 0
        for file in t.outputFiles {
            if t.cancelRequested || t.pauseRequested { result.append(file); continue }
            t.status = .converting
            t.indeterminate = true
            t.stage = L("st.check")
            guard let probe = await MediaProbe.probe(file, ffprobe: ffprobe), probe.isHDR else {
                skipped += 1
                result.append(file)
                continue
            }
            if mode == .toneMapSDR && !tools.hasZscale {
                t.warning = L("w.noToneMap")
                t.converted(file, to: nil)
                result.append(file)
                continue
            }
            if mode == .appleHDR && !tools.hasHEVCVideoToolbox {
                t.warning = L("w.noAppleHDR")
                t.converted(file, to: nil)
                result.append(file)
                continue
            }
            let out = HDRConverter.outputURL(for: file, mode: mode)
            t.stage = mode == .appleHDR ? L("st.toApple") : L("st.toSDR")
            let ok = await runFFmpeg(t, ffmpeg: ffmpeg,
                                     args: HDRConverter.arguments(input: file, output: out, probe: probe, mode: mode, tools: tools),
                                     duration: probe.duration)
            t.converted(file, to: ok ? out : nil)
            if ok {
                result.append(out)
                if t.options.keepOriginal {
                    result.append(file)
                } else if !t.foundFiles.contains(file.path) {
                    try? FileManager.default.trashItem(at: file, resultingItemURL: nil)
                }
            } else {
                try? FileManager.default.removeItem(at: out)
                result.append(file)
                if !t.cancelRequested && !t.pauseRequested {
                    t.warning = L("w.convFailed") + " " + (t.lastError ?? "")
                }
            }
        }
        if skipped > 0 && skipped == t.outputFiles.count && t.expect.hdr == nil && !t.isPlaylist {
            t.warning = L("w.notHDR")
        }
        t.outputFiles = result
    }

    // MARK: Re-encoding to another format / codec

    private func encodeAll(_ t: DownloadTask) async {
        guard let ffmpeg = tools.ffmpeg, let ffprobe = tools.ffprobe else {
            t.warning = L("w.convFailed")
            return
        }
        let s = t.options.encodeSettings
        var result: [URL] = []
        for file in t.outputFiles {
            if t.cancelRequested || t.pauseRequested { result.append(file); continue }
            t.status = .converting
            t.indeterminate = true
            t.speed = ""
            t.eta = ""
            t.stage = L("st.check")
            guard let probe = await MediaProbe.probe(file, ffprobe: ffprobe), probe.width > 0 else {
                result.append(file)  // not a video
                continue
            }
            let plan = Encoder.videoPlan(input: file, probe: probe, s: s, tools: tools)
            t.stage = L("st.encoding", s.label)
            let ok = await runFFmpeg(t, ffmpeg: ffmpeg, args: plan.args, duration: probe.duration)
            t.converted(file, to: ok ? plan.output : nil)
            if ok {
                result.append(plan.output)
                if t.options.keepOriginal {
                    result.append(file)
                } else if !t.foundFiles.contains(file.path) {
                    try? FileManager.default.trashItem(at: file, resultingItemURL: nil)
                }
                if plan.toneMapped && s.hdr == .keep {
                    t.warning = L("w.toneMapped")
                } else if plan.hdrLost {
                    t.warning = L("w.noToneMap")
                }
            } else {
                try? FileManager.default.removeItem(at: plan.output)
                result.append(file)
                if !t.cancelRequested && !t.pauseRequested {
                    t.warning = L("w.convFailed") + " " + (t.lastError ?? "")
                }
            }
        }
        t.outputFiles = result
    }

    /// Audio formats the engine can't write itself (AIFF, AC-3, E-AC-3, WMA, M4R).
    private func convertAudioAll(_ t: DownloadTask) async {
        guard let ffmpeg = tools.ffmpeg, let ffprobe = tools.ffprobe else {
            t.warning = L("w.convFailed")
            return
        }
        let format = t.options.audioFormat
        var result: [URL] = []
        for file in t.outputFiles {
            if t.cancelRequested || t.pauseRequested { result.append(file); continue }
            guard let plan = Encoder.audioPlan(input: file, format: format, quality: t.options.audioQuality, native: t.source != nil) else {
                result.append(file)
                continue
            }
            t.status = .converting
            t.indeterminate = true
            t.speed = ""
            t.eta = ""
            t.stage = L("st.encoding", format.rawValue.uppercased())
            let duration = await MediaProbe.probe(file, ffprobe: ffprobe)?.duration ?? 0
            let ok = await runFFmpeg(t, ffmpeg: ffmpeg, args: plan.args, duration: duration)
            t.converted(file, to: ok ? plan.output : nil)
            if ok {
                result.append(plan.output)
                // The intermediate stream was only a source for the conversion.
                if !t.foundFiles.contains(file.path) { try? FileManager.default.removeItem(at: file) }
            } else {
                try? FileManager.default.removeItem(at: plan.output)
                result.append(file)
                if !t.cancelRequested && !t.pauseRequested {
                    t.warning = L("w.convFailed") + " " + (t.lastError ?? "")
                }
            }
        }
        t.outputFiles = result
    }

    private func runFFmpeg(_ t: DownloadTask, ffmpeg: URL, args: [String], duration: Double) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            let sp = StreamingProcess(executable: ffmpeg, arguments: args, environment: ToolLocator.environment)
            t.appendLog("▶ convert " + args.joined(separator: " "))
            var tail: [String] = []
            let started = Date()
            sp.onLine = { [weak t] line in
                guard let t else { return }
                if line.hasPrefix("out_time_us=") || line.hasPrefix("out_time_ms=") {
                    if let us = Double(line.split(separator: "=").last ?? ""), duration > 0 {
                        let p = min(max(us / 1_000_000 / duration, 0), 1)
                        t.progress = p
                        t.indeterminate = false
                        let elapsed = Date().timeIntervalSince(started)
                        if p > 0.02, elapsed > 3 {
                            t.eta = Fmt.duration(max(elapsed * (1 - p) / p, 1)) ?? ""
                        }
                    }
                } else if line.hasPrefix("speed=") {
                    let v = String(line.dropFirst(6)).trimmed
                    if v != "N/A" { t.speed = L("st.speed", v) }
                } else if !line.contains("=") || line.contains("Error") || line.contains("error") {
                    tail.append(line)
                    if tail.count > 8 { tail.removeFirst() }
                    t.appendLog(line)
                }
            }
            sp.onExit = { [weak t] code in
                t?.runner = nil
                if code != 0 { t?.lastError = tail.suffix(3).joined(separator: " ") }
                cont.resume(returning: code == 0)
            }
            t.runner = sp
            do { try sp.start() } catch {
                t.runner = nil
                t.lastError = error.localizedDescription
                cont.resume(returning: false)
            }
        }
    }

    // MARK: Saving the queue between launches

    /// Only the real app keeps a queue on disk (not the command-line test tools).
    static var persistenceAvailable: Bool { Bundle.main.bundlePath.hasSuffix(".app") }
    static var queueFile: URL { ToolLocator.supportDir.appendingPathComponent("queue.json") }
    static var historyFile: URL { ToolLocator.supportDir.appendingPathComponent("history.json") }

    /// Everything that is still to be done, however much that is, and the last 300 of the rest.
    static func kept(_ tasks: [DownloadTask]) -> [DownloadTask] {
        var room = 300
        return tasks.filter { t in
            guard t.isFinished else { return true }
            room -= 1
            return room >= 0
        }
    }

    func save() {
        guard Self.persistenceAvailable else { return }
        let records = Self.kept(tasks).map(TaskRecord.init)
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? FileManager.default.createDirectory(at: ToolLocator.supportDir, withIntermediateDirectories: true)
        try? data.write(to: Self.queueFile, options: .atomic)
    }

    /// Loads the saved queue. Unfinished downloads come back paused.
    func restore() {
        guard Self.persistenceAvailable, tasks.isEmpty,
              let data = try? Data(contentsOf: Self.queueFile),
              let list = try? JSONDecoder().decode([Failable<TaskRecord>].self, from: data) else { return }
        tasks = list.compactMap(\.value).compactMap { $0.makeTask() }
        if history.isNew { learnFromQueue() }
    }

    /// First start with a history: take over the finished YouTube downloads that are still in the list.
    private func learnFromQueue() {
        for t in tasks where t.status == .done && !(t.options.convertsAfterDownload && t.warning != nil) {
            let videos = t.outputFiles.compactMap { f in
                DownloadHistory.youtubeKey(fileName: f.lastPathComponent).map { (key: $0, path: f.path) }
            }
            history.record(videos, t.options.variant(manualSpec: t.manualSpec))
        }
    }
}

private struct Failable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

private struct TaskRecord: Codable {
    var id: UUID
    var url: String
    var title: String
    var thumbnail: URL?
    var summary: String
    var options: String          // JSON, decoded leniently so older records survive new settings
    var manualSpec: String?
    var isPlaylist: Bool
    var formatKinds: [String: Bool]
    var status: DownloadTask.Status
    var progress: Double
    var sizeText: String
    var playlistText: String
    var errorMessage: String?
    var warning: String?
    var outputFiles: [String]
    var partials: [String]
    var expect: DownloadExpectation?
    var media: [FileMedia]?
    var hdrVerified: String?
    var note: String?
    var pick: PlaylistPick?
    var skipsDownloaded: Bool?
    var cutFrom: Double?
    var destination: String?
    var source: String?
    var sourceKey: String?

    @MainActor init(_ t: DownloadTask) {
        id = t.id; url = t.url; title = t.title; thumbnail = t.thumbnail; summary = t.summary
        options = (try? JSONEncoder().encode(t.options)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        manualSpec = t.manualSpec; isPlaylist = t.isPlaylist; formatKinds = t.formatKinds
        status = t.status; progress = t.progress; sizeText = t.sizeText; playlistText = t.playlistText
        errorMessage = t.errorMessage; warning = t.warning
        outputFiles = t.outputFiles.map(\.path); partials = t.partials
        expect = t.expect; media = t.media; hdrVerified = t.hdrVerified; note = t.note
        pick = t.pick; skipsDownloaded = t.skipsDownloaded; cutFrom = t.cutFrom
        destination = t.destination?.rawValue; source = t.source?.path; sourceKey = t.sourceKey
    }

    @MainActor func makeTask() -> DownloadTask? {
        guard let o = DownloadOptions.decodeLenient(Data(options.utf8)) else { return nil }
        let t = DownloadTask(url: url, title: title, thumbnail: thumbnail, summary: summary, options: o.normalized(),
                             manualSpec: manualSpec, isPlaylist: isPlaylist, formatKinds: formatKinds,
                             expect: expect ?? DownloadExpectation(), id: id, pick: pick)
        t.skipsDownloaded = skipsDownloaded ?? false
        t.cutFrom = cutFrom
        t.destination = destination.flatMap(Destination.init)
        t.source = source.map { URL(fileURLWithPath: $0) }
        t.sourceKey = sourceKey
        t.media = media ?? []
        t.hdrVerified = hdrVerified
        t.note = note
        t.progress = progress
        t.indeterminate = false
        t.sizeText = sizeText
        t.playlistText = playlistText
        t.errorMessage = errorMessage
        t.warning = warning
        t.outputFiles = outputFiles.map { URL(fileURLWithPath: $0) }
        t.partials = partials
        switch status {
        case .queued, .downloading, .processing, .converting, .paused, .waiting:
            t.status = .paused
            t.stage = L("paused")
        case .done:
            t.status = .done
            t.stage = L("done")
            t.progress = 1
        case .failed:
            t.status = .failed
            t.stage = L("error")
        case .cancelled:
            t.status = .cancelled
            t.stage = L("cancelled")
        }
        return t
    }
}
