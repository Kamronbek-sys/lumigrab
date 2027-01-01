import SwiftUI

/// Every setting for those who want to choose by hand: one line each, with what is set now.
/// The finer ones open in a small panel, so the side of the window keeps its height.
struct CustomSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.panelHeight) private var height

    var body: some View {
        @Bindable var model = model
        let mode = model.options.mode, several = !model.picks.isEmpty || model.isList
        Segments(selection: $model.options.mode, choices: DownloadMode.simple.map { ($0, $0.title) }, label: L("dlType"))
        if !several, let info = model.currentInfo, info.audioLanguages.count > 1, mode != .videoOnly { AudioLanguageRow() }
        VStack(spacing: height < 710 ? 2 : height < 790 ? 3 : 7) {
            switch mode {
            case .videoAudio, .videoOnly: QualityRow()
            case .audioOnly: AudioRows()
            case .manual: EmptyView()
            }
            // Chosen for a dubbed video and still in force, where nothing else would tell.
            if several || model.currentInfo == nil, model.options.wantedLanguage != nil || model.options.wantsOriginal {
                SettingRow(L("ml.lang")) {
                    ChoiceMenu(title: L("ml.lang"), selection: $model.options.audioLanguage, choices: ["", DownloadOptions.original] + (model.options.wantedLanguage.map { [$0] } ?? [])) {
                        $0.isEmpty ? L("watch.autoQuality") : $0 == DownloadOptions.original ? L("ml.original") : MediaNames.language($0) ?? $0
                    }
                }
            }
            ForEach(OptionKind.shown(mode)) { OptionRow(kind: $0) }
            ExactRow(several: several)
            FolderRow()
        }
        Extras()
        if !several, model.clipLimit != nil { ClipSettings() }
        if mode != .audioOnly { HDRWarnings() }
        if mode == .audioOnly, model.options.audioFormat.isLossless { Note("info.circle", Theme.dim, L("aud.note")) }
    }
}

