import SwiftUI

/// The right side of the window: what to do with what is chosen on the page.
struct Inspector: View {
    @Environment(AppModel.self) private var model
    /// In a narrow window it lies over the page and can be put away.
    var close: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            if let close {
                HStack {
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark") }.buttonStyle(SoftButtonStyle(circle: true))
                        .help(L("close")).accessibilityLabel(L("close"))
                        .keyboardShortcut(.cancelAction)
                }
                .padding(EdgeInsets(top: 30, leading: 16, bottom: 0, trailing: 12))
            }
            switch model.place {
            case .downloads: QueuePanel()
            case .library: if let f = model.chosenFile { FilePanel(file: f).id(f.path) }
            case .watch where model.watch.item?.file != nil: if let f = model.watch.item?.file { FilePanel(file: f).id(f.path) }
            default:
                if !model.picks.isEmpty || (model.place == .home && model.isList) { ManyPanel() }
                else if let v = model.subject { VideoPanel(video: v) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.panel)
    }
}

/// What a panel needs all around: room at the edges, and scrolling only when the window is too low.
struct PanelBody<Content: View, Foot: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let foot: Foot
    @State private var height: CGFloat = 800

    var body: some View {
        let low = height < 790
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: low ? 8 : 11) { content }
                    .environment(\.panelHeight, height)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: height < 710 ? 10 : 14, leading: 16, bottom: height < 710 ? 8 : 14, trailing: 16))
            }
            .scrollBounceBehavior(.basedOnSize)
            foot
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }
}

extension PanelBody where Foot == EmptyView {
    init(@ViewBuilder content: () -> Content) { self.init(content: content, foot: { EmptyView() }) }
}

// MARK: - One video

private struct VideoPanel: View {
    @Environment(AppModel.self) private var model
    let video: FoundVideo
    @State private var height: CGFloat = 800

