import SwiftUI

struct OptionsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker(L("dlType"), selection: $model.options.mode) {
                    ForEach(DownloadMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            if let info = model.currentInfo, !info.isPlaylist, info.audioLanguages.count > 1,
               model.options.mode != .manual {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "globe").foregroundStyle(.teal)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("ml.title", "\(info.audioLanguages.count)")).fontWeight(.semibold)
                            Text(L("ml.settings"))
                                .font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button(L("ml.choose")) { model.formatsTabRequest += 1 }
                    }
                }
            }

            switch model.options.mode {
            case .videoAudio, .videoOnly:
                VideoSection()
                HDRSection()
                ConversionSection()
            case .audioOnly:
                AudioSection()
            case .manual:
                ManualSection()
                HDRSection()
                ConversionSection()
            }
            ExtrasSection()
            StorageSection()
            AppSection()
        }
        .formStyle(.grouped)
    }
}

private struct VideoSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let info = model.currentInfo
        Section(L("video")) {
            Picker(L("quality"), selection: $model.options.quality) {
                ForEach(VideoQuality.allCases) { q in
                    Text(label(q, info)).tag(q)
                }
            }
            Picker(L("codec"), selection: $model.options.codec) {
                ForEach(VideoCodec.allCases) { Text($0.title).tag($0) }
            }
            Picker(L("fps"), selection: $model.options.fps) {
                ForEach(FPSPreference.allCases) { Text($0.title).tag($0) }
            }
            if !model.options.reencode {
                Picker(L("container"), selection: $model.options.container) {
                    ForEach(VideoContainer.allCases) { Text($0.title).tag($0) }
                }
            }
        }
    }

    private func label(_ q: VideoQuality, _ info: VideoInfo?) -> String {
        guard let info, q != .best, !info.isPlaylist else { return q.title }
        if info.hdrRes.contains(q.rawValue) { return q.title + "   ✓ HDR" }
        if info.availableRes.contains(q.rawValue) { return q.title + "   ✓" }
        return q.title
    }
}

private struct HDRSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let info = model.currentInfo
        let o = model.options
        if model.sourceHasHDR == false {
            // An SDR video: nothing HDR-related to choose.
            Section {
                note("info.circle", .secondary, L("hdr.sdrOnlyVideo"))
            } header: {
                HDRBadge(text: "HDR", size: 12)
            }
        } else {
        Section {
            if o.mode != .manual {
                Picker(L("dynRange"), selection: $model.options.hdrMode) {
                    ForEach(HDRMode.allCases) { Text($0.title).tag($0) }
                }
            }
            // With re-encoding on, HDR is handled in the conversion section.
            if !o.reencode {
                Picker(L("hdrConv"), selection: $model.options.hdrConversion) {
                    ForEach(HDRConversion.allCases) { Text($0.title).tag($0) }
                }
                if o.hdrConversion != .none {
                    Toggle(L("keepOrig"), isOn: $model.options.keepOriginal)
                }
            }

            if let info, !info.isPlaylist {
                if info.hasHDR {
                    note("checkmark.seal.fill", .green, L("hdr.has", info.maxHDRRes.map { L("hdr.upTo", "\($0)") } ?? "HDR"))
                } else if !info.formats.isEmpty {
                    note("info.circle", .secondary, L("hdr.none"))
                }
            }
            if o.hdrMode == .hdrOnly && o.codec == .h264 && o.mode != .manual {
                note("exclamationmark.triangle.fill", .orange, L("warn.h264"))
            }
            if o.hdrMode == .hdrOnly, let info, !info.isPlaylist, !info.hasHDR, !info.formats.isEmpty {
                note("exclamationmark.triangle.fill", .orange, L("warn.noHDR"))
            }
            if !o.reencode && o.hdrConversion == .toneMapSDR && !model.tools.hasZscale {
                note("exclamationmark.triangle.fill", .orange, L("warn.noToneMap"))
            }
            // The video has HDR, but these settings would pick an SDR stream.
            if model.sourceHasHDR == true, o.hdrMode != .sdrOnly, o.mode != .audioOnly,
               let v = model.predicted?.video, !v.isHDR {
                note("exclamationmark.triangle.fill", .orange,
                     o.mode == .manual ? L("warn.hdrNotPickedManual")
                                       : L("warn.hdrNotPicked", info?.maxHDRRes.map { "\($0)p" } ?? "?"))
            }
            if model.sourceHasHDR == true, o.willReencode, o.hdrMode != .sdrOnly, !o.outVideo.supportsHDR {
                note("exclamationmark.triangle.fill", .orange, L("w.toneMapped"))
            }
        } header: {
            HDRBadge(text: "HDR", size: 12)
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(Display.supportsHDR
                     ? L("hdr.footYes")
                     : L("hdr.footNo"))
                Text(L("hdr.footVT"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        }
    }

    private func note(_ icon: String, _ color: Color, _ text: String) -> some View {
        Label {
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: icon).foregroundStyle(color)
        }
        .font(.callout)
    }
}