/// The button all these settings lead to. It stays in sight.
struct CustomFoot: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let size = model.picks.isEmpty ? model.currentInfo.flatMap { FormatPredictor.size($0, model.options, manual: model.manualSpec) } : nil
        VStack(spacing: 4) {
            Button { model.fetch(nil) } label: {
                HStack(spacing: 9) {
                    Label(L("download"), systemImage: "arrow.down.to.line")
                    if let size { Text("≈ " + Fmt.bytes(size)).font(.callout).monospacedDigit().opacity(0.85) }
                }
            }
            .buttonStyle(PrimaryButtonStyle(wide: true, height: 42))
            .disabled(!model.canDownload)
            .help(model.summary.title + "\n" + model.summary.detail)
            Button(L("mine.save", L("to.mine"))) { model.saveMine() }
                .buttonStyle(LinkButtonStyle())
                .disabled(model.options.mode == .manual || model.mineIsSame)
                .help(L("mine.help"))
        }
        .padding(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

/// The value of a setting with a sign that there is more behind it.
struct ValueLabel: View {
    let text: String
    var on = false

    var body: some View {
        HStack(spacing: 7) {
            Text(text).font(.callout.weight(on ? .semibold : .medium)).foregroundStyle(on ? Theme.accent : Theme.ink).lineLimit(1).truncationMode(.middle)
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.dim)
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// One of several: a click opens the list, the next one picks.
struct ChoiceMenu<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let choices: [Value]
    /// Sets the last ones apart.
    var rare: [Value] = []
    var short: ((Value) -> String)?
    let name: (Value) -> String

    var body: some View {
        let now = (short ?? name)(selection)
        Menu {
            Picker(title, selection: $selection) {
                ForEach(choices, id: \.self) { Text(name($0)).tag($0) }
                if !rare.isEmpty {
                    Divider()
                    ForEach(rare, id: \.self) { Text(name($0)).tag($0) }
                }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: { ValueLabel(text: now) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .frame(maxWidth: 190, alignment: .trailing)
            .accessibilityLabel(title + ": " + now)
    }
}

private struct QualityRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let info = model.picks.isEmpty ? model.currentInfo.flatMap { $0.isPlaylist || $0.formats.isEmpty ? nil : $0 } : nil
        SettingRow(L("quality")) {
            ChoiceMenu(title: L("quality"), selection: $model.options.quality, choices: choices(info), short: { q in
                q == .best ? [q.title, info?.maxRes.map { "(" + Fmt.resName($0) + ")" }].compactMap { $0 }.joined(separator: " ") : Fmt.resName(q.rawValue)
            }) { q in [q.title + hdr(q, info), size(q, info)].compactMap { $0 }.joined(separator: " — ") }
        }
    }

    /// For an analysed video only what it really has; the current choice stays in sight in any case.
    private func choices(_ info: VideoInfo?) -> [VideoQuality] {
        guard let info else { return VideoQuality.allCases }
        return VideoQuality.allCases.filter { $0 == .best || info.availableRes.contains($0.rawValue) || $0 == model.options.quality }
    }

    private func hdr(_ q: VideoQuality, _ info: VideoInfo?) -> String { q != .best && info?.hdrRes.contains(q.rawValue) == true ? ", HDR" : "" }

    private func size(_ q: VideoQuality, _ info: VideoInfo?) -> String? {
        var o = model.options
        o.quality = q
        return info.flatMap { FormatPredictor.size($0, o, manual: "") }.map { "≈ " + Fmt.bytes($0) }
    }
}

private struct AudioRows: View {
    @Environment(AppModel.self) private var model
    private static let common: [AudioFormat] = [.mp3, .m4a, .flac, .wav, .opus, .best]
    private static let rest = AudioFormat.allCases.filter { !common.contains($0) }

    var body: some View {
        @Bindable var model = model
        let format = model.options.audioFormat
        SettingRow(L("format")) {
            ChoiceMenu(title: L("format"), selection: $model.options.audioFormat, choices: Self.common, rare: Self.rest, short: { $0.title.brief }) { $0.title }
        }
        if !format.isLossless, format != .best {
            SettingRow(L("quality")) {
                ChoiceMenu(title: L("quality"), selection: $model.options.audioQuality, choices: AudioQuality.allCases) { $0.title }
            }
        }
    }
}

/// A setting whose choices need more room than a list: they open in a panel beside it.
private struct OptionRow: View {
    @Environment(AppModel.self) private var model
    let kind: OptionKind
    @State private var open = false

    var body: some View {
        let value = kind.value(model)
        SettingRow(kind.title) {
            Button { open.toggle() } label: { ValueLabel(text: value, on: kind.isOn(model)) }
                .buttonStyle(.plain)
                .frame(maxWidth: 190, alignment: .trailing)
                .help(kind.title + ": " + value)
                .accessibilityLabel(kind.title + ": " + value)
                .popover(isPresented: $open, arrowEdge: .leading) { OptionPanel(kind: kind) }
        }
    }
}

/// For those who know exactly which stream they want: the table of all formats, or the code itself.
private struct ExactRow: View {
    @Environment(AppModel.self) private var model
    let several: Bool
    @State private var open = false

    var body: some View {
        let on = model.options.mode == .manual
        let formats = model.currentInfo?.formats ?? []
        let value = !on ? L("exact.off") : model.manualSpec.trimmed.nonEmpty.map { FormatsView.describe($0, in: several ? [] : formats) } ?? L("exact.pick")
        SettingRow(L("exact.title")) {
            HStack(spacing: 4) {
                if on {
                    Button { model.manualSpec = ""; model.options.mode = .videoAudio } label: { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                        .buttonStyle(SoftButtonStyle(circle: true)).help(L("exact.off")).accessibilityLabel(L("exact.off"))
                }
                Button { if several || formats.isEmpty { open.toggle() } else { model.showFormats = true } } label: { ValueLabel(text: value, on: on) }
                    .buttonStyle(.plain)
                    .help(L("exact.help"))
                    .accessibilityLabel(L("exact.title") + ": " + value)
                    .popover(isPresented: $open, arrowEdge: .leading) { OptionPanel(kind: .code) }
            }
            .frame(maxWidth: 210, alignment: .trailing)
        }
    }
}

struct FolderRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let path = model.options.outputPath
        SettingRow(L("saveTo")) {
            Menu {
                Button(L("change")) { model.chooseOutputFolder() }
                Button(L("folder.help")) { NSWorkspace.shared.open(model.options.outputURL) }
            } label: { ValueLabel(text: FileManager.default.displayName(atPath: path)) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .frame(maxWidth: 190, alignment: .trailing)
                .help(Fmt.abbreviatePath(path))
                .accessibilityLabel(L("saveTo") + ": " + Fmt.abbreviatePath(path))
        }
    }
}

/// What goes into the file besides picture and sound: on or off with one click.
private struct Extras: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        FlowLayout(spacing: 6) {
            chip(L("x.cover"), L("thumb"), $model.options.embedThumbnail)
            if model.options.mode != .audioOnly { chip(L("x.chapters"), L("chapters"), $model.options.embedChapters) }
            chip(L("x.meta"), L("meta"), $model.options.embedMetadata)
            chip(L("x.sponsor"), L("sponsor"), $model.options.sponsorBlock)
        }
    }

    private func chip(_ name: String, _ help: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            HStack(spacing: 5) {
                Image(systemName: on.wrappedValue ? "checkmark" : "plus").font(.system(size: 9, weight: .bold))
                Text(name).font(.callout.weight(.medium))
            }
            .foregroundStyle(on.wrappedValue ? Theme.accent : Theme.ink)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(on.wrappedValue ? Theme.accent.opacity(0.13) : Theme.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .toggleStyle(.button)
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(name)
    }
}

extension DownloadMode {
    static let simple: [DownloadMode] = [.videoAudio, .audioOnly, .videoOnly]
}

/// A dubbed video: which language to take the sound in. The choice stays for the next dubbed video.
struct AudioLanguageRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let info = model.currentInfo, !info.isPlaylist, info.audioLanguages.count > 1 {
            let original = info.audioTracks.first(where: \.isOriginal)?.language
            let rest = info.audioLanguages.filter { $0 != original }
                .map { (code: $0, name: MediaNames.language($0) ?? $0) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            let originalName = L("ml.original") + (original.map { " — " + (MediaNames.language($0) ?? $0) } ?? "")
            // What "as the Mac speaks" comes to with this video.
            let usual = MacLanguages.main.flatMap { MacLanguages.first($0, in: info.audioLanguages) { $0 } } ?? original
            let usualName = L("watch.autoQuality") + (usual.map { " — " + (MediaNames.language($0) ?? $0) } ?? "")
            let chosen = model.options.wantsOriginal ? DownloadOptions.original : rest.first { $0.code == model.options.audioLanguage }?.code ?? ""
            let full = { (code: String) in code.isEmpty ? usualName : code == DownloadOptions.original ? originalName : rest.first { $0.code == code }?.name ?? code }
            SettingRow(L("ml.lang")) {
                ChoiceMenu(title: L("ml.lang"), selection: Binding(get: { chosen }, set: { model.options.audioLanguage = $0 }), choices: ["", DownloadOptions.original] + rest.map(\.code),
                           short: { full($0).components(separatedBy: " — ").last ?? "" }, name: full)
            }
            .help(L("ml.title", "\(info.audioLanguages.count)"))
        }
    }
}

/// Settings that would give another result than the user expects. Never hidden inside a closed row.
private struct HDRWarnings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let list = warnings
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(list, id: \.self) { Note.warning($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(11)
            .background(Theme.warnBack, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var warnings: [String] {
        let info = model.currentInfo, o = model.options
        guard model.sourceHasHDR != false || o.hdrMode == .hdrOnly else { return [] }
        var out: [String] = []
        if o.hdrMode == .hdrOnly && o.codec == .h264 && o.mode != .manual { out.append(L("warn.h264")) }
        if o.hdrMode == .hdrOnly, o.mode != .manual, let info, !info.isPlaylist, !info.hasHDR, !info.formats.isEmpty {
            out.append(L("warn.noHDR"))
        }
        if !o.reencode && o.hdrConversion == .toneMapSDR && !model.tools.hasZscale { out.append(L("warn.noToneMap")) }
        // The video has HDR, but these settings would pick an SDR stream.
        if model.sourceHasHDR == true, o.hdrMode != .sdrOnly, let v = model.predicted?.video, !v.isHDR {
            out.append(o.mode == .manual ? L("warn.hdrNotPickedManual")
                                         : L("warn.hdrNotPicked", info?.maxHDRRes.map { "\($0)p" } ?? "?"))
        }
        if model.sourceHasHDR == true, o.willReencode, o.hdrMode != .sdrOnly, !o.outVideo.supportsHDR { out.append(L("warn.toSDR")) }
        return out
    }
}

// MARK: - The panels

enum OptionKind: Identifiable, CaseIterable {
    case code, format, hdr, subtitles, convert
    var id: Self { self }

    static func shown(_ mode: DownloadMode) -> [OptionKind] {
        switch mode {
        case .audioOnly: []
        case .manual: [.hdr, .subtitles, .convert]
        default: [.hdr, .format, .convert, .subtitles]
        }
    }

    var icon: String {
        switch self {
        case .code: "number"
        case .format: "film.stack"
        case .hdr: "sun.max"
        case .subtitles: "captions.bubble"
        case .convert: "arrow.triangle.2.circlepath"
        }
    }

    var title: String {
        switch self {
        case .code: L("fmtCode")
        case .format: L("format")
        case .hdr: "HDR"
        case .subtitles: L("subtitles")
        case .convert: L("enc.section")
        }
    }

    @MainActor func isOn(_ model: AppModel) -> Bool {
        let o = model.options
        return switch self {
        case .subtitles: o.subtitles && o.clip == nil && value(model) != L("pill.noSubs")
        case .convert: o.reencode
        case .hdr: model.sourceHasHDR != false && (o.hdrMode != .auto && o.mode != .manual || o.hdrConversion != .none && !o.reencode)
        default: false
        }
    }

    /// What is set now, in a word or two.
    @MainActor func value(_ model: AppModel) -> String {
        let o = model.options
        switch self {
        case .code: return model.manualSpec.trimmed.isEmpty ? "—" : model.manualSpec.trimmed
        case .format:
            return [o.reencode ? nil : o.container.rawValue.uppercased(),
                    o.codec == .auto ? nil : o.codec == .h264 ? "H.264" : o.codec.title,
                    o.fps == .max30 ? "30 fps" : nil].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? L("codec.auto").brief
        case .hdr:
            if model.sourceHasHDR == false { return "SDR" }
            let kept = o.mode == .manual || o.hdrMode == .auto ? "" : o.hdrMode.title
            let made = o.reencode || o.hdrConversion == .none ? "" : o.hdrConversion == .appleHDR ? "→ Apple HDR" : "→ SDR"
            return [kept, made].filter { !$0.isEmpty }.joined(separator: " ").nonEmpty
                ?? (o.mode == .manual ? L("conv.none") : o.hdrMode.title).brief
        case .subtitles:
            let info = model.currentInfo.flatMap { $0.isPlaylist || $0.formats.isEmpty ? nil : $0 }
            if let info, info.subtitleLanguages.isEmpty, info.autoCaptionLanguage == nil { return L("pill.noSubs") }
            guard o.subtitles, o.clip == nil else { return L("off") }
            // One language by its name, several as they were typed.
            guard !o.subtitleLangs.contains(where: { ",.* ".contains($0) }) else { return o.subtitleLangs }
            return MediaNames.language(o.subtitleLangs) ?? o.subtitleLangs
        case .convert: return o.reencode ? o.encodeSettings.label : L("off")
        }
    }
}

/// The settings behind one tile.
struct OptionPanel: View {
    @Environment(AppModel.self) private var model
    let kind: OptionKind

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label { Text(kind.title) } icon: { Image(systemName: kind.icon).foregroundStyle(Theme.accent) }.font(.headline)
                Spacer(minLength: 12)
                if kind == .subtitles { onOff($model.options.subtitles) }
                if kind == .convert { onOff($model.options.reencode) }
            }
            switch kind {
            case .code: ManualCode()
            case .format: FormatSettings()
            case .hdr: HDRSettings()
            case .subtitles: SubtitleSettings()
            case .convert: ConversionSettings()
            }
        }
        .padding(18)
        .frame(width: 430, alignment: .leading)
        .tint(Theme.accent)
        .environment(\.layoutDirection, Localizer.shared.isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, Localizer.shared.locale)
    }

    private func onOff(_ on: Binding<Bool>) -> some View {
        Toggle(kind.title, isOn: on).toggleStyle(.switch).labelsHidden()
    }
}

