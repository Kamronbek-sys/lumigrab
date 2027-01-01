import AppKit
import Foundation
import IOKit.pwr_mgt
import Observation

struct AlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    // Tools
    var tools = Tools()
    var installing = false
    var installProgress = 0.0
    var installStatus = ""
    var installError: String?
    /// How far each missing component is, by the name of its program.
    enum PartState: Equatable { case waits, loads(Int), done, failed }
    var parts: [String: PartState] = [:]
    @ObservationIgnored private let installer = ToolInstaller()

    // Input & analysis
    var urlText = ""
    var isAnalyzing = false
    var analyzeError: String?
    var info: VideoInfo?
    var analyzedURL: String?
    var manualSpec = "" {
        didSet { if manualSpec != oldValue { refreshDownloaded() } }
    }
    /// Which videos of the analysed playlist to download.
    var playlistChoice = PlaylistChoice()
    var showSignIn = false
    var alert: AlertItem?

    var options: DownloadOptions {
        didSet {
            guard options != oldValue else { return }
            // Keep codec choices valid for the chosen output format.
            let fixed = options.normalized()
            if fixed != options { options = fixed; return }
            save()
            downloads.maxConcurrent = options.maxConcurrent
            downloads.speedLimit = options.speedLimit
            downloads.cookies = options.cookies
            playlistChoice.skipDownloaded = options.skipDownloaded
            refreshDownloaded()
            if oldValue.maxConcurrent != options.maxConcurrent { downloads.pump() }
            if oldValue.cookies != options.cookies, waitsForSignIn(analyzeError) { analyze() }
            if oldValue.playlist != options.playlist, info != nil,
               YTDLP.looksLikePlaylist(targetURL, yesPlaylist: true) { analyze() }
        }
    }

    // Where the user is, and what is on the screen
    enum Place: Hashable { case home, downloads, library, settings, channel(String), watch }
    enum Tab { case fast, custom }
    /// What Home shows below the field; nil = what is new in the channels.
    struct Listing: Equatable {
        enum Kind: Equatable { case search(String), topic(Topic, Topic.Part), shelf(Shelf), channel(Channel), link, playlist, links }
        var kind: Kind
        var videos: [FoundVideo] = []
        /// The channel of the video behind the link has these too.
        var others: [FoundVideo] = []
        var all: [FoundVideo] { videos + others }
        /// It wasn't asked for with the words in the field, so it stays when the field is emptied.
        var isOwn: Bool { switch kind { case .topic, .shelf: true; default: false } }
    }
    var place = Place.home
    var listing: Listing?
    var isSearching = false
    var searchError: String?
    /// The list on the page is the one from the last time; the new one is on its way, or couldn't come.
    private(set) var isOld = false
    var isRenewing: Bool { isOld && tail?.isBusy == true }
    /// Somebody has begun to do something with it: then it isn't taken out of their hands.
    @ObservationIgnored var touched = false
    /// The lists of the last time.
    @ObservationIgnored var kept = KeptLists(folder: DownloadManager.persistenceAvailable ? Traces.file("Lists") : nil)
    /// The account's playlists of the last time, until the new ones are there.
    private(set) var oldLists: [FoundList] = []
    /// How the list on the home page goes on, and how those of the followed channels do.
    private(set) var tail: LongList<FoundVideo>?
    private(set) var older: [String: LongList<FoundVideo>] = [:]
    /// Channels whose engine may still be waiting for the next page, the last one asked at the end.
    @ObservationIgnored private var awake: [String] = []
    /// Somebody has scrolled to the end of these while their latest videos were being looked for.
    @ObservationIgnored private var later: Set<String> = []
    /// So many videos there must be in the news before the asking ends.
    @ObservationIgnored private var newsGoal: Int?
    /// Channels that have failed twice: the news go on without them. One that is gone must not hold up the others for ever.
    private var skipped: Set<String> = []
    @ObservationIgnored private var retried: Set<String> = []
    /// Where the player's list was opened from. It goes on as that one does.
    private enum Source { case list, channel(String), news }
    private var source: Source?
    /// The video in the side panel.
    var subject: FoundVideo?
    /// Ticked videos, in the order they were ticked.
    var picks: [FoundVideo] = []
    /// One click for a device, or every setting by hand.
    var tab = Tab.fast {
        didSet {
            guard tab != oldValue else { return }
            refreshDownloaded()
            // Choosing by hand needs to know what there is to choose from.
            if tab == .custom, subject != nil, picks.isEmpty, currentInfo == nil, !isAnalyzing, analyzeError == nil { analyze(known: true) }
        }
    }
    /// The device used last: the button on the pictures is for it.
    var last: Destination { didSet { UserDefaults.standard.set(last.rawValue, forKey: Self.lastKey); refreshDownloaded() } }
    /// The user's own settings under one button.
    private(set) var mine: DownloadOptions?
    /// In a narrow window the side panel lies over the list.
    var panelOpen = false
    /// The devices are shown although the video is being downloaded already.
    var showChoices = false
    var showFormats = false
    var addingChannel = false
    var fileID: String?
    /// Where a click with Shift starts.
    @ObservationIgnored private var lastTicked: String?
    /// What was in the side panel when the user went from Home to another page.
    @ObservationIgnored private var left: (FoundVideo?, [FoundVideo]) = (nil, [])
    private(set) var toast: String?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    /// The Mac goes to sleep, or the app quits, at this time unless the user says no.
    struct Goodbye: Equatable { let what: DownloadManager.AfterAll; let at: Date }
    private(set) var goodbye: Goodbye?
    @ObservationIgnored private var goodbyeTask: Task<Void, Never>?
    @ObservationIgnored var leave: (DownloadManager.AfterAll) -> Void = Leaving.go

    let downloads = DownloadManager()
    /// The test programs never see the user's own account.
    let account = YouTubeAccount(file: DownloadManager.persistenceAvailable ? ToolLocator.supportDir.appendingPathComponent("youtube-session.txt")
        : FileManager.default.temporaryDirectory.appendingPathComponent("lumigrab-test-session-\(ProcessInfo.processInfo.processIdentifier).txt"))
    let subscriptions = Subscriptions(file: DownloadManager.persistenceAvailable ? ToolLocator.supportDir.appendingPathComponent("subscriptions.json") : nil)
    /// What has come to the top of the account's news since its list was opened.
    private var feedTop: [FoundVideo] = []
    @ObservationIgnored private var feedLooked = Date.distantPast
    @ObservationIgnored private var feedLook: LongList<FoundVideo>?
    /// What is typed into the field above the player.
    var watchWords = ""
    /// The playlists of the account, while they are on the screen.
    private(set) var lists: LongList<FoundList>?
    let library = Library()
    /// Videos that have come since the user last looked at the list or the library: the number on the Dock icon.
    private(set) var fresh = DownloadManager.persistenceAvailable ? UserDefaults.standard.integer(forKey: AppModel.freshKey) : 0 {
        didSet { if DownloadManager.persistenceAvailable { UserDefaults.standard.set(fresh, forKey: Self.freshKey) } }
    }
    /// Somebody is in front of the window.
    @ObservationIgnored var isWatched: () -> Bool = { NSApp?.isActive ?? false }
    /// What has ended since the queue was last empty.
    private(set) var batch = (done: 0, failed: 0)
    @ObservationIgnored private var line = (all: 0, part: 0.0)
    @ObservationIgnored private var offlineTask: Task<Void, Never>?
    @ObservationIgnored private var saidOffline = false
    /// What is offered below the search field.
    let suggest = Suggester()
    let picker = ChannelPicker()
    let watch = Watch(keeps: DownloadManager.persistenceAvailable)
    /// Brings the app's window to the front, even if it was closed.
    @ObservationIgnored var front: () -> Void = {}
    /// The page the user went to the player from.
    private(set) var backTo = Place.home
    let channels = ChannelStore(file: DownloadManager.persistenceAvailable ? ToolLocator.supportDir.appendingPathComponent("channels.json") : nil)
    /// Raw analysis of the current single video, reused so the download starts without analysing again.
    @ObservationIgnored private var infoJSON: Data?
    /// Raw analysis of the current playlist; the picked videos are taken from it.
    @ObservationIgnored private var playlistJSON: Data?
    @ObservationIgnored private var infoFetchedAt = Date.distantPast
    @ObservationIgnored private var analyzingURL: String?
    @ObservationIgnored private var analyzeTask: Task<Void, Never>?
    /// What has been found out about the last few links, so going back to a video costs nothing.
    private struct Look { var json: Data; var info: VideoInfo; var date: Date; var choice: PlaylistChoice }
    @ObservationIgnored private var looks: [String: Look] = [:]
    private static let optionsKey = "downloadOptions.v1", mineKey = "ownOptions.v1", lastKey = "lastDestination", freshKey = "freshVideos"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.optionsKey),
           let o = DownloadOptions.decodeLenient(data) {
            options = o.normalized()
        } else {
            options = DownloadOptions()
        }
        let own = UserDefaults.standard.data(forKey: Self.mineKey).flatMap(DownloadOptions.decodeLenient)?.normalized()
        let used = UserDefaults.standard.string(forKey: Self.lastKey).flatMap(Destination.init) ?? .computer
        last = used == .mine && own == nil ? .computer : used
        mine = own
        downloads.maxConcurrent = options.maxConcurrent
        downloads.speedLimit = options.speedLimit
        downloads.cookies = options.cookies
        downloads.account = account
        downloads.onHistoryChange = { [weak self] in
            self?.refreshDownloaded()
            self?.reloadLibrary()
        }
        downloads.onAllDone = { [weak self] in self?.sayGoodbye($0) }
        downloads.onEnd = { [weak self] in self?.ended($0) }
        downloads.onNetwork = { [weak self] in self?.network($0) }
        watch.look = { [weak self] v, again in
            guard let self else { throw CancellationError() }
            return try await details(v, again: again)
        }
        watch.goOn = { [weak self] next in
            guard let self else { return }
            watch.open(next, list: watch.list)
            if watch.list.suffix(3).contains(where: { $0.key == next.key }) { moreToWatch() }
            if place == .watch, let v = next.video { choose(v, open: false) }
        }
        watch.comeBack = { [weak self] in self?.showWatch() }
        watch.say = { [weak self] in self?.say($0) }
        watch.tools = { [weak self] in
            guard let self else { return Tools() }
            // Right after the start they may not have been found yet.
            if tools.ffmpeg == nil || tools.ffprobe == nil { await refreshTools() }
            return tools
        }
        suggest.followed = { [weak self] in (self?.channels.all ?? []) + (self?.subscriptions.channels ?? []) }
        Makers.shared.find = { [weak self] name in
            (try? await self?.channels(called: name, count: 5)) ?? []
        }
        picker.find = { [weak self] text in try await self?.findChannels(text) ?? [] }
        picker.older = { [weak self] words, after in
            LongList(after: after, read: Finder.channel(line:), straight: YouTubeLine.Pages(Finder.channelsPage(words)).map { p in { try await p.more()?.channels } }, open: self?.reader(Finder.channelsPage(words)) ?? { _ in throw EngineError(text: L("e.engineMissing")) })
        }
        suggest.findChannels = { [weak self] words in
            (try? await self?.channels(called: words, count: 3)) ?? []
        }
        Titles.shared.ask = { [weak self] ids, language in
            guard let self else { return [:] }
            let list = try await Titles.list(ids)
            do { return try await YouTubeLine.names(inList: list, language) } catch is YouTubeLine.Strange {}
            // Right after the start the engine may not have been found yet.
            if !tools.ready { await refreshTools() }
            return Titles.read(try await ask(Titles.args(list, language)))
        }
        downloads.restore()
        reloadLibrary()
    }

    private func save() {
        var o = options
        o.clip = nil
        if let data = try? JSONEncoder().encode(o) { UserDefaults.standard.set(data, forKey: Self.optionsKey) }
    }

    /// The link in the field; empty when there are words in it.
    var normalizedURL: String { if case .link(let l) = Finder.meaning(urlText) { l } else { "" } }
    /// The video (or playlist) the settings are about: the one that was clicked, or the one in the field.
    var targetURL: String { subject?.link ?? normalizedURL }
    var canDownload: Bool { tools.ready && (!picks.isEmpty || !links.isEmpty || !targetURL.isEmpty) && chosenCount != 0 }
    /// The links in the field when there are several: they are downloaded one after another, without looking at each.
    var links: [String] {
        let all = YTDLP.links(in: urlText)
        return all.count > 1 ? all : []
    }
    /// How long the analysed video is, when a part of it can be chosen.
    var clipLimit: Double? {
        guard let info = currentInfo, !info.isPlaylist, !info.formats.isEmpty, let d = info.duration, d >= 2 else { return nil }
        return d.rounded(.down)
    }
    var currentInfo: VideoInfo? { analyzedURL == targetURL ? info : nil }
    /// A playlist or a channel is on the screen, with its ticks.
    var isList: Bool { currentInfo?.isPlaylist == true }

    /// The ticked videos of the playlist on the screen.
    var chosenEntries: [PlaylistEntry] { currentInfo?.entries.filter { playlistChoice.contains($0.position) } ?? [] }
    /// The devices there are buttons for; the user's own one once there is something behind it.
    var destinations: [Destination] { Destination.allCases.filter { $0 != .mine || mine != nil } }
    /// Nothing new to keep under the user's own button.
    var mineIsSame: Bool {
        var o = options
        o.clip = nil
        return mine.map { $0.general(from: options) == o } ?? false
    }

    func options(for d: Destination) -> DownloadOptions { d.options(options, mine: mine) }
    /// What the big button would download with.
    var activeOptions: DownloadOptions { tab == .fast ? options(for: last) : options }

    var summary: (title: String, detail: String) {
        let several = links
        if !several.isEmpty {
            return (L("links.title", "\(several.count)"), FormatPredictor.optionsDescription(options))
        }
        return singleSummary
    }

    private var singleSummary: (title: String, detail: String) {
        FormatPredictor.summary(info: currentInfo, o: options, manual: manualSpec, includeFolder: false, chosen: chosenCount)
    }

    /// How many videos of the analysed playlist are ticked; nil when there is no list to choose from.
    var chosenCount: Int? {
        guard let info = currentInfo, info.isPlaylist, !info.entries.isEmpty else { return nil }
        return playlistChoice.chosenCount
    }

    /// The saved file of a playlist video in the chosen quality, if it's still there.
    func savedFile(_ e: PlaylistEntry) -> String? {
        e.historyKey.flatMap { downloads.history.file($0, activeOptions.variant(manualSpec: manualSpec.trimmed)) }
    }

    /// Looks up again which videos of the playlist are already saved in the chosen quality.
    func refreshDownloaded() {
        guard let info, info.isPlaylist else { return }
        let found = Set(info.entries.filter { savedFile($0) != nil }.map(\.position))
        if found != playlistChoice.downloaded { playlistChoice.downloaded = found }
    }

    /// What the current settings will pick from the analysed video.
    var predicted: FormatPredictor.Choice? {
        guard let info = currentInfo, !info.isPlaylist, !info.formats.isEmpty else { return nil }
        return FormatPredictor.choose(info, options, manual: manualSpec)
    }

    /// Whether the analysed single video has HDR (nil = nothing analysed or a playlist).
    var sourceHasHDR: Bool? {
        guard let info = currentInfo, !info.isPlaylist, !info.formats.isEmpty else { return nil }
        return info.hasHDR
    }

    static func expectation(info: VideoInfo?, o: DownloadOptions, spec: String?, isPlaylist: Bool) -> DownloadExpectation {
        var e = DownloadExpectation(video: o.mode != .audioOnly, audio: o.mode != .videoOnly)
        guard let info, !isPlaylist, !info.formats.isEmpty else { return e }
        e.duration = o.clip?.length ?? info.duration
        let c = FormatPredictor.choose(info, o, manual: spec ?? "")
        if o.mode == .manual {
            e.video = c.video != nil
            e.audio = c.audio != nil || (c.video?.hasAudio ?? false)
        } else if o.mode == .videoAudio {
            e.audio = info.formats.contains(where: \.hasAudio)
        }
        if o.mode != .audioOnly, let v = c.video {
            var hdr = v.isHDR
            if o.willReencode { hdr = hdr && o.outVideo.supportsHDR && o.hdrHandling == .keep }
            else if o.hdrConversion == .toneMapSDR { hdr = false }
            e.hdr = hdr
        }
        return e
    }

    // MARK: Tools

    func refreshTools() async {
        let t = await ToolLocator.locate()
        tools = t
        downloads.tools = t
        if t.engineIsSlowBuild { upgradeEngine() }
    }

    @ObservationIgnored private var upgradingEngine = false

    /// Older installs have the single-file engine, which spends ~10 s unpacking itself on every start.
    /// Replace it, in the background, with the folder build that starts immediately.
    private func upgradeEngine() {
        guard !upgradingEngine, !installing else { return }
        upgradingEngine = true
        Task {
            do {
                try await ToolInstaller().install(ToolInstaller.engineItem)
                try? FileManager.default.removeItem(at: ToolLocator.binDir.appendingPathComponent("yt-dlp"))
                await refreshTools()
            } catch {
                // Keep the old engine; try again next launch.
            }
            upgradingEngine = false
        }
    }

    /// Brings what is missing, or the given parts (the tests have theirs on this Mac).
    func installTools(_ given: [ToolInstaller.Item]? = nil) async {
        guard !installing else { return }
        installing = true
        installError = nil
        installProgress = 0
        let items = given ?? ToolInstaller.items(for: tools)
        parts = Dictionary(items.map { ($0.binaryName, .waits) }) { a, _ in a }
        for (i, item) in items.enumerated() {
            parts[item.binaryName] = .loads(0)
            installStatus = L("setup.downloading", item.name, "\(i + 1)", "\(items.count)")
            let base = Double(i), count = Double(items.count)
            installer.onProgress = { p in
                Task { @MainActor in
                    let m = AppModel.shared
                    guard case .loads(let before) = m.parts[item.binaryName] else { return }   // a late word from a finished download
                    m.installProgress = (base + p) / count
                    if before != Int(p * 100) { m.parts[item.binaryName] = .loads(Int(p * 100)) }
                }
            }
            do {
                try await installer.install(item)
                parts[item.binaryName] = .done
            } catch {
                // The others come from elsewhere and may well arrive; only without any internet there is no point.
                parts[item.binaryName] = .failed
                installError = ToolInstaller.words(error)
                if (error as? URLError)?.code == .notConnectedToInternet {
                    for rest in items[i...] { parts[rest.binaryName] = .failed }
                    break
                }
            }
        }
        installProgress = 1
        installStatus = installError == nil ? L("done") : L("error")
        await refreshTools()
        installing = false
    }

    func updateYtDlp() async {
        guard let y = tools.ytdlp else { return }
        if y.path.hasPrefix("/opt/homebrew") || y.path.hasPrefix("/usr/local") {
            alert = AlertItem(title: L("upd.brewTitle"),
                              message: L("upd.brewText"))
            return
        }
        // The folder build can't update itself: download the latest one and swap it in.
        installStatus = L("upd.updating")
        let before = tools.ytdlpVersion ?? ""
        var message = ""
        do {
            try await ToolInstaller().install(ToolInstaller.engineItem)
            if y.path == ToolLocator.binDir.appendingPathComponent("yt-dlp").path {
                try? FileManager.default.removeItem(at: y)
            }
        } catch {
            message = ToolInstaller.words(error)
        }
        await refreshTools()
        let after = tools.ytdlpVersion ?? ""
        alert = AlertItem(title: L("tools.engine", after),
                          message: message.isEmpty ? (before == after ? "✓" : "\(before) → \(after)") : message)
    }

    // MARK: Analysis

    func clearInfo() {
        analyzeTask?.cancel()
        tail?.stop()
        tail = nil
        info = nil
        analyzedURL = nil
        analyzeError = nil
        isAnalyzing = false
        analyzingURL = nil
        listing = nil
        lists?.stop()
        lists = nil
        oldLists = []
        isOld = false
        isSearching = false
        searchError = nil
        subject = nil
        picks = []
        showChoices = false
        resetForVideo()
    }

    /// Settings that belong to one video only.
    private func resetForVideo() {
        manualSpec = ""
        if options.clip != nil { options.clip = nil }
        if options.mode == .manual { options.mode = .videoAudio }
    }

    func pasteAndAnalyze() {
        guard let s = NSPasteboard.general.string(forType: .string)?.trimmed, !s.isEmpty else { return }
        open(s)
    }

    /// Text from the clipboard or something dropped on the window: takes the links out of it.
    func open(_ text: String) {
        let found = YTDLP.links(in: text)
        urlText = found.isEmpty ? text.trimmed : found.joined(separator: " ")
        find()
    }

    /// Whatever is in the field: a link is looked at, several wait for their format, words are searched for.
    func find() {
        place = .home
        suggest.close(settled: urlText)
        switch Finder.meaning(urlText) {
        case .nothing: clearInfo()
        case .words(let words): search(words)
        case .links(let all):
            clearInfo()
            listing = Listing(kind: .links, videos: all.map(FoundVideo.init(link:)))
            picks = listing?.videos ?? []
        case .link:
            keepChoice()
            subject = nil
            picks = []
            listing = nil
            tail?.stop()
            tail = nil
            lists?.stop()
            lists = nil
            isOld = false
            isSearching = false
            searchError = nil
            analyze()
        }
    }

    /// The field has changed. A link that appears in one piece was pasted, not typed: it is looked at right away.
    func textChanged(from old: String, to new: String) {
        if !new.trimmed.isEmpty { YouTubeLine.wake() }
        if new.trimmed.isEmpty {
            if !old.trimmed.isEmpty, listing?.isOwn != true { clearInfo() }
            return
        }
        let kept = old.commonPrefix(with: new).count
        let tail = zip(old.dropFirst(kept).reversed(), new.dropFirst(kept).reversed()).prefix { $0 == $1 }.count
        guard new.count - kept - tail > 3 else {
            if !links.isEmpty, info != nil { clearInfo() }
            return
        }
        // Pasted right behind the old link, without a space: the new one is meant.
        let added = String(new.dropFirst(kept).dropLast(tail))
        let glued = kept > 0 && kept == old.count && old.last?.isWhitespace == false && added.first?.isWhitespace == false
            && !YTDLP.links(in: added).isEmpty
        let text = glued ? added : new
        let found = YTDLP.links(in: text)
        guard !found.isEmpty else { return }
        if found.count == 1, found[0] == analyzedURL || found[0] == analyzingURL {
            if new != found[0] { urlText = found[0] }
            return
        }
        if found.count > 1, listing?.kind == .links, listing?.videos.map(\.link) == found { return }
        open(text)
    }

    private func lookKey(_ link: String) -> String { link + (options.playlist ? "|list" : "") }

    /// The ticks of a playlist outlive a look at something else.
    private func keepChoice() {
        guard let link = analyzedURL, info?.isPlaylist == true else { return }
        looks[lookKey(link)]?.choice = playlistChoice
    }

    /// Finds out everything about the video in question. `known`: what was found a moment ago will do.
    func analyze(known: Bool = false, after pause: Double = 0) {
        let url = targetURL
        guard !url.isEmpty, subject != nil || links.isEmpty, let ytdlp = tools.ytdlp else { return }
        analyzeTask?.cancel()
        analyzeError = nil
        resetForVideo()
        if known, let look = looks[lookKey(url)], Date().timeIntervalSince(look.date) < Self.fresh {
            isAnalyzing = false
            analyzingURL = nil
            show(look, for: url)
            return
        }
        isAnalyzing = true
        analyzingURL = url
        info = nil
        analyzeTask = Task {
            // Clicking through the pictures doesn't ask about each of them.
            if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }
            if Task.isCancelled { return }
            do {
                let data = try await inquire(url, options, ytdlp)
                if Task.isCancelled { return }
                try accept(data, for: url)
            } catch {
                if !Task.isCancelled { analyzeError = error.localizedDescription }
            }
            if !Task.isCancelled {
                isAnalyzing = false
                analyzingURL = nil
            }
        }
    }

    private static let fresh: TimeInterval = 30 * 60

    /// Until then YouTube is asked with the account at once: it has just taken this network for a robot's.
    @ObservationIgnored private var refusedUntil = Date.distantPast
    /// The videos that YouTube shows only to somebody it knows.
    @ObservationIgnored private var onlyKnown: Set<String> = []

    /// Asks the engine about one link; the account comes in only where nothing else helps.
    private func inquire(_ url: String, _ o: DownloadOptions, _ ytdlp: URL) async throws -> Data {
        let known = account.signedIn && YouTubeAccount.isYouTube(url) || o.cookies.isUsable
        if known, YTDLP.asksAlone(url, playlist: o.playlist), Date() > refusedUntil, !onlyKnown.contains(lookKey(url)) {
            var nobody = o
            nobody.cookies = .none
            let r = try await ProcessRunner.run(ytdlp, YTDLP.analyzeArgs(url: url, o: nobody, tools: tools), environment: ToolLocator.environment)
            try Task.checkCancellation()
            if r.status == 0 { return r.stdout }
            guard YTDLP.needsAccount(r.stderr) else { throw EngineError(text: YTDLP.friendlyError(r.stderr)) }
            if r.stderr.contains("not a bot") { refusedUntil = Date().addingTimeInterval(Self.fresh) } else { onlyKnown.insert(lookKey(url)) }
        }
        let session = account.lend(for: url)
        var worked = false
        defer { if let session { account.takeBack(session, worked: worked) } }
        let r = try await ProcessRunner.run(ytdlp, YTDLP.analyzeArgs(url: url, o: o, tools: tools, session: session), environment: ToolLocator.environment)
        worked = r.status == 0
        guard worked else { throw EngineError(text: YTDLP.friendlyError(r.stderr, signedIn: session != nil)) }
        return r.stdout
    }

    /// Shows what the engine has found out about a link.
    func accept(_ analysis: Data, for url: String) throws {
        show(remember(analysis, try YTDLP.parseInfo(analysis), lookKey(url)), for: url)
    }

    @discardableResult
    private func remember(_ analysis: Data, _ found: VideoInfo, _ key: String) -> Look {
        let look = Look(json: YTDLP.jsonLine(analysis) ?? analysis, info: found, date: Date(),
                        choice: PlaylistChoice(count: found.entries.count, skipDownloaded: options.skipDownloaded))
        if looks.count > 30, let oldest = looks.min(by: { $0.value.date < $1.value.date })?.key { looks[oldest] = nil }
        looks[key] = look
        if !found.isPlaylist { Titles.shared.looked(found); Makers.shared.looked(found) }
        return look
    }

    private func show(_ look: Look, for url: String) {
        info = look.info
        analyzedURL = url
        infoJSON = look.info.isPlaylist ? nil : look.json
        playlistJSON = look.info.isPlaylist ? look.json : nil
        playlistChoice = look.choice
        playlistChoice.skipDownloaded = options.skipDownloaded
        infoFetchedAt = look.date
        refreshDownloaded()
        if url == normalizedURL, subject == nil || subject?.link == url { showLink(look.info, url) }
    }

    /// The field's own link: the video with others of its channel, or the whole playlist.
    private func showLink(_ info: VideoInfo, _ url: String) {
        if info.isPlaylist {
            subject = nil
            listing = Listing(kind: .playlist, videos: info.entries.map(FoundVideo.init))
            return
        }
        let v = FoundVideo(info: info, link: url)
        subject = v
        if listing?.kind == .link, listing?.videos.first?.link == url { return }
        listing = Listing(kind: .link, videos: [v])
        guard let channel = info.channelLink, YouTubeAccount.isYouTube(url), YouTubeAccount.isYouTube(channel) else { return }
        // A followed channel's latest are known already; the older ones come when somebody scrolls that far.
        let known = channels[channel]?.videos ?? []
        listing?.others = known.filter { $0.key != v.key && !$0.upcoming }
        guard known.isEmpty || known.count >= Self.full else { return }
        let list = pages(Finder.videosPage(channel), after: known, but: v, of: Channel(link: channel, name: v.channel ?? ""))
        tail?.stop()
        tail = list
        list.came = { [weak self, weak list] new in
            guard let self, let list, tail === list, listing?.kind == .link else { return }
            listing?.others += new.filter { !$0.upcoming }
            lengthen()
        }
        if known.isEmpty { list.more() }
    }

    struct EngineError: LocalizedError { let text: String; var errorDescription: String? { text } }

    /// One question to the engine. `account`: the page belongs to the signed-in account.
    private func ask(_ args: [String], account own: String? = nil) async throws -> Data {
        guard let ytdlp = tools.ytdlp else { throw EngineError(text: L("e.engineMissing")) }
        let session = own.flatMap(account.lend)
        var worked = false
        defer { if let session { account.takeBack(session, worked: worked) } }
        let r = try await ProcessRunner.run(ytdlp, Finder.signed(args, session), environment: ToolLocator.environment)
        worked = r.status == 0
        guard worked else { throw EngineError(text: YTDLP.friendlyError(r.stderr, signedIn: session != nil)) }
        return r.stdout
    }

    /// The channels with such a name: straight from YouTube, or else from the engine.
    private func channels(called words: String, count: Int = 20) async throws -> [Channel] {
        if let found = try await YouTubeLine.channels(words, count: count) { return found }
        return try Finder.channels(await ask(Finder.channelArgs(words, count: count)))
    }

    /// A channel with its latest videos, in the same two ways.
    private func latest(_ link: String) async throws -> Channel {
        if let c = try await YouTubeLine.channel(link) { return c }
        return try Finder.channel(await ask(Finder.latestArgs(link)), link: link)
    }

    private func waitsForSignIn(_ error: String?) -> Bool { error.map(YTDLP.wantsCookies) ?? false }

    /// What stopped because YouTube wanted to know who is watching goes on by itself.
    func signInFinished() {
        feedLooked = .distantPast
        Task { await syncAccount(olderThan: 0) }
        if waitsForSignIn(analyzeError) { analyze() }
        if let shelf, listing?.videos.isEmpty != false, lists?.items.isEmpty != false { open(shelf) }
        // The player asks after the panel has begun to, so that YouTube is asked once.
        if case .failed(let why) = watch.phase, waitsForSignIn(why) { watch.retry(again: false) }
        for t in downloads.tasks where t.status == .failed && waitsForSignIn(t.errorMessage) { downloads.retry(t) }
    }

    // MARK: Searching and choosing

    func search(_ words: String) {
        clearInfo()
        place = .home
        listing = Listing(kind: .search(words))
        begin(pages(Finder.search(words)), as: "search|" + words.lowercased())
    }

    /// The list on the home page: its first videos, and more of them whenever its end comes into sight.
    /// `key`: under which name it is kept for the next time. `own`: it belongs to the account.
    private func begin(_ list: LongList<FoundVideo>, as key: String, own: Bool = false) {
        tail = list
        touched = false
        let old = kept.read(key, own: own)
        isOld = !old.isEmpty
        isSearching = old.isEmpty
        if !old.isEmpty {
            listing?.videos = old
            suggestFirst()
        }
        list.came = { [weak self, weak list] new in
            guard let self, let list, tail === list, let shown = listing?.videos else { return }
            if isOld, list.error != nil {
                // Without a connection the old list stays, and its end tells why. Without a sign-in it isn't the user's any more.
                guard waitsForSignIn(list.error) else { return }
                listing?.videos = []
                isOld = false
                isSearching = true
            }
            if isOld || isSearching, list.error == nil { kept.keep(key, new, own: own) }
            if isOld, !touched {
                listing?.videos = new
                if place == .home, let s = subject, !new.contains(where: { $0.key == s.key }) { subject = nil }
                suggestFirst()
            } else {
                // Nothing is moved that somebody may be reading.
                let there = Set(shown.map(\.key))
                listing?.videos += new.filter { !there.contains($0.key) }
            }
            isOld = false
            lengthen()
            guard isSearching else { return }
            isSearching = false
            if new.isEmpty { searchError = list.error }
            suggestFirst()
        }
        list.more()
    }

    /// The first video of a new list goes to the side panel. It is looked at closely once somebody clicks it: that takes a megabyte,
    /// which the pictures need more.
    private func suggestFirst() {
        if place == .home, subject == nil, picks.isEmpty, let first = listing?.videos.first(where: { !$0.upcoming }) { offer(first) }
    }

    /// One of the groups below the field was chosen.
    /// `anew`: also when it was open a moment ago.
    func open(_ t: Topic, _ part: Topic.Part? = nil, anew: Bool = false) {
        guard let part = part ?? t.parts.first else { return }
        leaveField(for: .topic(t, part))
        let words = part.searches
        topicLists = topicLists.filter { $0.value.since.timeIntervalSinceNow > -900 }
        if !anew, let old = topicLists[words.joined(separator: "|")]?.list, !old.items.isEmpty {
            tail = old
            listing?.videos = old.items
            suggestFirst()
            return
        }
        let straight = TopicFeed.Straight()
        let feed = TopicFeed(words, daily: t.daily) { [weak self] pages, places in
            do { return try await straight.look(pages, places) } catch is YouTubeLine.Strange {}
            guard let ytdlp = self?.tools.ytdlp else { throw EngineError(text: L("e.engineMissing")) }
            return try await TopicFeed.ask(ytdlp, words, pages, places)
        }
        let list = LongList(bring: feed.next)
        topicLists[words.joined(separator: "|")] = (list, Date())
        begin(list, as: "topic|" + words.joined(separator: "|"))
    }

    /// Going to and fro between topics doesn't ask for the same again.
    @ObservationIgnored private var topicLists: [String: (list: LongList<FoundVideo>, since: Date)] = [:]

    /// Something of the signed-in account.
    func open(_ s: Shelf) {
        leaveField(for: .shelf(s))
        if s == .playlists {
            let all = LongList(read: FoundList.init(line:), open: reader(s.link, account: true))
            lists = all
            oldLists = kept.read(s.link, own: true, as: FoundList.self)
            all.came = { [weak self, weak all] new in
                guard let self, let all, lists === all, all.error == nil else { return }
                if all.items.count == new.count { kept.keep(s.link, new, own: true) }
            }
            all.more()
        } else {
            begin(pages(s.link, account: true), as: s.link, own: true)
        }
    }

    private func leaveField(for kind: Listing.Kind) {
        suggest.close(settled: "")
        clearInfo()
        place = .home
        panelOpen = false
        listing = Listing(kind: kind)
        urlText = ""
    }

    /// What is chosen in the sidebar although it stands on the home page.
    var shelf: Shelf? { if isAt(.home), case .shelf(let s) = listing?.kind, s != .forYou { s } else { nil } }
    func isShown(_ c: Channel) -> Bool { if isAt(.home), case .channel(let open) = listing?.kind { ChannelStore.same(open.link, c.link) } else { false } }

    private func pages(_ what: String, after: [FoundVideo] = [], but: FoundVideo? = nil, of c: Channel? = nil, account own: Bool = false) -> LongList<FoundVideo> {
        LongList(after: after, but: but, read: { Finder.video($0, channel: (c?.name.nonEmpty, c?.link)) },
                 straight: own ? nil : YouTubeLine.Pages(what).map { p in { [weak self] in
                     do {
                         let page = try await p.more()
                         if let c, let o = p.owner { self?.meet(o, c) }
                         return page?.videos
                     } catch let e as YouTubeLine.Strange {
                         if let c { Task { await self?.meet(c) } }
                         throw e
                     }
                 } }, open: reader(what, account: own))
    }

    /// The channel on the page gets its picture and its followers. `known`: its first page has told them.
    private func meet(_ known: Channel, _ c: Channel) {
        guard case .channel(var open) = listing?.kind, open.link == c.link, open.picture == nil || open.followers == nil else { return }
        open.picture = open.picture ?? known.picture
        open.followers = open.followers ?? known.followers
        listing?.kind = .channel(open)
    }

    private func meet(_ c: Channel) async {
        if c.picture == nil || c.followers == nil, let data = try? await ask(Finder.latestArgs(c.link, count: 1)), let look = try? Finder.channel(data, link: c.link) { meet(look, c) }
    }

    private func reader(_ what: String, account own: Bool = false) -> (Int) throws -> PageReader {
        { [weak self] from in
            guard let self, let ytdlp = tools.ytdlp else { throw EngineError(text: L("e.engineMissing")) }
            let args = Finder.pagesArgs(what, from: from)
            guard own else { return try PageReader(ytdlp, args, environment: ToolLocator.environment) }
            guard let session = account.lend(for: what) else { throw EngineError(text: L("yt.needs")) }
            do {
                return try PageReader(ytdlp, Finder.signed(args, session), environment: ToolLocator.environment) { [account] worked in
                    Task { @MainActor in account.takeBack(session, worked: worked) }
                }
            } catch {
                account.takeBack(session, worked: false)
                throw error
            }
        }
    }

    // MARK: The account

    /// What the account's channels have brought, newest first.
    private var feed: [FoundVideo] {
        feedTop + (older[Shelf.feed]?.items ?? [])
    }

    /// The last look at the account's new videos has brought none at all. To somebody it doesn't know, YouTube sends an empty page and no error.
    private var feedIsSilent = false
    /// YouTube doesn't know the saved sign-in any more: there were channels or videos before.
    var accountIsLost: Bool { account.signedIn && feedIsSilent && !(feed.isEmpty && subscriptions.channels.isEmpty) }
    /// Why nothing comes from the account. One that has never shown anything may simply have no subscriptions.
    var accountProblem: String? {
        guard account.signedIn else { return nil }
        if accountIsLost { return L("acc.again") }
        if feedIsSilent, subscriptions.checked != nil { return L("acc.silent") }
        return feed.isEmpty ? older[Shelf.feed]?.error : nil
    }

    /// What is new, in the followed channels and in the account's.
    func lookAround() async {
        async let own: Void = syncAccount()
        await refreshChannels()
        await own
    }

    /// The channels the account is subscribed to, a few times a day, and what is new in them, each time the followed ones are looked at.
    func syncAccount(olderThan age: TimeInterval = 1800) async {
        guard tools.ready, account.signedIn else { return }
        if Date().timeIntervalSince(feedLooked) > age { lookAtFeed() }
        guard !subscriptions.isBusy, subscriptions.checked.map({ Date().timeIntervalSince($0) > (age == 0 ? 0 : 6 * 3600) }) ?? true else { return }
        subscriptions.isBusy = true
        defer { subscriptions.isBusy = false }
        guard let data = try? await ask(Finder.subscriptionArgs, account: Shelf.subscriptions), account.signedIn, let all = try? Finder.channels(data) else { return }
        subscriptions.take(all)
    }

    private func lookAtFeed() {
        feedLooked = Date()
        feedLook?.stop()
        let list = LongList(read: { line in
            // Shorts stand between the videos without a date and without a name.
            Finder.video(line, channel: (nil, nil)).flatMap { $0.link.contains("/shorts/") ? nil : $0 }
        }, open: reader(Shelf.feed, account: true))
        feedLook = list
        list.came = { [weak self, weak list] new in
            guard let self, let list else { return }
            if feedLook === list { settle(list, new); return }
            guard older[Shelf.feed] === list else { return }
            if list.error == nil { retried.remove(Shelf.feed) } else if retried.contains(Shelf.feed) { skipped.insert(Shelf.feed) }
            goOnWithNews()
            lengthen()
        }
        // Until there is something, the page shows that it is on its way.
        if older[Shelf.feed]?.items.isEmpty != false { older[Shelf.feed] = list }
        list.more()
    }

    /// The first page of a new look: only what is new goes on top, so that nobody loses the place where they are reading.
    private func settle(_ list: LongList<FoundVideo>, _ new: [FoundVideo]) {
        feedLook = nil
        if list.error == nil { feedIsSilent = new.isEmpty && list.hasEnded }
        let there = Set(feed.map(\.key))
        if older[Shelf.feed] !== list, !there.isEmpty {
            guard list.error == nil, !new.isEmpty else { return }
            if new.contains(where: { there.contains($0.key) }) {
                feedTop = new.filter { !there.contains($0.key) } + feedTop
                list.stop()
                return
            }
        }
        feedTop = []
        older[Shelf.feed] = list
        skipped.remove(Shelf.feed)
        goOnWithNews()
        if subject == nil, picks.isEmpty, place == .home, listing == nil, let first = news.videos.first { offer(first) }
    }

    /// Everything that came from the account goes with it.
    func signOut() {
        account.signOut()
        subscriptions.forget()
        feedLook?.stop()
        feedLook = nil
        feedTop = []
        oldLists = []
        kept.forgetOwn()
        feedIsSilent = false
        feedLooked = .distantPast
        older.removeValue(forKey: Shelf.feed)?.stop()
        skipped.remove(Shelf.feed)
        if case .shelf = listing?.kind { clearInfo() }
    }

    /// All videos of a followed channel that are known: the latest, and the older ones that came while scrolling.
    func videos(of c: Channel) -> [FoundVideo] { known(c).videos }

    private func known(_ c: Channel) -> (videos: [FoundVideo], turns: [Int]) {
        guard let old = older[c.link] else { return (c.videos, []) }
        let keys = Set(c.videos.map(\.key))
        // New videos push the last ones out of the latest; they still stand before the older ones.
        let pushed = old.before.suffix(from: old.before.lastIndex { keys.contains($0.key) }.map { $0 + 1 } ?? 0)
        let rest = zip(old.items, old.turns).filter { !keys.contains($0.0.key) }
        return (c.videos + pushed + rest.map(\.0), [Int](repeating: 0, count: c.videos.count + pushed.count) + rest.map(\.1))
    }

    /// Fewer than were asked for: the channel has no others.
    private static let full = 20

    /// The end of a followed channel's list comes into sight. The older videos are only looked at: they are neither news nor downloaded by themselves.
    func more(of c: Channel, again: Bool = false) {
        guard c.videos.count >= Self.full else { return }
        if channels.busy.contains(c.link) { later.insert(c.link); return }
        let list = older[c.link] ?? pages(Finder.videosPage(c.link), after: c.videos, of: c)
        if older[c.link] == nil {
            older[c.link] = list
            list.came = { [weak self, weak list] _ in
                guard let self, let list, older[c.link] === list else { return }
                if list.error == nil { retried.remove(c.link) } else if retried.contains(c.link) { skipped.insert(c.link) }
                goOnWithNews()
                lengthen()
            }
        }
        // An engine that waits takes memory: only the last few may.
        awake.removeAll { $0 == c.link }
        for link in awake.dropLast(4) where older[link]?.isBusy != true { older[link]?.stop(); awake.removeAll { $0 == link } }
        awake.append(c.link)
        list.more(again: again)
    }

    /// What is new in all followed channels and, behind it, everything older.
    var news: News {
        var runs = channels.all.map { c in
            let k = known(c)
            return News.Run(link: c.link, videos: k.videos, turns: k.turns,
                            goesOn: c.videos.count >= Self.full && older[c.link]?.hasEnded != true && !skipped.contains(c.link))
        }
        if account.signedIn, !feed.isEmpty {
            let all = feed, list = older[Shelf.feed], turns = list?.turns ?? []
            runs.append(News.Run(link: Shelf.feed, videos: all, turns: [Int](repeating: 0, count: max(all.count - turns.count, 0)) + turns, certain: true,
                                 goesOn: list?.items.isEmpty == false && list?.hasEnded != true && !skipped.contains(Shelf.feed)))
        }
        return News(runs)
    }

    var newsTail: ListTail {
        let next = news.next, lists = next.compactMap { older[$0] }
        let busy = lists.contains(where: \.isBusy) || next.contains(where: channels.busy.contains)
        return ListTail(isBusy: busy, hasEnded: next.isEmpty, error: busy ? nil : lists.compactMap(\.error).first)
    }

    /// The end of the news comes into sight.
    func moreNews(again: Bool = false) {
        let now = news, failed = now.next.filter { older[$0]?.error != nil }
        // What went wrong stands at the end of the list, with a button beside it.
        guard failed.isEmpty || again else { newsGoal = nil; return }
        if newsGoal == nil { newsGoal = now.videos.count + News.step }
        retried.formUnion(failed)
        for c in now.next.compactMap({ channels[$0] }) { more(of: c, again: again) }
        if now.next.contains(Shelf.feed) { older[Shelf.feed]?.more(again: again) }
    }

    /// Older videos of a channel have come, or can't come: is that enough for the news?
    private func goOnWithNews() {
        guard let goal = newsGoal else { return }
        let now = news
        if now.next.isEmpty || now.videos.count >= goal { newsGoal = nil } else { moreNews() }
    }

    private var sourceVideos: [FoundVideo] {
        switch source {
        case .list: listing?.all ?? []
        case .channel(let link): channels[link].map(videos) ?? []
        case .news: news.videos
        case nil: []
        }
    }

    /// The player goes through a list that may have become longer since.
    @discardableResult private func lengthen() -> Bool {
        guard let last = watch.list.last?.video?.key else { return false }
        let all = sourceVideos
        guard let i = all.lastIndex(where: { $0.key == last }), i + 1 < all.count else { return false }
        let there = Set(watch.list.map(\.key))
        let new = all[(i + 1)...].filter { !there.contains(Watch.Item.video($0).key) }
        watch.extend(new)
        return !new.isEmpty
    }

    var watchTail: ListTail? {
        guard let last = watch.list.last?.video?.key, sourceVideos.contains(where: { $0.key == last }) else { return nil }
        switch source {
        case .list: return tail?.tail
        case .channel(let link): return older[link]?.tail
        case .news: return newsTail
        case nil: return nil
        }
    }

    /// The end of the player's list comes into sight, or is about to be played.
    func moreToWatch(again: Bool = false) {
        guard let last = watch.list.last?.video?.key, sourceVideos.contains(where: { $0.key == last }), !lengthen() else { return }
        switch source {
        case .list: tail?.more(again: again)
        case .channel(let link): if let c = channels[link] { more(of: c, again: again) }
        case .news: moreNews(again: again)
        case nil: break
        }
    }

    /// A line below the search field was chosen.
    func take(_ row: Suggester.Row) {
        switch row {
        case .words(let s):
            urlText = s.words
            find()
        case .channel(let c):
            if channels[c.link] != nil {
                suggest.close()
                urlText = ""
                clearInfo()
                go(.channel(c.link))
            } else {
                visit(c)
            }
        }
    }

    /// The latest videos of a channel the user doesn't follow (yet).
    func visit(_ c: Channel) {
        urlText = c.name
        suggest.close(settled: c.name)
        clearInfo()
        place = .home
        panelOpen = false
        listing = Listing(kind: .channel(c))
        begin(pages(Finder.videosPage(c.link), of: c), as: "channel|" + c.link)
        // Its picture and its followers come with the first page, or a moment later.
        if YouTubeLine.Pages(Finder.videosPage(c.link)) == nil { Task { await meet(c) } }
    }

    /// The channel's own page here if it is followed, otherwise its videos.
    func enter(_ c: Channel) {
        if let own = channels[c.link] {
            suggest.close(settled: "")
            go(.channel(own.link))
        } else { visit(c) }
    }

    /// The video behind a link, on the home page, as if the link had been pasted.
    func openHere(_ link: String) {
        panelOpen = false
        picks = []
        open(link)
    }

    /// Shows a video in the side panel without asking the site about it: nobody has clicked it yet.
    func offer(_ v: FoundVideo?) {
        keepChoice()
        analyzeTask?.cancel()
        isAnalyzing = false
        analyzingURL = nil
        analyzeError = nil
        showChoices = false
        subject = v
        if let v, v.link != analyzedURL { resetForVideo() }
        if let v, looks[lookKey(v.link)] != nil || tab == .custom { analyze(known: true) }
    }

    /// A click on a picture: the video goes to the side panel and is looked at closely.
    func choose(_ v: FoundVideo, open: Bool = true) {
        if open { panelOpen = true }
        picks = []
        showChoices = false
        guard subject?.key != v.key || (currentInfo == nil && !isAnalyzing) else { return }
        keepChoice()
        subject = v
        analyze(known: true, after: 0.25)
    }

    /// With Command, or once something is ticked, a click ticks one video; with Shift, everything from the last one to this one.
    func click(_ v: FoundVideo, in list: [FoundVideo], _ held: NSEvent.ModifierFlags? = nil) {
        touched = true
        // The keys held at the moment of the click itself.
        let keys = held ?? NSApplication.shared.currentEvent?.modifierFlags ?? []
        if keys.contains(.shift), !keys.contains(.command), let from = list.firstIndex(where: { $0.key == lastTicked }),
           let to = list.firstIndex(where: { $0.key == v.key }), !picks.isEmpty {
            for w in list[min(from, to)...max(from, to)] where !isPicked(w) { picks.append(w) }
            lastTicked = v.key
        } else if keys.contains(.command) || keys.contains(.shift) || !picks.isEmpty {
            toggle(v)
        } else {
            choose(v)
        }
    }

    func isPicked(_ v: FoundVideo) -> Bool { picks.contains { $0.key == v.key } }

    func toggle(_ v: FoundVideo) {
        touched = true
        if isPicked(v) { picks.removeAll { $0.key == v.key } } else { picks.append(v) }
        lastTicked = v.key
    }

    /// Ticks them all, or none if they all are.
    func toggleAll(_ videos: [FoundVideo]) {
        touched = true
        let every = videos.allSatisfy(isPicked)
        picks = every ? [] : videos
        lastTicked = nil
        if !picks.isEmpty { panelOpen = true }
    }

    func go(_ to: Place) {
        suggest.close(settled: urlText)
        // Home on Home: back to the news.
        if to == .home, place == .home, listing != nil || !urlText.isEmpty { urlText = ""; clearInfo() }
        guard to != place else { return }
        if place == .home { left = (subject, picks) }
        if to == .watch { backTo = place }
        picks = []
        panelOpen = false
        place = to
        switch to {
        case .home:
            // Everything is as it was left.
            if listing?.kind == .playlist { subject = nil; analyze(known: true) } else { offer(left.0 ?? (listing == nil ? news.videos : listing?.videos ?? []).first { !$0.upcoming }) }
            picks = left.1
        case .downloads: looked()
        case .library:
            looked()
            reloadLibrary()
        case .channel(let link):
            channels.opened(link)
            offer(channels[link]?.videos.first { !$0.upcoming })
            Task { await lookAt(link, olderThan: 300) }
        default: break
        }
    }

    /// Asks again: about the video, the words in the field, or the channels when there is neither.
    func reload() {
        if place == .home, listing == nil, subject == nil || urlText.trimmed.isEmpty { Task { await syncAccount(olderThan: 0) }; Task { await refreshChannels(olderThan: 0) } }
        else if place == .home, case .topic(let t, let part) = listing?.kind { open(t, part, anew: true) }
        else if place == .home, case .shelf(let s) = listing?.kind { open(s) }
        else if case .channel(let link) = place { Task { await lookAt(link, olderThan: 0) } }
        else if place == .home, case .channel(let c) = listing?.kind { visit(c) }
        else if case .words(let words) = Finder.meaning(urlText), place == .home { search(words) }
        else { analyze() }
    }

    /// The whole channel with all its lists, as a playlist to tick.
    func openWhole(_ channel: Channel) { open(channel.link) }

    func copy(_ link: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        say(L("watch.copied"))
    }

    /// Where a saved file came from. Other sites than YouTube are only known while the download is in the list.
    func link(of f: SavedFile) -> String? {
        f.link ?? downloads.tasks.first { t in t.source == nil && !t.isPlaylist && t.outputFiles.contains { $0.path == f.path } }?.url
    }

    func say(_ text: String) {
        toastTask?.cancel()
        toast = text
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.6))
            if !Task.isCancelled { toast = nil }
        }
    }

    func saveMine() {
        guard options.mode != .manual else { return }
        var o = options
        o.clip = nil
        mine = o
        if let data = try? JSONEncoder().encode(o) { UserDefaults.standard.set(data, forKey: Self.mineKey) }
        last = .mine
        say(L("mine.saved", L("to.mine")))
    }

    // MARK: Channels

    func lookAt(_ link: String, olderThan age: TimeInterval) async {
        guard let c = channels[link], !channels.busy.contains(c.link), c.checked.map({ Date().timeIntervalSince($0) > age }) ?? true else { return }
        channels.busy.insert(c.link)
        defer {
            channels.busy.remove(c.link)
            if later.remove(c.link) != nil, let now = channels[link] { more(of: now) }
        }
        guard let look = try? await latest(c.link) else { return }
        let old = Set(c.fresh.map(\.key))
        let wanted = channels.update(c.link, with: look)
        let news = channels[c.link]?.fresh.filter { !old.contains($0.key) && !$0.upcoming } ?? []
        if case .channel(let open) = place, ChannelStore.same(open, c.link) { channels.opened(c.link) }
        guard tools.ready else { return }
        // The oldest first: they were made to be watched in that order.
        for v in wanted.reversed() { enqueue(v, options(for: last), nil, last) }
        if let first = wanted.first ?? news.first {
            Task {
                let body = !wanted.isEmpty ? L("ch.autoStarted", "\(wanted.count)") : news.count == 1 ? await Titles.shared.named(first) : L("notif.news", "\(news.count)")
                Notices.shared.post(Notice(kind: .news, title: c.name, body: body, picture: first.cover, pile: c.link, info: ["channel": c.link]))
            }
        }
    }

    /// A few at a time. With the engine only two: each of them keeps the Mac busy.
    func refreshChannels(olderThan age: TimeInterval = 1800) async {
        guard tools.ready else { return }
        let few = YouTubeLine.isOn ? 6 : 2
        let links = channels.all.map(\.link)
        await withTaskGroup(of: Void.self) { group in
            for (i, link) in links.enumerated() {
                if i >= few { await group.next() }
                group.addTask { await self.lookAt(link, olderThan: age) }
            }
        }
    }

    func follow(_ c: Channel) {
        guard channels[c.link] == nil else { return }
        channels.follow(c)
        say(L("ch.followed", c.name))
        Notices.shared.ask()
        Task { await lookAt(c.link, olderThan: 0) }
    }

    func unfollow(_ c: Channel) {
        channels.unfollow(c.link)
        older.removeValue(forKey: c.link)?.stop()
        newsGoal = nil
        skipped.remove(c.link)
        retried.remove(c.link)
        if case .channel(let open) = place, ChannelStore.same(open, c.link) { go(.home) }
        say(L("ch.unfollowed", c.name))
    }

    /// For the field where a channel is added: a link leads to one, a name to several.
    func findChannels(_ text: String) async throws -> [Channel] {
        switch Finder.meaning(text) {
        case .nothing: return []
        case .words(let words): return try await channels(called: words)
        case .link(let link): return [try await latest(link)]
        case .links(let all): return try await findChannels(all[0])
        }
    }

    // MARK: Library

    func reloadLibrary() {
        let finished = downloads.tasks.filter { $0.status == .done }.flatMap { t in t.outputFiles.map { (path: $0.path, key: t.videoKeys[$0.path] ?? t.sourceKey) } }
        library.reload(finished + downloads.history.all)
    }

    /// Any saved file of a video, the newest one.
    func saved(_ v: FoundVideo) -> SavedFile? { v.historyKey.flatMap { k in library.newest[k] } }

    /// The file in the side panel: the one that was clicked, or the newest.
    var chosenFile: SavedFile? { library.files.first { $0.path == fileID } ?? library.files.first }

    // MARK: Watching

    /// Plays a video that hasn't been downloaded. `show`: on its page, not only in the corner.
    func watch(_ v: FoundVideo, in list: [FoundVideo] = [], show: Bool = true) {
        guard !v.upcoming, !v.link.isEmpty else { return }
        switch place {
        case .watch: break   // from the list that is there
        case .channel(let link): source = .channel(link)
        default: source = listing == nil ? .news : .list
        }
        touched = true
        if show {
            watch.out = false
            go(.watch)
            choose(v, open: false)
        }
        watch.open(.video(v), list: list.map(Watch.Item.video))
        if list.suffix(3).contains(v) { moreToWatch() }
    }

    /// The videos among which this one stands on the page.
    func neighbours(of v: FoundVideo) -> [FoundVideo] {
        let all: [FoundVideo] = switch place {
        case .channel(let link): channels[link].map(videos) ?? []
        case .watch: watch.list.compactMap(\.video)
        default: listing?.all ?? news.videos
        }
        return all.contains { $0.key == v.key } ? all : []
    }

    /// From the corner, or from the small window, back to the page.
    func showWatch() {
        guard let item = watch.item else { return }
        let was = watch.out
        watch.out = false
        go(.watch)
        if let v = item.video { choose(v, open: false) }
        if was { front() }
    }

    /// The video in the player is the one the side panel is about, so that a part of it can be marked while watching.
    var marksParts: Bool { clipLimit != nil && watch.phase == .ready && !watch.live && watch.item?.video.map { FoundVideo.key(of: targetURL) == $0.key } == true }

    /// The part to download begins, or ends, at what is seen now.
    func markPart(end: Bool) {
        guard marksParts, let total = clipLimit else { return }
        let now = end ? watch.time.rounded(.up) : watch.time.rounded(.down), old = options.clip
        let part = end ? ClipRange(start: old.map { $0.start < now ? $0.start : 0 } ?? 0, end: max(now, 1)) : ClipRange(start: now, end: old.map { $0.end > now ? $0.end : total } ?? total)
        options.clip = part.inside(total)
        tab = .custom
        watch.show("scissors", (options.clip ?? ClipRange(start: 0, end: total)).title)
    }

    /// The picture of this moment as a file beside the downloads.
    func savePicture() async {
        guard let item = watch.item else { return }
        let at = ClipTime.text(watch.time.rounded(.down)).replacingOccurrences(of: ":", with: ".")
        let clean = String(item.title.map { "/:\\\n".contains($0) ? " " : $0 }.prefix(120))
        guard let picture = await watch.still() else { say(L("watch.noStill")); return }
        let folder = item.file.map { $0.url.deletingLastPathComponent() } ?? options.outputURL
        let good = await Task.detached {
            var to = folder.appending(path: "\(clean) \(at).png"), n = 2
            while FileManager.default.fileExists(atPath: to.path) { to = folder.appending(path: "\(clean) \(at) (\(n)).png"); n += 1 }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let d = CGImageDestinationCreateWithURL(to as CFURL, "public.png" as CFString, 1, nil) else { return false }
            CGImageDestinationAddImage(d, picture, nil)
            return CGImageDestinationFinalize(d)
        }.value
        say(good ? L("watch.stillSaved", folder.lastPathComponent) : L("watch.noStill"))
    }

    /// The link that opens the video at this moment.
    func copyMoment() {
        guard let v = watch.item?.video else { return }
        let link = YTDLP.youtubeID(v.link).map { "https://youtu.be/\($0)?t=\(Int(watch.time))" } ?? v.link
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        say(L("watch.copied"))
    }

    /// Whether the user is on this page, or went to the player from it.
    func isAt(_ p: Place) -> Bool { place == p || (place == .watch && backTo == p) }

    /// Back to where the user came from; the video goes on in the corner.
    func leaveWatch() { go(backTo == .watch ? .home : backTo) }

    /// Everything the engine knows about a video. `again`: what it said before is out of date.
    private func details(_ v: FoundVideo, again: Bool) async throws -> Data {
        let key = lookKey(v.link)
        func known() -> Data? { looks[key].flatMap { !$0.info.isPlaylist && Date().timeIntervalSince($0.date) < Self.fresh ? $0.json : nil } }
        if again { looks[key] = nil }
        else {
            // The side panel is asking about the same video already.
            if analyzingURL == v.link { await analyzeTask?.value }
            if let data = known() { return data }
            if analyzingURL == nil, targetURL == v.link, let analyzeError { throw EngineError(text: analyzeError) }
        }
        try Task.checkCancellation()
        guard let ytdlp = tools.ytdlp else { throw EngineError(text: L("e.engineMissing")) }
        var one = options
        one.playlist = false
        let data = try await inquire(v.link, one, ytdlp)
        remember(data, try YTDLP.parseInfo(data), key)
        return data
    }

    /// A saved video opens in the player the Mac has for such files, whichever the user has chosen there, or in the app's own one.
    var playsHere = UserDefaults.standard.bool(forKey: "playSavedHere") { didSet { UserDefaults.standard.set(playsHere, forKey: "playSavedHere") } }
    /// The tests put something else here, so that no other app opens.
    @ObservationIgnored var handOver: (URL) -> Bool = { NSWorkspace.shared.open($0) }

    /// The app that would open it, if that isn't this one. A song stays here: the Mac's own app for songs would put it into its library.
    func player(for f: SavedFile) -> URL? {
        f.isMusic ? nil : NSWorkspace.shared.urlForApplication(toOpen: f.url).flatMap { $0.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL ? nil : $0 }
    }

    /// The other one of the two players.
    func playOther(_ f: SavedFile, among shown: [SavedFile]? = nil) {
        if playsHere || f.isMusic { playOutside(f) } else { play(f, among: shown, here: true) }
    }

    private func playOutside(_ f: SavedFile) {
        if watch.wants { watch.pause() }
        if !handOver(f.url) { alert = AlertItem(title: L("error"), message: L(FileManager.default.fileExists(atPath: f.path) ? "lib.noPlayer" : "lib.gone")) }
    }

    /// In the app itself if macOS can play it or what is in it, otherwise in the Mac's own player for such files.
    /// `shown`: the files among which it stands on the page. `here`: the user is in the app's player already, or wants to be.
    func play(_ f: SavedFile, among shown: [SavedFile]? = nil, here: Bool = false) {
        guard FileManager.default.fileExists(atPath: f.path) else { alert = AlertItem(title: L("error"), message: L("lib.gone")); return }
        if !here, !playsHere, player(for: f) != nil { playOutside(f); return }
        let known: Set<String> = ["mp4", "m4v", "mov", "mp3", "m4a", "m4r", "aac", "wav", "aiff", "aif", "flac", "alac"]
        if known.contains(f.url.pathExtension.lowercased()) || Repack.needed(f.url), FileManager.default.fileExists(atPath: f.path) {
            watch.out = false
            go(.watch)
            watch.open(.file(f), list: library.row(f, among: shown).map(Watch.Item.file))
            return
        }
        playOutside(f)
    }

    func play(_ url: URL) {
        if let f = SavedFile(path: url.path, key: nil) { play(f) } else { alert = AlertItem(title: L("error"), message: L("lib.gone")) }
    }

    /// Makes a file for another device out of one that is already there.
    func convert(_ f: SavedFile, for d: Destination) {
        guard tools.ready, var o = d.conversion(options, mine: mine) else { return }
        o.outputPath = (f.path as NSString).deletingLastPathComponent
        if downloads.tasks.contains(where: { !$0.isFinished && $0.source?.path == f.path && $0.destination == d }) { say(L("toast.already")); return }
        let t = DownloadTask(url: f.link ?? f.url.absoluteString, title: f.title, thumbnail: f.cover, summary: d.about(o, nil), options: o, manualSpec: nil,
                             isPlaylist: false, formatKinds: [:], expect: DownloadExpectation(video: o.mode != .audioOnly))
        t.source = f.url
        t.sourceKey = f.key
        t.destination = d
        downloads.enqueue(t)
        say(L("toast.converting", d.forTitle))
    }

    // MARK: Telling the user

    /// The new videos have been seen where they are listed.
    func looked() {
        if fresh > 0, place == .downloads || place == .library, isWatched() { fresh = 0 }
    }

    /// The queue as a whole: what has ended, and the parts of what is under way.
    var dockSign: DockSign {
        let left = downloads.tasks.filter { $0.isActive || $0.status == .queued || $0.status == .waiting }
        guard left.contains(where: \.isActive) else { return DockSign(count: fresh) }
        let ended = Double(batch.done + batch.failed)
        let part = (ended + left.map { $0.indeterminate && $0.status != .converting ? 0 : $0.progress }.reduce(0, +)) / (ended + Double(left.count))
        // Sound comes after the picture, and putting them together after that: the line only ever goes forward.
        let all = batch.done + batch.failed + left.count
        line = (all, line.all == all ? max(line.part, part) : part)
        return DockSign(count: fresh, progress: (line.part * 50).rounded() / 50)
    }

    private func ended(_ t: DownloadTask) {
        if t.status == .done {
            batch.done += 1
            // Several files of one video are one video.
            if !t.outputFiles.isEmpty { fresh += max(1, t.videoKeys.isEmpty && t.isPlaylist ? t.outputFiles.count : Set(t.videoKeys.values).count) }
            looked()
        } else if t.status == .failed {
            batch.failed += 1
        }
        if let n = Notice.ended(t) { Notices.shared.post(n) }
        guard !downloads.tasks.contains(where: { $0.isActive || $0.status == .queued || $0.status == .waiting }) else { return }
        // For one or two their own messages are enough.
        if batch.done + batch.failed > 2, downloads.afterAll == .nothing {
            let sum = [L("notif.sum", "\(batch.done)"), batch.failed > 0 ? L("notif.sumFailed", "\(batch.failed)") : nil].compactMap { $0 }.joined(separator: ", ")
            Notices.shared.post(Notice(kind: .allDone, title: L(batch.failed > 0 ? "notif.ended" : "notif.allDone"), body: sum))
        }
        batch = (0, 0)
        line = (0, 0)
    }

    /// A short gap is nobody's business; a long one is told, and so is its end.
    /// The connection is back: what couldn't come is asked for again, without a button.
    private func goOn() {
        func lost(_ why: String?) -> Bool { why.map { $0.hasPrefix(L("yt.net")) } ?? false }
        if place == .home, lost(searchError) || lost(lists?.error) { reload() } else if lost(tail?.error) { tail?.more(again: true) }
        if lost(analyzeError) { analyze() }
        Task { await lookAround() }
    }

    private func network(_ online: Bool) {
        offlineTask?.cancel()
        if online {
            goOn()
            guard saidOffline else { return }
            saidOffline = false
            Notices.shared.post(Notice(kind: .online, title: L("notif.online"), body: L("notif.onlineText"), name: "network"))
        } else {
            offlineTask = Task {
                try? await Task.sleep(for: offlinePatience)
                let waiting = downloads.tasks.filter { $0.isActive || $0.status == .waiting || $0.status == .queued }.count
                guard !Task.isCancelled, waiting > 0 else { return }
                saidOffline = true
                Notices.shared.post(Notice(kind: .offline, title: L("notif.offline"), body: L("notif.offlineText", "\(waiting)"), name: "network"))
            }
        }
    }
    @ObservationIgnored var offlinePatience = Duration.seconds(8)

    /// The user has pressed a message or a button on it.
    func answer(_ button: String, _ info: [String: String]) {
        let file = info["file"].map { URL(fileURLWithPath: $0) }
        switch button {
        case "play": if let file { play(file) }
        case "finder": if let file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        case "retry": if let t = downloads.tasks.first(where: { $0.id.uuidString == info["task"] }) { downloads.retry(t) }
        case "signIn": showSignIn = true
        case "stay": stay()
        default:
            if let link = info["channel"] { if channels[link] != nil { go(.channel(link)) } } else { go(.downloads) }
        }
    }

    // MARK: When everything is done

    private func sayGoodbye(_ what: DownloadManager.AfterAll) {
        let at = Date().addingTimeInterval(60)
        goodbye = Goodbye(what: what, at: at)
        Notices.shared.post(Notice(kind: .leaving, title: L("notif.allDone"), body: what == .sleep ? L("bye.sleep") : L("bye.quit"), name: "leaving"))
        goodbyeTask = Task {
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            goodbye = nil
            leave(what)
        }
    }

    func stay() {
        goodbyeTask?.cancel()
        goodbye = nil
        Notices.shared.withdraw("leaving")
    }

    // MARK: Downloading

    /// One click on a device, or the big button of the user's own settings (nil): for everything that is chosen.
    func fetch(_ d: Destination?) {
        guard tools.ready else { return }
        if let d { last = d }
        let o = d.map(options(for:)) ?? options
        let spec = o.mode == .manual ? manualSpec.trimmed.nonEmpty : nil
        if isList {
            guard let n = chosenCount, n > 0 else { return }
            startDownload(as: o, to: d)
            say(L("toast.added", "\(n)"))
        } else if !picks.isEmpty {
            guard o.mode != .manual || spec != nil else {
                alert = AlertItem(title: L("e.noFormatTitle"), message: L("e.noFormatText"))
                return
            }
            let added = picks.filter { !(o.skipDownloaded && isSaved($0, o)) }.filter { enqueue($0, o, spec, d) }.count
            say(added == 0 ? L("toast.nothing") : L("toast.added", "\(added)"))
            picks = []
            panelOpen = false
            // They are in the list now; an empty field is ready for the next ones.
            if listing?.kind == .links { urlText = ""; clearInfo() }
        } else if let v = subject {
            take(v, o, spec, d)
        } else if !targetURL.isEmpty {
            startDownload(as: o, to: d)
        } else {
            say(L("pl.empty"))
        }
        showChoices = false
        Notices.shared.ask()
    }

    /// The button on a picture.
    func quick(_ v: FoundVideo, to d: Destination? = nil) {
        guard tools.ready else { return }
        if let d { last = d }
        take(v, options(for: last), nil, last)
        Notices.shared.ask()
    }

    private func take(_ v: FoundVideo, _ o: DownloadOptions, _ spec: String?, _ d: Destination?) {
        if o.mode == .manual, spec == nil {
            alert = AlertItem(title: L("e.noFormatTitle"), message: L("e.noFormatText"))
            return
        }
        guard enqueue(v, o, spec, d) else { say(L("toast.already")); return }
        let runs = downloads.job(v.key)?.isActive == true
        let what = d?.forTitle ?? L("tab.custom")
        say(L(runs ? "toast.running" : "toast.queued", what))
    }

    private func isSaved(_ v: FoundVideo, _ o: DownloadOptions) -> Bool {
        v.historyKey.flatMap { downloads.history.file($0, o.variant(manualSpec: nil)) } != nil
    }

    /// Puts one video into the queue. What is known about it is used; if nothing is, the engine finds it out.
    @discardableResult
    private func enqueue(_ v: FoundVideo, _ o: DownloadOptions, _ spec: String?, _ d: Destination?) -> Bool {
        let kind = o.variant(manualSpec: spec)
        guard !v.link.isEmpty, !downloads.tasks.contains(where: { !$0.isFinished && $0.source == nil && $0.key == v.key && $0.options.variant(manualSpec: $0.manualSpec) == kind })
        else { return false }
        // A failed try of the same thing makes way for the new one.
        for t in downloads.tasks where t.status == .failed && t.key == v.key && t.options.variant(manualSpec: t.manualSpec) == kind { downloads.remove(t) }
        let look = v.link == analyzedURL ? currentLook : looks[lookKey(v.link)]
        downloads.enqueue(task(v.link, look.flatMap { $0.info.isPlaylist ? nil : $0 }, v, o, spec, d))
        return true
    }

    private var currentLook: Look? {
        guard let info, let json = infoJSON ?? playlistJSON else { return nil }
        return Look(json: json, info: info, date: infoFetchedAt, choice: playlistChoice)
    }

    func startDownload(formatOverride: String? = nil, as settings: DownloadOptions? = nil, to d: Destination? = nil) {
        let url = targetURL
        var o = settings ?? options
        var spec: String? = nil
        if let formatOverride {
            o.mode = .manual
            spec = formatOverride
        } else if o.mode == .manual {
            spec = manualSpec.trimmed.nonEmpty
            if spec == nil {
                alert = AlertItem(title: L("e.noFormatTitle"),
                                  message: L("e.noFormatText"))
                return
            }
        }
        let several = subject == nil ? links : []
        guard tools.ready, !url.isEmpty || !several.isEmpty else { return }
        if !several.isEmpty {
            startAll(several, o, spec)
            return
        }
        let look = currentInfo.map { Look(json: infoJSON ?? playlistJSON ?? Data(), info: $0, date: infoFetchedAt, choice: playlistChoice) }
        var pick: PlaylistPick?
        if let n = chosenCount, n < playlistChoice.count {
            guard n > 0 else { return }
            pick = playlistJSON.flatMap { PlaylistPick(analysis: $0, chosen: Set(playlistChoice.chosen)) }
            // Never fall back to the whole playlist when only some videos were asked for.
            guard pick != nil else {
                alert = AlertItem(title: L("error"), message: L("e.parse"))
                return
            }
        }
        downloads.enqueue(task(url, look, subject, o, spec, d, pick: pick, chosen: chosenCount))
        Notices.shared.ask()
    }

    private func task(_ url: String, _ look: Look?, _ known: FoundVideo?, _ settings: DownloadOptions, _ spec: String?, _ d: Destination?,
                      pick: PlaylistPick? = nil, chosen: Int? = nil) -> DownloadTask {
        var o = settings
        let info = look?.info
        let isPlaylist = info?.isPlaylist ?? ((known == nil || known?.title == url) && YTDLP.looksLikePlaylist(url, yesPlaylist: o.playlist))
        if isPlaylist || info?.formats.isEmpty != false || (info?.duration ?? 0) < 2 { o.clip = nil }
        var kinds: [String: Bool] = [:]
        for f in info?.formats ?? [] { kinds[f.id] = f.hasVideo }
        let s = FormatPredictor.summary(info: info, o: o, manual: spec ?? "", includeFolder: false, chosen: chosen)
        // Fresh analysis (stream links stay valid for hours; 30 min is safe): hand it to the engine.
        var infoFile: URL?
        if !isPlaylist, let look, !look.json.isEmpty, Date().timeIntervalSince(look.date) < Self.fresh {
            let f = Traces.file("info-\(UUID().uuidString).json")
            if (try? look.json.write(to: f)) != nil { infoFile = f }
        }
        let task = DownloadTask(url: url,
                                title: info?.title ?? known?.title ?? url,
                                thumbnail: info?.thumbnail ?? known?.cover,
                                summary: info == nil ? FormatPredictor.optionsDescription(o) : s.title + " · " + s.detail,
                                options: o,
                                manualSpec: spec,
                                isPlaylist: isPlaylist,
                                formatKinds: kinds,
                                expect: Self.expectation(info: info, o: o, spec: spec, isPlaylist: isPlaylist),
                                pick: pick)
        // The list wasn't analysed, so the user couldn't choose: leave out what is already there.
        task.skipsDownloaded = isPlaylist && info == nil && o.skipDownloaded
        task.infoJSON = infoFile
        task.needsAccount = onlyKnown.contains(lookKey(url)) || Date() < refusedUntil
        task.destination = d
        if o.clip != nil, o.mode != .audioOnly, let look, let info {
            // Some sites don't say which formats have a picture; their best one comes last.
            task.picture = (FormatPredictor.choose(info, o, manual: spec ?? "").video ?? info.formats.last)
                .flatMap { StreamLink(analysis: look.json, format: $0.id) }
        }
        return task
    }

    /// Where a format of the analysed video can be read from.
    func stream(_ format: String) -> StreamLink? { infoJSON.flatMap { StreamLink(analysis: $0, format: format) } }

    /// Little pictures along the whole video; nil when the site has none.
    func filmStrip(_ count: Int) -> FilmStrip? { currentInfo == nil ? nil : infoJSON.flatMap { FilmStrip(analysis: $0, count: count) } }

    /// Several links at once: each becomes a download of its own with the same settings.
    private func startAll(_ links: [String], _ o: DownloadOptions, _ spec: String?) {
        for url in links { downloads.enqueue(task(url, nil, YTDLP.looksLikePlaylist(url, yesPlaylist: o.playlist) ? nil : FoundVideo(link: url), o, spec, nil)) }
        Notices.shared.ask()
        // They are in the list now; an empty field is ready for the next ones.
        urlText = ""
        clearInfo()
    }

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L("choose")
        panel.directoryURL = options.outputURL
        if panel.runModal() == .OK, let url = panel.url { options.outputPath = url.path }
    }
}

/// Goes to sleep or quits, once the user had a minute to say no.
@MainActor
enum Leaving {
    static func go(_ what: DownloadManager.AfterAll) {
        switch what {
        case .nothing: break
        case .quit: NSApp.terminate(nil)
        case .sleep:
            let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
            guard port != 0 else { return }
            IOPMSleepSystem(port)
            IOServiceClose(port)
        }
    }
}