    var body: some View {
        let job = model.downloads.job(video.key)
        let info = model.currentInfo
        if let job, !model.showChoices {
            PanelBody { VideoHead(video: video, small: model.place == .watch); JobPanel(task: job) }
        } else if model.tab == .custom {
            PanelBody {
                VideoHead(video: video, small: true)
                Tabs()
                if let error = model.analyzeError { ProblemBox(text: error) { model.analyze() } }
                CustomSettings()
            } foot: { CustomFoot() }
        } else {
            PanelBody {
                // The picture itself is beside it while the video is being watched.
                VideoHead(video: video, small: height < 660 || model.place == .watch)
                if let info { Facts(info: info) }
                Tabs()
                if let error = model.analyzeError {
                    ProblemBox(text: error) { model.analyze() }
                } else {
                    if let f = model.saved(video) { SavedRow(file: f) }
                    if info.map({ $0.audioLanguages.count > 1 }) == true { AudioLanguageRow() }
                    WholePlaylistRow()
                    if video.upcoming { Note("clock", Theme.dim, L("ch.soonText")) } else { DeviceList() }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
    }
}

private struct VideoHead: View {
    @Environment(AppModel.self) private var model
    @Environment(\.panelHeight) private var height
    let video: FoundVideo
    let small: Bool

    var body: some View {
        if small, model.tab == .custom, height < 710 {
            // All the settings are below; the name alone tells which video it is.
            Text(video.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).help([video.name, video.channel, Fmt.duration(video.duration)].compactMap { $0 }.joined(separator: "\n"))
        } else { full.task(id: video.key) { Titles.shared.want([video]) } }
    }

    @ViewBuilder private var full: some View {
        let words = VStack(alignment: .leading, spacing: 2) {
            Text(video.name).font(.system(size: small ? 13 : 15, weight: .semibold)).lineLimit(small ? 2 : 3).help(video.name).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            let makers = Makers.shared.of(video)
            HStack(spacing: 6) {
                MakerNames(video: video, more: Fmt.duration(video.duration)).foregroundStyle(Theme.dim)
                // With several the card behind their names has a button for each.
                if let c = makers.channels.first, makers.channels.count == 1, makers.more == 0, YouTubeAccount.isYouTube(c.link), model.channels[c.link] == nil {
                    Spacer(minLength: 0)
                    Button(L("ch.follow")) { model.follow(c) }
                        .buttonStyle(LinkButtonStyle()).fixedSize().help(L("ch.followHelp"))
                }
            }
            .font(.callout)
        }
        if small {
            HStack(alignment: .top, spacing: 11) {
                Thumbnail(url: video.cover, cornerRadius: 8, maxPixel: 240).frame(width: 92, height: 52)
                    .overlay { if !watching { PlaySign(size: 28) { watch() } } }
                words.frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Thumbnail(url: video.cover, cornerRadius: 11, maxPixel: 700).aspectRatio(16 / 9, contentMode: .fit)
                .overlay { if !watching { PlaySign(size: 54) { watch() } } }
            words
        }
    }

    private var watching: Bool { video.upcoming || (model.place == .watch && model.watch.item?.key == video.key) }
    private func watch() { model.watch(video, in: model.neighbours(of: video)) }
}

/// One click, or everything by hand.
private struct Tabs: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Segments(selection: $model.tab, choices: [(.fast, L("tab.fast")), (.custom, L("tab.custom"))], label: L("dlType"))
    }
}

/// What the site has of this video, in a few marks.
private struct Facts: View {
    let info: VideoInfo

    var body: some View {
        FlowLayout(spacing: 5) {
            if info.hasHDR {
                HDRBadge(size: 10).help(info.hdrTypes.joined(separator: ", ") + (info.maxHDRRes.map { ", " + L("hdr.upTo", "\($0)") } ?? ""))
            }
            if let r = info.maxRes { Pill(text: Fmt.resName(r)).help(info.videoCodecs.joined(separator: ", ")) }
            if let f = info.maxFPS, f > 30 { Pill(text: "\(Int(f.rounded())) fps") }
            if !info.formats.isEmpty { SubtitleChip(info: info); AudioChips(info: info) }
            if let v = info.viewCount { Pill(text: L("views", Fmt.count(v))).help(Fmt.uploadDate(info.uploadDate) ?? "") }
        }
    }
}

/// Whether the video has subtitles: by people (with the number of languages), automatic only, or none.
struct SubtitleChip: View {
    let info: VideoInfo
    var body: some View {
        if !info.subtitleLanguages.isEmpty {
            Pill(text: "\(info.subtitleLanguages.count)", systemImage: "captions.bubble.fill")
                .help(L("pill.subs", "\(info.subtitleLanguages.count)") + "\n" + info.subtitleLanguages.compactMap { MediaNames.language($0) }.joined(separator: ", ")
                      + (info.autoCaptionLanguage.map { "\n" + L("subs.autoLang", MediaNames.language($0) ?? $0) } ?? ""))
                .accessibilityLabel(L("pill.subs", "\(info.subtitleLanguages.count)"))
        } else if let a = info.autoCaptionLanguage {
            Pill(text: L("pill.autoSubs"), systemImage: "captions.bubble").help(L("subs.autoLang", MediaNames.language(a) ?? a))
        } else {
            Pill(text: L("pill.noSubs"), systemImage: "captions.bubble")
        }
    }
}

/// The source's audio as marks, one per channel layout: "Stereo · Opus · AAC", "Mono · AAC", "5.1 · E-AC-3".
struct AudioChips: View {
    let info: VideoInfo

    var body: some View {
        let tracks = info.audioTracks
        ForEach(SourceAudioTrack.channelGroups(tracks), id: \.title) { g in
            Pill(text: g.title.components(separatedBy: " · ").first ?? g.title, systemImage: "waveform").help(g.title + "\n" + g.details)
        }
        if tracks.contains(where: \.atmos) { Pill(text: "Dolby Atmos", systemImage: "dot.radiowaves.left.and.right") }
        if info.audioLanguages.count > 1 {
            Pill(text: "\(info.audioLanguages.count)", systemImage: "globe")
                .help(L("pill.langs", "\(info.audioLanguages.count)") + "\n" + info.audioLanguages.compactMap { MediaNames.language($0) }.joined(separator: ", "))
                .accessibilityLabel(L("pill.langs", "\(info.audioLanguages.count)"))
        }
    }
}

/// It is on this Mac already.
private struct SavedRow: View {
    @Environment(AppModel.self) private var model
    let file: SavedFile

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good)
            Text([L("pl.have"), file.quality].compactMap { $0 }.joined(separator: ": ")).font(.callout.weight(.medium)).foregroundStyle(Theme.good).lineLimit(1)
                .help(file.path)
            Spacer(minLength: 0)
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Image(systemName: "folder") }
                .buttonStyle(SoftButtonStyle(circle: true)).help(L("showFinder")).accessibilityLabel(L("showFinder"))
            Button { model.play(file) } label: { Image(systemName: "play.fill") }
                .buttonStyle(SoftButtonStyle(circle: true)).help(L("lib.play")).accessibilityLabel(L("lib.play"))
        }
    }
}