private func footnote(_ text: String) -> some View {
    Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
}

/// For those who know the code of the format they want; choosing in the table fills it in.
struct ManualCode: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        SettingRow(L("fmtCode")) {
            // Typing a code chooses it; an empty field goes back to the usual way.
            TextField(L("fmtCode"), text: Binding(get: { model.manualSpec }, set: { v in
                model.manualSpec = v
                if !v.trimmed.isEmpty { model.options.mode = .manual } else if model.options.mode == .manual { model.options.mode = .videoAudio }
            }), prompt: Text(L("fmtCode.prompt")))
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
                .frame(maxWidth: 230)
        }
        if !model.options.reencode { ContainerPicker() }
        footnote(L("manual.foot"))
    }
}

private struct ContainerPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        SettingRow(L("container")) {
            Picker(L("container"), selection: $model.options.container) {
                ForEach(VideoContainer.allCases) { Text($0.title).tag($0) }
            }
            .fixedSize()
        }
    }
}

private struct FormatSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if !model.options.reencode { ContainerPicker() }
        SettingRow(L("codec")) {
            Picker(L("codec"), selection: $model.options.codec) {
                ForEach(VideoCodec.allCases) { Text($0.title).tag($0) }
            }
            .fixedSize()
        }
        SettingRow(L("fps")) {
            Picker(L("fps"), selection: $model.options.fps) {
                ForEach(FPSPreference.allCases) { Text($0.title).tag($0) }
            }
            .fixedSize()
        }
    }
}

