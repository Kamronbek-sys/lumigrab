import AppKit
import AVFoundation
import MediaPlayer
import Observation

/// Where the picture is. Its layers outlive the pages it is shown on.
final class Screen: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        // It has no colour of its own: the black for videos and the cover for music lie under it.
        wantsLayer = true
    }
    required init?(coder: NSCoder) { nil }
    override var mouseDownCanMoveWindow: Bool { false }
    /// The app's own window, also while the picture is in the small one.
    weak var home: NSWindow?
    /// For pictures of the page in the tests: a video can't be drawn there.
    var still: NSImage? { didSet { needsDisplay = true } }
    override func draw(_ rect: NSRect) { still?.draw(in: bounds) }
    override var wantsUpdateLayer: Bool { still == nil }
    override func updateLayer() {}
    /// Clicks are for what lies over the picture.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func add(_ new: AVPlayerLayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        new.frame = bounds
        // The automatic size goes by the layer's own pixels.
        new.contentsScale = window?.backingScaleFactor ?? 2
        layer?.insertSublayer(new, at: 0)
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let scale = window?.backingScaleFactor { layer?.sublayers?.forEach { $0.contentsScale = scale } }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.sublayers?.forEach { $0.frame = bounds }
        CATransaction.commit()
    }
}

/// One stream in one size, with the layer it is seen on.
@MainActor
final class Deck {
    /// What is said by the subtitles inside a file: the app writes it itself, like all others.
    private final class Reader: NSObject, AVPlayerItemLegibleOutputPushDelegate {
        let tell: (Double, String?) -> Void
        init(_ tell: @escaping (Double, String?) -> Void) { self.tell = tell }
        func legibleOutput(_ output: AVPlayerItemLegibleOutput, didOutputAttributedStrings strings: [NSAttributedString], nativeSampleBuffers: [Any], forItemTime time: CMTime) {
            let text = strings.map(\.string).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            tell(time.seconds, text.isEmpty ? nil : text)
        }
    }
    private var reader: Reader?
    func hear(_ tell: @escaping (Double, String?) -> Void) {
        let r = Reader(tell), out = AVPlayerItemLegibleOutput()
        out.suppressesPlayerRendering = true
        out.setDelegate(r, queue: .main)
        item.add(out)
        reader = r
    }

    let player = AVPlayer()
    let layer: AVPlayerLayer
    let item: AVPlayerItem
    private let guide: StreamGuide?
    private(set) var voices: AVMediaSelectionGroup?
    /// The language it was made for, when it is inside the picture.
    var voice: Int?
    private(set) var words: AVMediaSelectionGroup?

    init(asset: AVURLAsset, guide: StreamGuide?) {
        self.guide = guide
        if let guide { asset.resourceLoader.setDelegate(guide, queue: StreamGuide.queue) }
        item = AVPlayerItem(asset: asset)
        item.startsOnFirstEligibleVariant = true
        // Enough for a weak moment of the connection. YouTube refuses those who take minutes ahead at once.
        item.preferredForwardBufferDuration = 40
        item.audioTimePitchAlgorithm = .timeDomain
        layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspect
        player.appliesMediaSelectionCriteriaAutomatically = false
        player.actionAtItemEnd = .pause
        player.isMuted = true
    }

    func look() async throws {
        voices = try await item.asset.loadMediaSelectionGroup(for: .audible)
        words = try? await item.asset.loadMediaSelectionGroup(for: .legible)
    }