/// A video opened from a playlist: the whole list is one switch away.
private struct WholePlaylistRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if model.picks.isEmpty, !model.isList, model.targetURL == model.normalizedURL, YTDLP.looksLikePlaylist(model.normalizedURL, yesPlaylist: true) {
            Toggle(isOn: $model.options.playlist) { Text(L("list.whole")).frame(maxWidth: .infinity, alignment: .leading) }
                .toggleStyle(.switch).controlSize(.small).tint(Theme.brand)
        }
    }
}

// MARK: - The devices

/// A button for each device; the one used last stands out.
private struct DeviceList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let info = model.currentInfo.flatMap { $0.isPlaylist || !model.picks.isEmpty ? nil : $0 }
        VStack(spacing: 7) {
            ForEach(model.destinations) { d in
                let o = model.options(for: d)
                DeviceButton(device: d, about: d.about(o, info), size: size(o, info), lit: model.last == d, busy: model.isAnalyzing && model.picks.isEmpty) { model.fetch(d) }
            }
        }
        .disabled(!model.canDownload)
    }

    private func size(_ o: DownloadOptions, _ info: VideoInfo?) -> String? {
        if let info { return FormatPredictor.size(info, o, manual: "").map { "≈ " + Fmt.bytes($0) } }
        let lengths: [Double?] = model.isList ? model.chosenEntries.map(\.duration) : model.picks.isEmpty ? [model.subject?.duration] : model.picks.map(\.duration)
        let all = lengths.map { SizeGuess.bytes($0, o) }
        guard !all.isEmpty, !all.contains(nil) else { return nil }
        return "≈ " + Fmt.bytes(all.compactMap { $0 }.reduce(0, +))
    }
}

struct DeviceIcon: View {
    let device: Destination
    /// On the filled button.
    var lit = false

    var body: some View {
        Image(systemName: device.icon)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(device == .telegram && !lit ? Color(hex: 0x1B1820) : .white)
            .frame(width: 34, height: 34)
            .background(lit ? .white.opacity(0.22) : color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }

    private var color: Color {
        switch device {
        case .computer: Theme.indigo
        case .iphone: Theme.teal
        case .telegram: Theme.gold
        case .music: Theme.brand
        case .mine: Color(hex: 0x5F5A66)
        }
    }
}

struct DeviceButton: View {
    let device: Destination
    let about: String
    var size: String?
    var lit = false
    var busy = false
    var icon = "arrow.down.to.line"
    let action: () -> Void
    @State private var over = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        Button(action: action) {
            HStack(spacing: 11) {
                DeviceIcon(device: device, lit: lit)
                VStack(alignment: .leading, spacing: 1) {
                    Text(device.title).fontWeight(.semibold)
                    Text(about).font(.callout).foregroundStyle(lit ? .white.opacity(0.88) : Theme.dim).minimumScaleFactor(0.85)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                if let size { Text(size).font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize() }
                else if busy { ProgressView().controlSize(.mini) }
                Image(systemName: icon).font(.callout.weight(.semibold)).foregroundStyle(lit ? .white : Theme.accent)
            }
            .foregroundStyle(lit ? .white : Theme.ink)
            .padding(.leading, 8).padding(.trailing, 12)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(lit ? Theme.brand : Theme.card, in: shape)
            .overlay(shape.strokeBorder(lit ? .clear : over ? Theme.accent.opacity(0.6) : Theme.line))
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .accessibilityLabel([device.forTitle, about, size].compactMap { $0 }.joined(separator: ", "))
    }
}

// MARK: - Several videos

/// Ticked videos, or the ticked part of a playlist.
private struct ManyPanel: View {
    @Environment(AppModel.self) private var model
    @State private var height: CGFloat = 800

    var body: some View {
        let list = model.picks.isEmpty
        let covers = list ? model.chosenEntries.prefix(3).map { $0.cover ?? $0.thumbnail } : model.picks.prefix(3).map(\.cover)
        let count = list ? model.chosenCount ?? 0 : model.picks.count
        let lengths = list ? model.chosenEntries.map(\.duration) : model.picks.map(\.duration)
        let total = lengths.compactMap { $0 }.reduce(0, +)
        let custom = model.tab == .custom
        PanelBody {
            if !custom, height > 600 { Stack(covers: covers) }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(count == 0 ? L("pl.empty") : L("sel.count", "\(count)")).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    if total > 0 {
                        Text(lengths.contains(nil) ? L("sel.atLeast", Fmt.duration(total) ?? "") : L("sel.total", Fmt.duration(total) ?? "")).font(.callout).monospacedDigit().foregroundStyle(Theme.dim)
                    }
                }
                Spacer(minLength: 0)
                if !list { Button(L("cancel")) { model.picks = [] }.buttonStyle(LinkButtonStyle()) }
            }
            Tabs()
            if custom {
                CustomSettings()
            } else {
                DeviceList()
                Text(model.options.skipDownloaded ? L("sel.note") : L("sel.noteAll")).font(.callout).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
        } foot: {
            if custom { CustomFoot() }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }
}

/// Three pictures lying on each other.
private struct Stack: View {
    let covers: [URL?]