private struct HDRSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let info = model.currentInfo, o = model.options
        if model.sourceHasHDR == false {
            // An SDR video: only "HDR only" can be wrong here, and it can be put right.
            Note("info.circle", .secondary, L("hdr.sdrOnlyVideo"))
            if o.hdrMode == .hdrOnly, o.mode != .manual { rangePicker }
        } else {
            if let info, !info.isPlaylist {
                if info.hasHDR {
                    Note("checkmark.seal.fill", .green, L("hdr.has", info.maxHDRRes.map { L("hdr.upTo", "\($0)") } ?? "HDR"))
                } else if !info.formats.isEmpty {
                    Note("info.circle", .secondary, L("hdr.none"))
                }
            }
            if o.mode != .manual { rangePicker }
            // With re-encoding on, HDR is handled in the conversion panel.
            if !o.reencode {
                SettingRow(L("hdrConv")) {
                    Picker(L("hdrConv"), selection: $model.options.hdrConversion) {
                        ForEach(HDRConversion.allCases) { Text($0.title).tag($0) }
                    }
                    .frame(maxWidth: 250, alignment: .trailing)
                }
                if o.hdrConversion != .none { Toggle(L("keepOrig"), isOn: $model.options.keepOriginal) }
            }
            footnote((Display.supportsHDR ? L("hdr.footYes") : L("hdr.footNo")) + "\n" + L("hdr.footVT"))
        }
    }

    private var rangePicker: some View {
        @Bindable var model = model
        return SettingRow(L("dynRange")) {
            Picker(L("dynRange"), selection: $model.options.hdrMode) {
                ForEach(HDRMode.allCases) { Text($0.title).tag($0) }
            }
            .fixedSize()
        }
    }
}