    func start(at second: Double) {
        player.replaceCurrentItem(with: item)
        if second > 0.3 { player.seek(to: CMTime(seconds: second, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
    }

    var time: Double { item.currentTime().seconds }
    /// How far it has been loaded without a gap.
    var loaded: Double {
        let t = time
        return item.loadedTimeRanges.map(\.timeRangeValue).filter { $0.start.seconds <= t + 0.3 }.map { $0.end.seconds }.max() ?? 0
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        reader = nil
        layer.removeFromSuperlayer()
        layer.player = nil
    }
}

/// The app's player: what is on, how it goes, and everything that can be set about it.
@MainActor @Observable
final class Watch {
    enum Item: Hashable {
        case video(FoundVideo), file(SavedFile)
        var key: String { switch self { case .video(let v): v.key; case .file(let f): f.path } }
        var title: String { switch self { case .video(let v): v.name; case .file(let f): f.title } }
        var cover: URL? { switch self { case .video(let v): v.cover; case .file(let f): f.cover } }
        var file: SavedFile? { if case .file(let f) = self { f } else { nil } }
        var video: FoundVideo? { if case .video(let v) = self { v } else { nil } }
        /// The same for a video and for its saved file.
        var place: String { switch self { case .video(let v): v.historyKey ?? v.key; case .file(let f): f.key ?? f.path } }
        /// It can be opened now.
        var isThere: Bool { video.map { !$0.upcoming && !$0.link.isEmpty } ?? true }
    }
    enum Phase: Equatable { case empty, asking, ready, failed(String) }
    enum Sleep: Equatable { case off, at(Date, minutes: Int), end }
    struct Voice: Equatable, Identifiable { let id: Int; let language: String?; let name: String; var original = false }
    /// A short sign over the picture: what a key has just done.
    struct Flash: Equatable { let id: Int; let icon: String; let text: String? }

    /// What is kept from one video to the next.
    struct Habits: Codable, Equatable {
        var volume = 1.0
        var muted = false
        /// Goes on with the next one by itself.
        var next = true
        /// The picture as wide as the window.
        var wide = false
        var work = SoundWork()
        /// The language to listen to; nil = the one the Mac speaks, empty = the one the video was made in.
        var voice: String?
        /// The language to read; nil = the one the Mac speaks, empty = no subtitles.
        var words: String?
        /// Bits per second the connection gave last.
        var speed = 6_000_000.0
        /// How large the subtitles are; 1 = as usual.
        var letters = 1.0
        /// The clock shows how much is left.
        var left = false

        init() {}
        /// What an older version of the app hasn't written yet is as usual.
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            func get<T: Decodable>(_ k: CodingKeys, _ usual: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? usual }
            volume = get(.volume, 1); muted = get(.muted, false); next = get(.next, true); wide = get(.wide, false)
            work = get(.work, SoundWork()); speed = get(.speed, 6_000_000); letters = get(.letters, 1); left = get(.left, false)
            voice = (try? c.decodeIfPresent(String.self, forKey: .voice)) ?? nil
            words = (try? c.decodeIfPresent(String.self, forKey: .words)) ?? nil
        }
    }

    // What is on
    private(set) var item: Item?
    private(set) var list: [Item] = []
    private(set) var phase = Phase.empty
    private(set) var source: WatchSource?
    private(set) var streams: StreamList?

    // How it goes
    private(set) var wants = false
    private(set) var waits = false
    private(set) var ended = false
    private(set) var time = 0.0
    private(set) var length = 0.0
    private(set) var loaded = 0.0
    private(set) var live = false
    /// The size of what is seen now.
    private(set) var res = 0
    private(set) var hdr = false
    private(set) var hasPicture = true
    /// Width by height, once it is known.
    private(set) var shape: Double?
    /// The picture is held down: twice as fast until it is let go.
    private(set) var hurries = false
    private(set) var flash: Flash?

    // What is set
    private(set) var quality: Int?
    private(set) var changingQuality = false
    private(set) var voices: [Voice] = []
    private(set) var voice: Int?
    private(set) var words: CaptionTrack?
    private(set) var ownWords: [CaptionTrack] = []
    private(set) var line: String?
    private(set) var speed = 1.0
    private(set) var sleep = Sleep.off
    private(set) var soundFailed = false
    /// Seconds until the next video.
    private(set) var nextIn: Int?
    var full = false { didSet { if full { out = false } } }
    /// In a small window of its own, over all other apps.
    var out = false { didSet { if out { full = false } } }
    /// Begins again and again.
    var loops = false
    /// Little pictures for the time line of a file.
    private(set) var peeks: Peeks?
    let places: Places
    var habits: Habits { didSet { if habits != oldValue { kept(oldValue) } } }

    static let speeds = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
    static let naps = [10, 15, 20, 30, 45, 60]
    static let letters = [0.75, 1, 1.25, 1.5, 2]

    /// Everything the engine knows about a video. `true`: the addresses from before don't work any more.
    @ObservationIgnored var look: (FoundVideo, Bool) async throws -> Data = { _, _ in throw Trouble(text: "") }
    @ObservationIgnored var goOn: (Item) -> Void = { _ in }
    /// Out of the small window, back into the app.
    @ObservationIgnored var comeBack: () -> Void = {}
    @ObservationIgnored var tools: () async -> Tools = { Tools() }
    @ObservationIgnored var say: (String) -> Void = { _ in }
    struct Trouble: LocalizedError { let text: String; var errorDescription: String? { text } }

    let screen = Screen()
    @ObservationIgnored private var deck: Deck?
    /// The same video in another size, until it can take over.
    @ObservationIgnored private var coming: Deck?
    @ObservationIgnored private var path: SoundPath?
    @ObservationIgnored private var cues = Cues()
    /// The same from inside a file: second and words.
    @ObservationIgnored private var told: [(Double, String?)] = []
    /// An MKV or WebM made playable, while it is being watched.
    @ObservationIgnored private var copy: URL?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var changeJob: Task<Void, Never>?
    @ObservationIgnored private var wordsJob: Task<Void, Never>?
    @ObservationIgnored private var nextJob: Task<Void, Never>?
    @ObservationIgnored private var pulse: Task<Void, Never>?
    @ObservationIgnored private var endToken: NSObjectProtocol?
    @ObservationIgnored private var jumps = 0
    @ObservationIgnored private var renewed = Date.distantPast
    @ObservationIgnored private var flashes = 0
    @ObservationIgnored private var beats = 0
    @ObservationIgnored private var stuck = 0
    @ObservationIgnored private var paced = Date.distantPast
    @ObservationIgnored private var paceJob: Task<Void, Never>?
    @ObservationIgnored private(set) var kicks = 0
    /// It goes on from where it was left.
    @ObservationIgnored private var resumed: Double?
    @ObservationIgnored private let keeps: Bool
    /// The language the user has chosen last.
    @ObservationIgnored private var lastWords: String?
    /// The machine that translates was busy a moment ago: it isn't asked for every video.
    @ObservationIgnored private var translatorBusy: Date?
    private static let key = "watchHabits.v1"

    init(keeps: Bool) {
        self.keeps = keeps
        places = Places(key: keeps ? "watchPlaces.v1" : nil)
        habits = keeps ? UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Habits.self, from: $0) } ?? Habits() : Habits()
        lastWords = habits.words?.nonEmpty
        if keeps {
            mediaKeys()
            // Left behind if the app has crashed; and nothing stays when it quits.
            Repack.clean()
            NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.keepPlace() }
                Repack.clean()
            }
        }
    }

    // MARK: Opening and closing

    /// The list the video came from has become longer.
    func extend(_ more: [FoundVideo]) { list += more.map(Item.video) }

    func open(_ new: Item, list: [Item] = []) {
        if new.key == item?.key, phase != .empty {
            if !list.isEmpty { self.list = list }
            if case .failed = phase { retry() } else if !wants { play() }
            return
        }
        leave()
        item = new
        self.list = list
        wants = true
        renewed = .distantPast
        let from = Self.forgets(new) ? 0 : places.second(new.place)
        load(new, at: from, again: false)
        resumed = from > 0 ? from : nil
    }

    /// Nobody wants a song to begin in its middle.
    private static func forgets(_ i: Item, _ length: Double? = nil) -> Bool { i.file?.isMusic == true && (length ?? 0) < 600 }

    func close() {
        leave()
        item = nil
        list = []
        phase = .empty
        full = false
        out = false
        tellMac()
    }

    /// `again`: with new addresses.
    func retry(again: Bool = true) {
        guard let item else { return }
        wants = true
        load(item, at: time, again: again)
    }

    private func leave() {
        keepPlace()
        for j in [job, changeJob, wordsJob, nextJob, pulse, paceJob] { j?.cancel() }
        pulse = nil
        dropPath()
        coming?.stop(); coming = nil
        deck?.stop(); deck = nil
        if let t = endToken { NotificationCenter.default.removeObserver(t); endToken = nil }
        dropCopy()
        peeks?.stop(); peeks = nil
        shape = nil; loops = false; hurries = false
        source = nil; streams = nil
        wants = false; waits = false; ended = false; live = false; changingQuality = false; soundFailed = false
        time = 0; length = 0; loaded = 0; res = 0; hdr = false; hasPicture = true
        voices = []; voice = nil; words = nil; ownWords = []; line = nil; nextIn = nil; cues = Cues(); told = []
        if sleep == .end { sleep = .off }
        jumps = 0
    }

    /// Remembers where it is.
    private func keepPlace() {
        guard let item, !live, length > 0, phase == .ready, !Self.forgets(item, length) else { return }
        places.put(item.place, ended ? length : time, of: length)
    }

    private func dropCopy() {
        if let copy { try? FileManager.default.removeItem(at: copy) }
        copy = nil
    }

    private func load(_ new: Item, at second: Double, again: Bool) {
        phase = .asking
        job?.cancel()
        job = Task {
            do {
                let s = try await find(new, again: again)
                var list: StreamList?
                if case .list(let u) = s.way {
                    var ask = URLRequest(url: u, timeoutInterval: 20)
                    s.headers.forEach { ask.setValue($1, forHTTPHeaderField: $0) }
                    let (data, answer) = try await Traces.session.data(for: ask)
                    if let code = (answer as? HTTPURLResponse)?.statusCode, code >= 400 { throw Trouble(text: L("watch.broke")) }
                    list = StreamList(String(decoding: data, as: UTF8.self), base: answer.url ?? u)
                }
                try Task.checkCancellation()
                source = s
                streams = list
                live = s.live
                length = s.length ?? 0
                if let list, list.isMixed { sort(list.voices.enumerated().map { Voice(id: $0, language: $1.language, name: MediaNames.language($1.language) ?? $1.language, original: $1.original) }, nil) }
                let d = try await make(at: s.live ? 0 : second)
                try Task.checkCancellation()
                deck?.stop()
                take(d)
                chooseWordsAsBefore()
                beat()
                if new.file != nil { await readChapters(d.item.asset) }
            } catch {
                guard !Task.isCancelled else { return }
                let offline = (error as? URLError) != nil
                phase = .failed(error is Trouble || error is AppModel.EngineError ? error.localizedDescription : L(new.file != nil ? "lib.noPlayer" : offline ? "watch.broke" : "watch.cant"))
                tellMac()
            }
        }
    }

    private func find(_ new: Item, again: Bool) async throws -> WatchSource {
        switch new {
        case .file(let f):
            guard FileManager.default.fileExists(atPath: f.path) else { throw Trouble(text: L("lib.gone")) }
            let words = await Task.detached { CaptionTrack.beside(f.url) }.value
            func source(_ u: URL) -> WatchSource { var s = WatchSource(file: u); s.captions = words; return s }
            guard Repack.needed(f.url) else { return source(f.url) }
            dropCopy()
            do {
                let made = try await Repack.run(f.url, tools: await tools())
                // Closed or another one opened meanwhile.
                guard !Task.isCancelled else { try? FileManager.default.removeItem(at: made); throw CancellationError() }
                copy = made
                return source(made)
            } catch Repack.Trouble.noRoom { throw Trouble(text: L("watch.noRoom")) }
        case .video(let v):
            let data = try await look(v, again)
            guard let s = await Task.detached(priority: .userInitiated, operation: { WatchSource(analysis: data) }).value else { throw Trouble(text: L("watch.cant")) }
            return s
        }
    }

    /// The parts that are marked inside a file.
    private func readChapters(_ asset: AVAsset) async {
        // Most files don't say in which language their chapters are, and then macOS finds none for the user's.
        guard let there = try? await asset.load(.availableChapterLocales), !there.isEmpty else { return }
        let use = there.first { l in Locale.preferredLanguages.contains { WatchSource.same($0, l.identifier.replacingOccurrences(of: "_", with: "-")) } } ?? there[0]
        guard let all = try? await asset.loadChapterMetadataGroups(withTitleLocale: use, containingItemsWithCommonKeys: []), all.count > 1 else { return }
        var found: [Chapter] = []
        for (i, g) in all.enumerated() {
            let name = try? await g.items.first { $0.commonKey == .commonKeyTitle }?.load(.stringValue)
            found.append(Chapter(id: i, title: name?.nonEmpty ?? "\(i + 1)", start: g.timeRange.start.seconds, end: g.timeRange.end.seconds))
        }
        guard !Task.isCancelled else { return }
        source?.chapters = found
    }

    /// Prepares the video from a second on, in the size that was asked for.
    private func make(at second: Double) async throws -> Deck {
        guard let source else { throw Trouble(text: L("watch.cant")) }
        let more: [String: Any] = source.headers.isEmpty ? [:] : ["AVURLAssetHTTPHeaderFieldsKey": source.headers]
        let d: Deck
        switch source.way {
        case .list(let u):
            if let streams {
                let lines = Int(max(screen.bounds.height, 300) * (screen.window?.backingScaleFactor ?? 2))
                let guide = StreamGuide(streams.text(only: quality.flatMap(streams.nearest), language: voices.first { $0.id == voice }?.language, speed: habits.speed, height: lines))
                d = Deck(asset: AVURLAsset(url: guide.address, options: more), guide: guide)
            } else { d = Deck(asset: AVURLAsset(url: u, options: more), guide: nil) }
        case .file(let u): d = Deck(asset: AVURLAsset(url: u, options: more), guide: nil)
        }
        screen.add(d.layer)
        do {
            try await d.look()
            try Task.checkCancellation()
        } catch { d.stop(); throw error }
        sort(d)
        d.voice = voice
        d.start(at: second)
        return d
    }

    /// Finds the languages and takes the right one before the first word is heard.
    private func sort(_ d: Deck) {
        var found: [Voice] = []
        // Inside the picture there is only the one that was asked for.
        for (i, o) in (streams?.isMixed == true ? [] : d.voices?.options ?? []).enumerated() {
            let l = o.extendedLanguageTag
            guard l == nil || !found.contains(where: { $0.language == l }) else { continue }
            let original = streams?.voices.first { $0.language == l }?.original ?? false
            found.append(Voice(id: i, language: l, name: l.flatMap(MediaNames.language) ?? o.displayName, original: original))
        }
        if streams?.isMixed != true { sort(found, d.voices) }
        if streams?.isMixed != true, let g = d.voices, let v = voice { d.item.select(g.options[v], in: g) }
        readWords(d)
    }

    /// The languages in their order, and the one to begin with.
    private func sort(_ all: [Voice], _ g: AVMediaSelectionGroup?) {
        var found = all
        // The names say nothing: the site has told which language it was made in.
        if found.count > 1, !found.contains(where: \.original), let l = source?.language, let i = found.firstIndex(where: { $0.language.map { WatchSource.same($0, l) } == true }) { found[i].original = true }
        found.sort { $0.name < $1.name }
        found = found.filter(\.original) + WatchSource.nearFirst(found.filter { !$0.original }) { $0.language }
        if voices != found { voices = found }
        let now = voice.flatMap { id in found.first { $0.id == id } }
        let use = now ?? (habits.voice == nil ? usual(found, g) : habits.voice.flatMap { MacLanguages.first($0, in: found, \.language) } ?? own(found, g))
        voice = use?.id
    }

    private func readWords(_ d: Deck) {
        if let g = d.words {
            ownWords = g.options.enumerated().filter { !$1.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }.compactMap { i, o in
                o.extendedLanguageTag.map { CaptionTrack(id: "in \(i)", language: $0, place: i) }
            }
            d.item.select(words?.place.map { g.options[$0] }, in: g)
            d.hear { [weak self, weak d] at, text in if let self, let d, d === self.deck { self.told.append((at, text)); self.told = self.told.suffix(40) } }
        }
    }

    private func take(_ d: Deck) {
        deck = d
        if let t = endToken { NotificationCenter.default.removeObserver(t) }
        endToken = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: d.item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finished() }
        }
        loudness()
        run()
    }

    // MARK: Going

    /// The player does what was wanted.
    private func run() {
        guard let p = deck?.player else { return }
        p.defaultRate = Float(pace)
        if wants { p.play() } else { p.pause() }
    }
    /// How fast it goes now.
    private var pace: Double { hurries ? max(speed, 2) : speed }

    /// Two changes within 50 ms can leave the player standing though it says it plays; from 100 ms on they never did.
    private func keepPace() {
        guard let p = deck?.player else { return }
        p.defaultRate = Float(pace)
        paceJob?.cancel()
        let early = 0.15 - Date().timeIntervalSince(paced)
        guard early > 0 else { takePace(); return }
        paceJob = Task {
            try? await Task.sleep(for: .seconds(early))
            if !Task.isCancelled { takePace() }
        }
    }

    private func takePace() {
        guard let p = deck?.player, wants, !ended, p.rate != Float(pace) else { return }
        paced = Date()
        p.rate = Float(pace)
    }

    /// While the picture is held down.
    func hurry(_ on: Bool) {
        guard on != hurries, !on || (wants && !ended && !live && phase == .ready) else { return }
        hurries = on
        keepPace()
        tellMac()
    }

    /// One picture on or back, while it stands.
    func step(_ by: Int) {
        guard !wants, !live, hasPicture, phase == .ready, let item = deck?.item, by > 0 ? item.canStepForward : item.canStepBackward else { return }
        dropPath()
        ended = false
        item.step(byCount: by)
        show(by > 0 ? "forward.frame.fill" : "backward.frame.fill")
    }

    func play() {
        nextJob?.cancel(); nextIn = nil
        if ended { ended = false; jump(to: 0) }
        wants = true
        run()
        tellMac()
    }

    func pause() {
        wants = false
        run()
        keepPlace()
        tellMac()
    }

    func toggle(sign: Bool = false) {
        guard item != nil else { return }
        if nextIn != nil { cancelNext(); return }
        if case .failed = phase { retry(); return }
        if wants, !ended { pause() } else { play() }
        if sign { show(wants ? "play.fill" : "pause.fill") }
    }

    func jump(to second: Double) {
        guard let deck, !live, length > 0 else { return }
        let t = min(max(second, 0), max(length - 0.2, 0))
        time = t
        // Another place of a video that is over: it goes on from there.
        if ended { ended = false; wants = true }
        nextJob?.cancel(); nextIn = nil
        dropPath()
        coming?.stop(); coming = nil
        jumps += 1
        told = []
        line = cues.text(at: t)
        deck.player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.jumps > 0 else { return }
                self.jumps -= 1
                // The size was being changed when the jump came.
                if self.jumps == 0, self.changingQuality { self.change() }
                self.tellMac()
            }
        }
        run()
    }

    func skip(_ by: Double) {
        guard !live, length > 0 else { return }
        jump(to: time + by)
        show(by < 0 ? "gobackward" : "goforward", "\(Int(abs(by)))")
    }

    private func finished() {
        guard !live else { return }
        ended = true
        time = length
        keepPlace()
        if loops, sleep != .end { jump(to: 0); return }
        tellMac()
        if sleep == .end { sleep = .off; wants = false; return }
        guard habits.next, wants, next != nil else { wants = false; return }
        // Between songs nobody has to choose.
        if item?.file?.isMusic == true { playNext(); return }
        nextIn = 5
        nextJob = Task {
            for n in stride(from: 5, to: 0, by: -1) {
                nextIn = n
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            nextIn = nil
            playNext()
        }
    }

    func cancelNext() {
        nextJob?.cancel()
        nextIn = nil
        wants = false
    }

    private func beside(_ step: Int) -> Item? {
        guard let item, let i = list.firstIndex(where: { $0.key == item.key }) else { return step > 0 ? list.first { $0.isThere && $0.key != item?.key } : nil }
        var n = i + step
        while list.indices.contains(n) { if list[n].isThere { return list[n] }; n += step }
        return nil
    }
    var next: Item? { beside(1) }
    var before: Item? { beside(-1) }
    func playNext() { if let next { goOn(next) } }
    func playBefore() { if time > 5 || before == nil { jump(to: 0) } else if let before { goOn(before) } }

    /// Five times a second: how far it is, whether it waits, what is said.
    private func beat() {
        pulse?.cancel()
        pulse = Task {
            while !Task.isCancelled {
                look(at: deck)
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func set<T: Equatable>(_ path: ReferenceWritableKeyPath<Watch, T>, _ new: T) { if self[keyPath: path] != new { self[keyPath: path] = new } }

    private func look(at d: Deck?) {
        guard let d else { return }
        if d.item.status == .failed { broke(); return }
        beats += 1
        if d.item.status == .readyToPlay {
            if phase != .ready {
                phase = .ready
                tellMac()
                // It didn't begin at the beginning: the user has to know why.
                if let from = resumed { resumed = nil; show("clock.arrow.circlepath", ClipTime.text(from.rounded(.down))) }
            }
            let all = d.item.duration
            if all.isIndefinite { set(\.live, true) } else if all.seconds.isFinite, all.seconds > 0, abs(all.seconds - length) > 0.05 { length = all.seconds; tellMac() }
            let size = d.item.presentationSize
            set(\.res, Int(min(size.width, size.height).rounded()))
            if size.width > 0, size.height > 0 { set(\.shape, size.width / size.height) }
            if peeks == nil, length > 0, item?.file?.isMusic == false, case .file(let u) = source?.way, u.isFileURL { peeks = Peeks(u, length: length) }
            if beats % 50 == 0, wants { keepPlace() }
            if beats % 5 == 1 {
                let track = d.item.tracks.first { $0.assetTrack?.mediaType == .video }?.assetTrack
                Task { set(\.hdr, (try? await track?.load(.mediaCharacteristics))?.contains(.containsHDRVideo) == true) }
                set(\.hasPicture, track != nil || size.width > 0 || streams != nil)
                if let got = d.item.accessLog()?.events.last?.observedBitrate, got > 100_000, abs(got - habits.speed) > habits.speed * 0.3 { habits.speed = min(got, 200_000_000) }
            }
        }
        if jumps == 0, !ended {
            let t = d.time
            if t.isFinite, t >= 0 { set(\.time, t) }
        }
        set(\.loaded, d.loaded)
        set(\.waits, wants && !ended && d.player.timeControlStatus != .playing)
        // It has enough and still doesn't go on: a piece was refused. The same video is prepared anew beside it.
        stuck = waits && jumps == 0 && coming == nil && d.loaded - d.time > 3 ? stuck + 1 : 0
        if stuck == 8, streams != nil { kicks += 1; change() }
        if stuck == 60 { broke(); return }
        // What is inside a file is told a little ahead, with the second from which it is good.
        set(\.line, words == nil ? nil : words?.place == nil ? cues.text(at: time) : told.filter { $0.0 <= time + 0.05 }.max { $0.0 <= $1.0 }?.1)
        swapIfReady(d)
        shape(d)
        if case .at(let when, _) = sleep, Date() >= when { sleep = .off; if wants { pause(); show("moon.zzz") } }
    }

    private func broke() {
        guard let item else { return }
        pulse?.cancel()
        // The addresses are good for some hours only: once more with new ones, from the same second.
        if Date().timeIntervalSince(renewed) > 60, item.video != nil {
            renewed = Date()
            load(item, at: time, again: true)
        } else {
            phase = .failed(L(item.file == nil ? "watch.broke" : "lib.noPlayer"))
            tellMac()
        }
    }

    // MARK: Quality

    var sizes: [StreamList.Size] { streams?.sizes ?? [] }
    /// "720p60", of what is on the screen.
    var shownSize: String? { res > 0 ? sizes.first { $0.res == res }?.name ?? "\(res)p" : nil }

    func setQuality(_ new: Int?) {
        guard new != quality else { return }
        quality = new
        changingQuality = true
        change()
    }

    private func change() {
        changeJob?.cancel()
        coming?.stop(); coming = nil
        guard deck != nil, streams != nil else { changingQuality = false; return }
        changeJob = Task {
            // The picture stays while the other one is being prepared a little ahead of it.
            guard let d = try? await make(at: live ? 0 : time + (wants ? 1.5 : 0)), !Task.isCancelled else {
                if !Task.isCancelled { stayAsBefore() }
                return
            }
            coming = d
        }
    }

    /// The other stream didn't come: what is said is in the language it was in.
    private func stayAsBefore() {
        changingQuality = false
        if streams?.isMixed == true, let v = deck?.voice, v != voice { voice = v; dropPath(); say(L("watch.broke")) }
    }

    /// Where the picture comes from now, for the tests.
    var from: String? { deck?.item.accessLog()?.events.last?.uri }

    private func swapIfReady(_ old: Deck) {
        guard let new = coming else { return }
        if new.item.status == .failed { new.stop(); coming = nil; stayAsBefore(); return }
        guard new.item.status == .readyToPlay, new.layer.isReadyForDisplay || !hasPicture, live || new.loaded - new.time > 1 || new.loaded >= length - 0.5 else { return }
        let ahead = new.time - old.time
        if wants, !live, !waits, ahead < -0.25 {
            // Too late: once more, further ahead. What is loaded already is enough for that.
            new.player.seek(to: CMTime(seconds: old.time + 0.8, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            return
        }
        if wants, !live, !waits, ahead > 0.22 { return }
        coming = nil
        changeJob = Task {
            if wants, !live, !waits, ahead > 0 { try? await Task.sleep(for: .seconds(ahead / pace)) }
            dropPath()
            take(new)
            old.stop()
            changingQuality = false
        }
    }

    // MARK: Sound

    private func loudness() {
        // The ear hears steps, not amounts.
        let v = Float(habits.volume * habits.volume)
        deck?.player.volume = v
        deck?.player.isMuted = habits.muted || onPath
        path?.volume = habits.muted ? 0 : v
    }
    /// What is heard comes on the sound's own way.
    @ObservationIgnored private var onPath = false

    private func dropPath() {
        path?.stop()
        path = nil
        if onPath { onPath = false; loudness() }
    }

    func setVolume(_ v: Double, sign: Bool = false) {
        habits.volume = (min(max(v, 0), 1) * 100).rounded() / 100
        habits.muted = habits.volume == 0
        if sign { show(habits.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", "\(Int(habits.volume * 100))%") }
    }

    func mute(sign: Bool = false) {
        habits.muted.toggle()
        if !habits.muted, habits.volume == 0 { habits.volume = 0.5 }
        if sign { show(habits.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") }
    }

    /// Whether the sound of this video can be worked on.
    var canShape: Bool {
        guard let source, !live, !soundFailed else { return false }
        if case .file(let u) = source.way, u.isFileURL { return true }
        return source.sound(language) != nil
    }
    private var language: String? { voices.count > 1 ? voices.first { $0.id == voice }?.language : nil }

    private func shape(_ d: Deck) {
        guard habits.work.isOn, canShape, let source, jumps == 0, d.item.status == .readyToPlay else {
            if path != nil { dropPath() }
            return
        }
        let t = d.time
        if path == nil, !ended {
            let work = habits.work
            if case .file(let u) = source.way, u.isFileURL {
                let l = language
                path = SoundPath({
                    let asset = AVURLAsset(url: u), tracks = try await asset.loadTracks(withMediaType: .audio)
                    var use = tracks.first
                    if let l {
                        for t in tracks {
                            let (tag, code) = try await t.load(.extendedLanguageTag, .languageCode)
                            if tag == l || code == l { use = t; break }
                        }
                    }
                    return use.flatMap { FileSound(asset: asset, track: $0, from: t) }
                }, from: t, work: work)
            } else if let u = source.sound(language) {
                path = SoundPath({ NetSound(url: u, from: t) }, from: t, work: work)
            }
        }
        guard let path else { return }
        if path.failed {
            dropPath()
            soundFailed = true
            say(L("watch.noShape"))
            return
        }
        let heard = path.follow(t, rate: d.player.timeControlStatus == .playing ? d.player.rate : 0)
        if heard != onPath { onPath = heard; loudness() }
    }
    /// For the tests: how far the sound is from the picture; nil while the player's own sound is heard.
    var soundGap: Double? { onPath ? deck.flatMap { d in path?.gap(d.time) } : nil }

    func setWork(_ new: SoundWork) {
        guard new != habits.work else { return }
        soundFailed = false
        habits.work = new
        dropPath()
    }

    /// The sound the video was made with.
    private func own(_ all: [Voice], _ g: AVMediaSelectionGroup?) -> Voice? {
        all.first(where: \.original) ?? g?.defaultOption.flatMap { g?.options.firstIndex(of: $0) }.flatMap { i in all.first { $0.id == i } } ?? all.first
    }

    /// The sound a video opens with: in the Mac's language, else in the app's or another one of the Mac, else its own.
    private func usual(_ all: [Voice], _ g: AVMediaSelectionGroup?) -> Voice? {
        MacLanguages.near.lazy.compactMap { MacLanguages.first($0, in: all, \.language) }.first ?? own(all, g)
    }

    var usualVoice: Voice? { usual(voices, deck?.voices) }

    /// From now on again in the Mac's language.
    func setUsualVoice() {
        habits.voice = nil
        if let v = usualVoice { turn(to: v) }
    }

    func setVoice(_ v: Voice) {
        habits.voice = v.original ? "" : v.language ?? ""
        turn(to: v)
    }

    private func turn(to v: Voice) {
        guard v.id != voice else { return }
        if streams?.isMixed == true {
            // It is another stream: made ready beside this one, as another size is.
            voice = v.id
            dropPath()
            changingQuality = true
            change()
            return
        }
        guard let g = deck?.voices, g.options.indices.contains(v.id) else { return }
        voice = v.id
        deck?.item.select(g.options[v.id], in: g)
        dropPath()
    }

    // MARK: Subtitles, speed, sleep

    /// All that can be read without translating.
    var tracks: [CaptionTrack] { (source?.captions ?? []) + ownWords }

    /// `quietly`: by itself, not because the user has chosen it.
    func setWords(_ new: CaptionTrack?, quietly: Bool = false) {
        let before = habits.words
        if !quietly {
            habits.words = new?.language ?? ""
            if let l = new?.language { lastWords = l }
        }
        guard new != words else { return }
        wordsJob?.cancel()
        words = new
        cues = Cues()
        told = []
        line = nil
        if let g = deck?.words { deck?.item.select(new?.place.map { g.options[$0] }, in: g) }
        guard let new, let link = new.link else { return }
        let headers = source?.headers ?? [:]
        wordsJob = Task {
            var ask = URLRequest(url: link, timeoutInterval: 20)
            headers.forEach { ask.setValue($1, forHTTPHeaderField: $0) }
            var found = Cues()
            // The machine that translates is often busy.
            for wait in quietly ? [0.0, 2] : [0, 1.5, 4] {
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                if Task.isCancelled { return }
                guard let (data, answer) = try? await Traces.session.data(for: ask), (answer as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { continue }
                found = await Task.detached { Cues(data, ext: new.ext) }.value
                break
            }
            guard !Task.isCancelled, words == new else { return }
            if found.all.isEmpty {
                words = nil
                if new.translated { translatorBusy = Date() }
                if !quietly { habits.words = before }
                say(L(new.translated ? "watch.noTranslation" : "watch.noWords"))
                return
            }
            if new.translated { translatorBusy = nil }
            cues = found
            line = cues.text(at: time)
        }
    }

    /// What was written for the video goes before what a machine has heard, and that before a translation.
    private func track(_ language: String) -> CaptionTrack? {
        [tracks.filter { !$0.auto }, tracks, source?.translations ?? []].lazy.compactMap { MacLanguages.first(language, in: $0, \.language) }.first
    }

    /// The subtitles a video opens with: in the Mac's language, else in the app's, else in another one of the Mac.
    var usualWords: CaptionTrack? { MacLanguages.near.lazy.compactMap(track).first }

    private func chooseWordsAsBefore() {
        if words != nil || habits.words == "" { return }
        guard let t = habits.words.flatMap(track) ?? usualWords else { return }
        if t.translated, let busy = translatorBusy, Date().timeIntervalSince(busy) < 600 { return }
        setWords(t, quietly: true)
    }

    /// From now on again in the Mac's language.
    func setUsualWords() {
        habits.words = nil
        lastWords = nil
        setWords(usualWords, quietly: true)
    }

    func toggleWords() {
        if words != nil { setWords(nil); show("captions.bubble", L("off")); return }
        let chosen = lastWords.flatMap(track)
        guard let t = chosen ?? usualWords ?? tracks.first else { show("captions.bubble", L("subs.none")); return }
        if chosen == nil, t == usualWords { setUsualWords() } else { setWords(t) }
        show("captions.bubble.fill", t.name)
    }

    func setLetters(_ step: Int, sign: Bool = false) {
        let i = Self.letters.enumerated().min { abs($0.element - habits.letters) < abs($1.element - habits.letters) }!.offset
        habits.letters = Self.letters[min(max(i + step, 0), Self.letters.count - 1)]
        if sign { show("textformat.size", "\(Int(habits.letters * 100))%") }
    }

    func setSpeed(_ s: Double, sign: Bool = false) {
        speed = min(max(s, 0.25), 2)
        keepPace()
        if sign { show("gauge.with.needle", Self.speedName(speed)) }
        tellMac()
    }

    static func speedName(_ s: Double) -> String { s.formatted(.number.precision(.fractionLength(0...2)).locale(Localizer.shared.locale)) + "×" }

    func nap(_ minutes: Int?) { sleep = minutes.map { .at(Date().addingTimeInterval(Double($0) * 60), minutes: $0) } ?? .off }
    func napAtEnd() { sleep = .end }

    // MARK: What is seen now

    /// The picture of this moment in its whole size.
    func still() async -> CGImage? {
        guard hasPicture, let deck, let source else { return nil }
        let at = deck.item.currentTime()
        if case .file(let u) = source.way, u.isFileURL {
            let maker = AVAssetImageGenerator(asset: AVURLAsset(url: u))
            maker.appliesPreferredTrackTransform = true
            maker.requestedTimeToleranceBefore = .zero
            maker.requestedTimeToleranceAfter = .zero
            return try? await maker.image(at: at).image
        }
        // Out of a stream only what is being shown can be taken.
        let rec709 = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
        let out = AVPlayerItemVideoOutput(outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, AVVideoColorPropertiesKey: rec709])
        deck.item.add(out)
        defer { deck.item.remove(out) }
        if !wants { await deck.player.seek(to: at, toleranceBefore: .zero, toleranceAfter: .zero) }
        for _ in 0..<60 {
            if let b = out.copyPixelBuffer(forItemTime: deck.item.currentTime(), itemTimeForDisplay: nil) {
                let image = CIImage(cvPixelBuffer: b)
                return CIContext().createCGImage(image, from: image.extent)
            }
            try? await Task.sleep(for: .milliseconds(33))
        }
        return nil
    }

    // MARK: Chapters

    var chapter: Chapter? { source?.chapters.last { $0.start <= time + 0.01 } }

    // MARK: Keys

    func show(_ icon: String, _ text: String? = nil) {
        flashes += 1
        flash = Flash(id: flashes, icon: icon, text: text)
    }

    /// The keys everybody knows from YouTube, by their place on the keyboard: they work in every alphabet.
    func key(_ code: UInt16, shift: Bool = false) -> Bool {
        guard item != nil else { return false }
        let digits: [UInt16: Double] = [29: 0, 18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]
        switch code {
        case 49, 40: toggle(sign: true)
        case 38: skip(-10)
        case 37: skip(10)
        case 123: skip(-5)
        case 124: skip(5)
        case 126: setVolume(habits.volume + 0.05, sign: true)
        case 125: setVolume(habits.volume - 0.05, sign: true)
        case 46: mute(sign: true)
        case 3: full.toggle()
        case 34: if out { comeBack() } else { out = true }
        case 24: setLetters(1, sign: true)
        case 27: setLetters(-1, sign: true)
        case 17: if full { full = false } else if !out { habits.wide.toggle() }
        case 8: toggleWords()
        case 45 where shift: playNext()
        case 35 where shift: playBefore()
        case 43 where shift: setSpeed(Self.speeds.last { $0 < speed } ?? speed, sign: true)
        case 47 where shift: setSpeed(Self.speeds.first { $0 > speed } ?? speed, sign: true)
        case 43: step(-1)
        case 47: step(1)
        case 53 where full: full = false
        default:
            guard !shift, let d = digits[code] else { return false }
            if length > 0 { jump(to: length * d / 10) }
        }
        return true
    }

    // MARK: The Mac

    private func kept(_ old: Habits) {
        if old.volume != habits.volume || old.muted != habits.muted { loudness() }
        if keeps, let data = try? JSONEncoder().encode(habits) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// Play and pause on the keyboard, on headphones and in the Control Centre.
    private func mediaKeys() {
        let c = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ act: @escaping @MainActor (Watch, MPRemoteCommandEvent) -> Void) {
            command.addTarget { [weak self] e in
                MainActor.assumeIsolated {
                    guard let self, self.item != nil else { return .noActionableNowPlayingItem }
                    act(self, e)
                    return .success
                }
            }
        }
        on(c.playCommand) { w, _ in w.play() }
        on(c.pauseCommand) { w, _ in w.pause() }
        on(c.togglePlayPauseCommand) { w, _ in w.toggle() }
        on(c.nextTrackCommand) { w, _ in w.playNext() }
        on(c.previousTrackCommand) { w, _ in w.playBefore() }
        on(c.changePlaybackPositionCommand) { w, e in if let e = e as? MPChangePlaybackPositionCommandEvent { w.jump(to: e.positionTime) } }
    }

    private func tellMac() {
        guard keeps else { return }
        let centre = MPNowPlayingInfoCenter.default()
        guard let item else { centre.nowPlayingInfo = nil; centre.playbackState = .stopped; return }
        let runs = wants && !ended && phase == .ready
        centre.nowPlayingInfo = [MPMediaItemPropertyTitle: item.title, MPMediaItemPropertyArtist: item.video?.channel ?? "", MPMediaItemPropertyPlaybackDuration: length,
                                 MPNowPlayingInfoPropertyElapsedPlaybackTime: time, MPNowPlayingInfoPropertyPlaybackRate: runs ? pace : 0, MPNowPlayingInfoPropertyIsLiveStream: live]
        centre.playbackState = runs ? .playing : .paused
    }
}
