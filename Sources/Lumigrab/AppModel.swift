import AppKit
import Foundation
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

    // Input & analysis
    var urlText = ""
    var isAnalyzing = false
    var analyzeError: String?
    var info: VideoInfo?
    var analyzedURL: String?
    var manualSpec = ""
    /// Bumped to switch the main view to the "All formats" tab.
    var formatsTabRequest = 0
    var alert: AlertItem?

    var options: DownloadOptions {
        didSet {
            guard options != oldValue else { return }
            // Keep codec choices valid for the chosen output format.
            let fixed = options.normalized()
            if fixed != options { options = fixed; return }
            save()
            downloads.maxConcurrent = options.maxConcurrent
            if oldValue.maxConcurrent != options.maxConcurrent { downloads.pump() }
            if oldValue.playlist != options.playlist, info != nil,
               YTDLP.looksLikePlaylist(normalizedURL, yesPlaylist: true) { analyze() }
        }
    }

    let downloads = DownloadManager()
    /// Raw analysis of the current single video, reused so the download starts without analysing again.
    @ObservationIgnored private var infoJSON: Data?
    @ObservationIgnored private var infoFetchedAt = Date.distantPast
    @ObservationIgnored private var analyzeTask: Task<Void, Never>?
    private static let optionsKey = "downloadOptions.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.optionsKey),
           let o = DownloadOptions.decodeLenient(data) {
            options = o.normalized()
        } else {
            options = DownloadOptions()
        }
        downloads.maxConcurrent = options.maxConcurrent
        downloads.restore()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(options) { UserDefaults.standard.set(data, forKey: Self.optionsKey) }
    }

    var normalizedURL: String { YTDLP.normalize(urlText) }
    var canDownload: Bool { tools.ready && !normalizedURL.isEmpty }
    var currentInfo: VideoInfo? { analyzedURL == normalizedURL ? info : nil }

    var summary: (title: String, detail: String) {
        FormatPredictor.summary(info: currentInfo, o: options, manual: manualSpec)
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
        e.duration = info.duration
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

    func installTools() async {
        guard !installing else { return }
        installing = true
        installError = nil
        installProgress = 0
        let items = ToolInstaller.items(for: tools)
        let installer = ToolInstaller()
        for (i, item) in items.enumerated() {
            installStatus = L("setup.downloading", item.name, "\(i + 1)", "\(items.count)")
            let base = Double(i), count = Double(items.count)
            installer.onProgress = { p in
                Task { @MainActor in AppModel.shared.installProgress = (base + p) / count }
            }
            do {
                try await installer.install(item)
            } catch {
                installError = "\(item.name): \(error.localizedDescription)"
                break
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
            message = error.localizedDescription
        }
        await refreshTools()
        let after = tools.ytdlpVersion ?? ""
        alert = AlertItem(title: L("tools.engine", after),
                          message: message.isEmpty ? (before == after ? "✓" : "\(before) → \(after)") : message)
    }

    // MARK: Analysis

    func clearInfo() {
        analyzeTask?.cancel()
        info = nil
        analyzedURL = nil
        analyzeError = nil
        isAnalyzing = false
        manualSpec = ""
        if options.mode == .manual { options.mode = .videoAudio }
    }

    func pasteAndAnalyze() {
        guard let s = NSPasteboard.general.string(forType: .string)?.trimmed, !s.isEmpty else { return }
        urlText = s
        analyze()
    }

    func analyze() {
        let url = normalizedURL
        guard !url.isEmpty, let ytdlp = tools.ytdlp else { return }
        analyzeTask?.cancel()
        isAnalyzing = true
        analyzeError = nil
        info = nil
        manualSpec = ""
        if options.mode == .manual { options.mode = .videoAudio }
        let args = YTDLP.analyzeArgs(url: url, o: options, tools: tools)
        analyzeTask = Task {
            do {
                let r = try await ProcessRunner.run(ytdlp, args, environment: ToolLocator.environment)
                if Task.isCancelled { return }
                if r.status == 0 {
                    info = try YTDLP.parseInfo(r.stdout)
                    analyzedURL = url
                    infoJSON = info?.isPlaylist == false ? YTDLP.jsonLine(r.stdout) : nil
                    infoFetchedAt = Date()
                } else {
                    analyzeError = YTDLP.friendlyError(r.stderr)
                }
            } catch {
                if !Task.isCancelled { analyzeError = error.localizedDescription }
            }
            if !Task.isCancelled { isAnalyzing = false }
        }
    }

    // MARK: Downloading

    func startDownload(formatOverride: String? = nil) {
        let url = normalizedURL
        guard !url.isEmpty, tools.ready else { return }
        var o = options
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
        let info = currentInfo
        let isPlaylist = info?.isPlaylist ?? YTDLP.looksLikePlaylist(url, yesPlaylist: o.playlist)
        var kinds: [String: Bool] = [:]
        for f in info?.formats ?? [] { kinds[f.id] = f.hasVideo }
        let s = FormatPredictor.summary(info: info, o: o, manual: spec ?? "", includeFolder: false)
        // Fresh analysis (stream links stay valid for hours; 30 min is safe): hand it to the engine.
        var infoFile: URL?
        if !isPlaylist, info != nil, let json = infoJSON, Date().timeIntervalSince(infoFetchedAt) < 30 * 60 {
            let f = FileManager.default.temporaryDirectory.appendingPathComponent("lumigrab-info-\(UUID().uuidString).json")
            if (try? json.write(to: f)) != nil { infoFile = f }
        }
        let task = DownloadTask(url: url,
                                title: info?.title ?? url,
                                thumbnail: info?.thumbnail,
                                summary: s.title + " · " + s.detail,
                                options: o,
                                manualSpec: spec,
                                isPlaylist: isPlaylist,
                                formatKinds: kinds,
                                expect: Self.expectation(info: info, o: o, spec: spec, isPlaylist: isPlaylist))
        task.infoJSON = infoFile
        downloads.enqueue(task)
        Notifier.requestAuthorization()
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