private struct SubtitleSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let info = model.currentInfo.flatMap { $0.isPlaylist || $0.formats.isEmpty ? nil : $0 }
        if let info, info.subtitleLanguages.isEmpty, info.autoCaptionLanguage == nil {
            Note("captions.bubble", .secondary, L("subs.none"))
        } else {
            if model.options.subtitles {
                if let info {
                    SubtitleLanguagePicker(info: info)
                } else {
                    SettingRow(L("subLangs")) {
                        TextField(L("subLangs"), text: $model.options.subtitleLangs, prompt: Text(L("subLangs.prompt")))
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 200)
                    }
                    Toggle(L("subs.auto"), isOn: $model.options.autoSubtitles)
                }
                SettingRow(L("subs.mode")) {
                    Picker(L("subs.mode"), selection: $model.options.subtitleMode) {
                        ForEach(SubtitleMode.allCases) { Text($0.title.brief).tag($0) }
                    }
                    .fixedSize()
                }
            }
            footnote(model.options.subtitleMode.note)
        }
    }
}

/// Picks one of the video's own subtitle languages (or its automatic captions).
private struct SubtitleLanguagePicker: View {
    @Environment(AppModel.self) private var model
    let info: VideoInfo

    var body: some View {
        let manual = info.subtitleLanguages
        let auto = info.autoCaptionLanguage
        let current = model.options.autoSubtitles && !manual.contains(model.options.subtitleLangs)
            ? "auto:" + model.options.subtitleLangs : model.options.subtitleLangs
        let known = manual + (auto.map { ["auto:" + $0] } ?? [])
        SettingRow(L("subs.lang")) {
            Picker(L("subs.lang"), selection: Binding(get: { current }, set: { v in
                if v.hasPrefix("auto:") {
                    model.options.subtitleLangs = String(v.dropFirst(5))
                    model.options.autoSubtitles = true
                } else {
                    model.options.subtitleLangs = v
                    model.options.autoSubtitles = false
                }
            })) {
                if !known.contains(current) {
                    Text(L("subs.prefList", model.options.subtitleLangs)).tag(current)
                }
                ForEach(manual, id: \.self) { code in
                    Text(MediaNames.language(code) ?? code).tag(code)
                }
                if let auto {
                    Text(L("subs.autoLang", MediaNames.language(auto) ?? auto)).tag("auto:" + auto)
                }
            }
            .fixedSize()
        }
    }
}