    var body: some View {
        ZStack {
            ForEach(Array(covers.enumerated().reversed()), id: \.offset) { i, url in
                Thumbnail(url: url, cornerRadius: 9, maxPixel: 440)
                    .frame(width: 184, height: 104)
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.panel, lineWidth: 3))
                    .rotationEffect(.degrees([0, 7, -7][min(i, 2)]))
                    .offset(x: [0, 44, -44][min(i, 2)], y: i == 0 ? 0 : 4)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 132)
        .accessibilityHidden(true)
    }
}

// MARK: - Under way

/// The video in the panel is being downloaded, waits, or couldn't be.
private struct JobPanel: View {
    @Environment(AppModel.self) private var model
    let task: DownloadTask

    var body: some View {
        let dm = model.downloads
        if task.status == .failed {
            ProblemBox(text: task.errorMessage ?? L("error")) { dm.retry(task) }
            Button(L("dl.drop")) { dm.remove(task) }.buttonStyle(SoftButtonStyle(wide: true))
        } else {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    Text(task.status == .queued ? L("queued") : task.status == .paused ? L("paused") : task.indeterminate && task.isActive ? "…" : "\(Int(task.progress * 100))%")
                        .font(.system(size: 26, weight: .bold)).monospacedDigit()
                        .foregroundStyle(task.isActive ? Theme.accent : Theme.ink)
                    Spacer(minLength: 6)
                    Text([task.speed, task.eta.isEmpty ? "" : L("left", task.eta)].filter { !$0.isEmpty }.joined(separator: ", "))
                        .font(.callout).monospacedDigit().foregroundStyle(Theme.dim).lineLimit(1)
                }
                LoadBar(value: task.progress, running: task.isActive, height: 14)
                Text([task.destination?.forTitle, task.sizeText.nonEmpty].compactMap { $0 }.joined(separator: ", ").nonEmpty ?? task.summary).font(.callout).lineLimit(1).help(task.summary)
                if !task.stage.isEmpty, task.status != .queued, task.status != .paused {
                    Text(task.stage).font(.callout).foregroundStyle(task.status == .waiting ? Theme.warn : Theme.dim).lineLimit(2)
                }
                if task.status == .queued, dm.nightOnly { Text(L("night.waits")).font(.callout).foregroundStyle(Theme.dim) }
            }
            HStack(spacing: 8) {
                switch task.status {
                case .queued, .waiting:
                    Button { dm.startNow(task) } label: { Label(L("dl.now"), systemImage: "play.fill") }.buttonStyle(SoftButtonStyle(wide: true))
                case .paused:
                    Button { dm.resume(task) } label: { Label(L("resume"), systemImage: "play.fill") }.buttonStyle(SoftButtonStyle(lit: true, wide: true))
                default:
                    if task.canPause { Button { dm.pause(task) } label: { Label(L("pause"), systemImage: "pause.fill") }.buttonStyle(SoftButtonStyle(wide: true)) }
                }
                Button { dm.cancel(task) } label: { Label(L("stop"), systemImage: "xmark") }.buttonStyle(SoftButtonStyle(wide: true))
            }
            Button(L("dl.other")) { model.showChoices = true }.buttonStyle(LinkButtonStyle())
        }
    }
}

// MARK: - The order of downloads

private struct QueuePanel: View {
    @Environment(AppModel.self) private var model
    /// Bytes per second.
    private static let speeds = [500_000, 1_000_000, 2_000_000, 5_000_000, 10_000_000, 20_000_000, 50_000_000]