/// Re-encode the downloaded video into any container / codec.
private struct ConversionSection: View {
    @Environment(AppModel.self) private var model
    private static let heights = [0, 4320, 2160, 1440, 1080, 720, 480, 360, 240]

    var body: some View {
        @Bindable var model = model
        let o = model.options
        Section {
            Toggle(L("enc.enable"), isOn: $model.options.reencode)
            if o.reencode {
                Picker(L("enc.container"), selection: $model.options.outContainer) {
                    ForEach(OutContainer.allCases) { Text($0.title).tag($0) }
                }
                Picker(L("enc.vcodec"), selection: $model.options.outVideo) {
                    ForEach(o.outContainer.videoCodecs) { Text($0.title).tag($0) }
                }
                if o.outContainer.audioCodecs != [.none] {
                    Picker(L("enc.acodec"), selection: $model.options.outAudio) {
                        ForEach(o.outContainer.audioCodecs) { Text($0.title).tag($0) }
                    }
                }
                if o.outVideo.usesQuality {
                    Picker(L("enc.quality"), selection: $model.options.encQuality) {
                        ForEach(EncodeQuality.allCases) { Text($0.title).tag($0) }
                    }
                }
                Picker(L("enc.res"), selection: $model.options.outHeight) {
                    ForEach(Self.heights, id: \.self) { h in
                        Text(h == 0 ? L("enc.resOrig") : (VideoQuality(rawValue: h)?.title ?? "\(h)p")).tag(h)
                    }
                }
                if o.outVideo.hasHardware {
                    Toggle(L("enc.hw"), isOn: $model.options.hwAccel)
                }
                if model.sourceHasHDR == false {
                    // SDR source: no HDR choice to make.
                } else if o.outVideo.supportsHDR {
                    Picker(L("enc.hdr"), selection: $model.options.hdrHandling) {
                        ForEach(HDRHandling.allCases) { Text($0.title).tag($0) }
                    }
                } else {
                    Label {
                        Text(L("enc.noHDRNote")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "info.circle").foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
                Toggle(L("enc.keepOrig"), isOn: $model.options.keepOriginal)
            }
        } header: {
            Text(L("enc.section"))
        } footer: {
            if o.reencode {
                Text(L("enc.foot"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct AudioSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section(L("audio")) {
            Picker(L("format"), selection: $model.options.audioFormat) {
                ForEach(AudioFormat.allCases) { Text($0.title).tag($0) }
            }
            Picker(L("quality"), selection: $model.options.audioQuality) {
                ForEach(AudioQuality.allCases) { Text($0.title).tag($0) }
            }
            .disabled(model.options.audioFormat.isLossless || model.options.audioFormat == .best)
            if model.options.audioFormat.isLossless {
                Text(L("aud.note"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct ManualSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            TextField(L("fmtCode"), text: $model.manualSpec, prompt: Text(L("fmtCode.prompt")))
                .font(.body.monospaced())
            if !model.options.reencode {
                Picker(L("container"), selection: $model.options.container) {
                    ForEach(VideoContainer.allCases) { Text($0.title).tag($0) }
                }
            }
        } header: {
            Text(L("mode.manual"))
        } footer: {
            Text(L("manual.foot"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ExtrasSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let isAudio = model.options.mode == .audioOnly
        Section(L("extras")) {
            Toggle(L("wholePlaylist"), isOn: $model.options.playlist)
            if !isAudio {
                let info = model.currentInfo.flatMap { $0.isPlaylist || $0.formats.isEmpty ? nil : $0 }
                let hasSubs = info.map { !$0.subtitleLanguages.isEmpty || $0.autoCaptionLanguage != nil }
                Toggle(L("subtitles"), isOn: $model.options.subtitles)
                if hasSubs == false {
                    Label(L("subs.none"), systemImage: "captions.bubble")
                        .font(.callout).foregroundStyle(.secondary)
                } else if model.options.subtitles {
                    if let info {
                        SubtitleLanguagePicker(info: info)
                    } else {
                        TextField(L("subLangs"), text: $model.options.subtitleLangs, prompt: Text(L("subLangs.prompt")))
                        Toggle(L("subs.auto"), isOn: $model.options.autoSubtitles)
                    }
                    Picker(L("subs.mode"), selection: $model.options.subtitleMode) {
                        ForEach(SubtitleMode.allCases) { Text($0.title).tag($0) }
                    }
                    Text(model.options.subtitleMode.note)
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Toggle(L("chapters"), isOn: $model.options.embedChapters)
            }
            Toggle(L("thumb"), isOn: $model.options.embedThumbnail)
            Toggle(L("meta"), isOn: $model.options.embedMetadata)
            Toggle(L("sponsor"), isOn: $model.options.sponsorBlock)
        }
    }
}

/// Language and the app's components (moved here from the toolbar).
private struct AppSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section(L("app.section")) {
            LanguagePicker()
            LabeledContent(L("tools")) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(L("tools.engine", model.tools.ytdlpVersion ?? "?"))
                    Text(L("tools.video", model.tools.ffmpegVersion ?? "?"))
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            HStack {
                Button(L("tools.update")) { Task { await model.updateYtDlp() } }
                Button(L("tools.recheck")) { Task { await model.refreshTools() } }
                Spacer()
                Button(L("tools.folder")) {
                    try? FileManager.default.createDirectory(at: ToolLocator.binDir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(ToolLocator.binDir)
                }
                .buttonStyle(.link)
            }
        }
    }
}

/// Picks one of the video's own subtitle languages (or its automatic captions).
private struct SubtitleLanguagePicker: View {
    @Environment(AppModel.self) private var model
    let info: VideoInfo

    var body: some View {
        @Bindable var model = model
        let manual = info.subtitleLanguages
        let auto = info.autoCaptionLanguage
        let current = model.options.autoSubtitles && !manual.contains(model.options.subtitleLangs)
            ? "auto:" + model.options.subtitleLangs : model.options.subtitleLangs
        let known = manual + (auto.map { ["auto:" + $0] } ?? [])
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
    }
}

private struct StorageSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            LabeledContent(L("saveTo")) {
                HStack(spacing: 8) {
                    Text(Fmt.abbreviatePath(model.options.outputPath))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Button(L("change")) { model.chooseOutputFolder() }
                }
            }
            Picker(L("cookies"), selection: $model.options.cookies) {
                ForEach(CookieBrowser.allCases) { Text($0.title).tag($0) }
            }
            Stepper(L("fragments", "\(model.options.fragments)"), value: $model.options.fragments, in: 1...16)
            Stepper(L("concurrent", "\(model.options.maxConcurrent)"), value: $model.options.maxConcurrent, in: 1...5)
        } header: {
            Text(L("storage"))
        } footer: {
            Text(L("cookies.foot"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