/// Re-encode the downloaded video into any container / codec.
private struct ConversionSettings: View {
    @Environment(AppModel.self) private var model
    private static let heights = [0, 4320, 2160, 1440, 1080, 720, 480, 360, 240]

    var body: some View {
        @Bindable var model = model
        let o = model.options
        if !o.reencode {
            footnote(L("enc.enable"))
        } else {
            SettingRow(L("enc.container")) {
                Picker(L("enc.container"), selection: $model.options.outContainer) {
                    ForEach(OutContainer.allCases) { Text($0.title).tag($0) }
                }
                .fixedSize()
            }
            SettingRow(L("enc.vcodec")) {
                Picker(L("enc.vcodec"), selection: $model.options.outVideo) {
                    ForEach(o.outContainer.videoCodecs) { Text($0.title).tag($0) }
                }
                .fixedSize()
            }
            if o.outContainer.audioCodecs != [.none] {
                SettingRow(L("enc.acodec")) {
                    Picker(L("enc.acodec"), selection: $model.options.outAudio) {
                        ForEach(o.outContainer.audioCodecs) { Text($0.title).tag($0) }
                    }
                    .fixedSize()
                }
            }
            if o.outVideo.usesQuality {
                SettingRow(L("enc.quality")) {
                    Picker(L("enc.quality"), selection: $model.options.encQuality) {
                        ForEach(EncodeQuality.allCases) { Text($0.title).tag($0) }
                    }
                    .fixedSize()
                }
            }
            SettingRow(L("enc.res")) {
                Picker(L("enc.res"), selection: $model.options.outHeight) {
                    ForEach(Self.heights, id: \.self) { h in
                        Text(h == 0 ? L("enc.resOrig") : (VideoQuality(rawValue: h)?.title ?? "\(h)p")).tag(h)
                    }
                }
                .fixedSize()
            }
            if o.outVideo.hasHardware {
                Toggle(L("enc.hw"), isOn: $model.options.hwAccel)
            }
            if model.sourceHasHDR == false {
                // SDR source: no HDR choice to make.
            } else if o.outVideo.supportsHDR {
                SettingRow(L("enc.hdr")) {
                    Picker(L("enc.hdr"), selection: $model.options.hdrHandling) {
                        ForEach(HDRHandling.allCases) { Text($0.title).tag($0) }
                    }
                    .fixedSize()
                }
            } else {
                Note("info.circle", .secondary, L("enc.noHDRNote"))
            }
            Toggle(L("enc.keepOrig"), isOn: $model.options.keepOriginal)
            footnote(L("enc.foot"))
        }
    }
}