    var body: some View {
        @Bindable var model = model
        @Bindable var dm = model.downloads
        PanelBody {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("order.title")).font(.system(size: 15, weight: .semibold))
                Text(L("order.about")).font(.callout).foregroundStyle(Theme.dim)
            }
            .padding(.top, 8)
            .padding(.bottom, 4)
            SettingRow(L("order.once")) {
                Segments(selection: $model.options.maxConcurrent, choices: (1...5).map { ($0, "\($0)") }, label: L("order.once"), wide: false).fixedSize()
            }
            SettingRow(L("speed")) {
                ChoiceMenu(title: L("speed"), selection: $model.options.speedLimit, choices: [0] + Self.speeds) { $0 == 0 ? L("speed.none") : Fmt.bytes(Int64($0)) + "/s" }
            }
            if model.options.speedLimit > 0 { Text(L("speed.foot")).font(.caption).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true) }
            Divider().padding(.vertical, 3)
            Toggle(isOn: $dm.nightOnly) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("night.title"))
                    Text(dm.nightOnly ? L("night.on") : L("night.about")).font(.caption).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch).controlSize(.small).tint(Theme.brand)
            SettingRow(L("after.title")) {
                ChoiceMenu(title: L("after.title"), selection: $dm.afterAll, choices: [DownloadManager.AfterAll.nothing, .sleep, .quit]) {
                    switch $0 {
                    case .nothing: L("after.nothing")
                    case .sleep: L("after.sleep")
                    case .quit: L("after.quit")
                    }
                }
            }
            if dm.afterAll != .nothing { Text(L("after.about")).font(.caption).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

// MARK: - A saved file

private struct FilePanel: View {
    @Environment(AppModel.self) private var model
    let file: SavedFile
    @State private var media: FileMedia?

    var body: some View {
        PanelBody {
            FilePicture(file: file, cornerRadius: 11, maxPixel: 700).aspectRatio(16 / 9, contentMode: .fit)
            Text(file.title).font(.system(size: 15, weight: .semibold)).lineLimit(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            HStack(spacing: 8) {
                let other = model.playsHere || file.isMusic
                Button { model.play(file) } label: { Label(L("lib.play"), systemImage: "play.fill") }.buttonStyle(PrimaryButtonStyle(wide: true))
                    .help(model.playsHere ? "Lumigrab" : model.player(for: file).map { FileManager.default.displayName(atPath: $0.path) } ?? "Lumigrab")
                Button { model.playOther(file) } label: { Image(systemName: other ? "arrow.up.forward.app" : "play.rectangle") }.buttonStyle(SoftButtonStyle(circle: true))
                    .help(L(other ? "lib.other" : "lib.here")).accessibilityLabel(L(other ? "lib.other" : "lib.here"))
            }
            HStack(spacing: 8) {
                Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Label("Finder", systemImage: "folder") }.buttonStyle(SoftButtonStyle(wide: true))
                    .help(L("showFinder"))
                ShareLink(item: file.url) { Label(L("lib.share"), systemImage: "square.and.arrow.up") }.buttonStyle(SoftButtonStyle(wide: true))
            }
            VStack(spacing: 0) {
                fact(L("quality"), media?.summary ?? file.quality ?? file.url.pathExtension.uppercased())
                fact(L("mi.size"), Fmt.bytes(file.size))
                if let d = Fmt.duration(media?.duration) { fact(L("mi.duration"), d) }
                fact(L("lib.folder"), FileManager.default.displayName(atPath: (file.path as NSString).deletingLastPathComponent), help: file.path)
                if let link = model.link(of: file) {
                    HStack(spacing: 10) {
                        Text(L("link.name")).font(.callout).foregroundStyle(Theme.dim)
                        Spacer(minLength: 0)
                        LinkLine(link: link).padding(.trailing, -5)
                    }
                    .frame(minHeight: 30)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
                }
            }
            Text(L("lib.convert")).font(.headline).padding(.top, 4)
            VStack(spacing: 7) {
                ForEach([Destination.iphone, .telegram, .music].filter { !file.isMusic || $0 == .music }) { d in
                    if let o = d.conversion(model.options, mine: model.mine) {
                        DeviceButton(device: d, about: o.mode == .audioOnly ? d.about(o, nil) : Fmt.resName(o.quality.rawValue) + ", MP4", icon: "arrow.triangle.2.circlepath") { model.convert(file, for: d) }
                    }
                }
            }
        }
        .task {
            if let probe = model.tools.ffprobe { media = await MediaInspector.inspect(file.url, ffprobe: probe) }
        }
    }

    private func fact(_ name: String, _ value: String, help: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name).foregroundStyle(Theme.dim)
            Spacer(minLength: 0)
            Text(value).lineLimit(1).truncationMode(.middle).monospacedDigit().help(help ?? value).textSelection(.enabled)
        }
        .font(.callout)
        .frame(minHeight: 30)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}
