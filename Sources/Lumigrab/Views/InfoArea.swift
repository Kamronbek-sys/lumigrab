import SwiftUI

struct InfoArea: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.isAnalyzing {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text(L("analyzing")).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
                .padding(14)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if let err = model.analyzeError {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.title2).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("analyze.failed")).font(.headline)
                        Text(err).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(L("retry")) { model.analyze() }.controlSize(.small)
                    }
                    Spacer()
                }
                .padding(14)
                .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if let info = model.currentInfo {
                InfoCard(info: info)
            } else {
                EmptyHero()
            }
        }
    }
}

struct EmptyHero: View {
    var body: some View {
        HStack(spacing: 18) {
            // The real app icon, in whatever style (Default / Dark / Clear / Tinted) the Mac uses.
            Image(nsImage: AppIcon.shared.image)
                .resizable()
                .interpolation(.high)
                .frame(width: 84, height: 84)
            VStack(alignment: .leading, spacing: 8) {
                Text(L("empty.title")).font(.title3.weight(.semibold))
                Text(L("empty.text"))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 6) {
                    Pill(text: "8K · 4K · 1080p", systemImage: "rectangle.on.rectangle", color: .blue)
                    HDRBadge(text: "HDR", size: 11)
                    Pill(text: "AV1 · VP9 · H.264", systemImage: "cpu", color: .purple)
                    Pill(text: "MP3 · FLAC · WAV · M4A", systemImage: "music.note", color: .pink)
                    Pill(text: L("pill.playlists"), systemImage: "list.and.film", color: .teal)
                    Pill(text: L("subtitles"), systemImage: "captions.bubble", color: .orange)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Whether the video has subtitles: by people (with the number of languages), automatic only, or none.
struct SubtitleChip: View {
    let info: VideoInfo
    var body: some View {
        if !info.subtitleLanguages.isEmpty {
            Pill(text: L("pill.subs", "\(info.subtitleLanguages.count)"), systemImage: "captions.bubble.fill", color: .orange)
                .help(info.subtitleLanguages.compactMap { MediaNames.language($0) }.joined(separator: ", ")
                      + (info.autoCaptionLanguage.map { "\n" + L("subs.autoLang", MediaNames.language($0) ?? $0) } ?? ""))
        } else if let a = info.autoCaptionLanguage {
            Pill(text: L("pill.autoSubs"), systemImage: "captions.bubble", color: .orange)
                .help(L("subs.autoLang", MediaNames.language(a) ?? a))
        } else {
            Pill(text: L("pill.noSubs"), systemImage: "captions.bubble", color: .secondary)
        }
    }
}

/// The source's audio as chips, one per channel layout: "Stereo · Opus · AAC", "Mono · AAC", "5.1 · E-AC-3".
struct AudioChips: View {
    let info: VideoInfo

    var body: some View {
        let tracks = info.audioTracks
        if !info.isPlaylist && !tracks.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(SourceAudioTrack.channelGroups(tracks), id: \.title) { g in
                    Pill(text: g.title, systemImage: "waveform", color: .pink).help(g.details)
                }
                if tracks.contains(where: \.atmos) {
                    Pill(text: "Dolby Atmos", systemImage: "dot.radiowaves.left.and.right", color: .indigo)
                }
                if info.audioLanguages.count > 1 {
                    Pill(text: L("pill.langs", "\(info.audioLanguages.count)"), systemImage: "globe", color: .teal)
                        .help(info.audioLanguages.compactMap { MediaNames.language($0) }.joined(separator: ", "))
                }
            }
        }
    }
}

struct InfoCard: View {
    let info: VideoInfo
    @State private var showEntries = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                Thumbnail(url: info.thumbnail, cornerRadius: 10, maxPixel: 520)
                    .frame(width: 208, height: 117)
                    .overlay(alignment: .bottomTrailing) {
                        if let d = Fmt.duration(info.duration) {
                            Text(d)
                                .font(.caption2.monospacedDigit().weight(.bold))
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(.white)
                                .padding(6)
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if info.hasHDR { HDRBadge().padding(6) }
                    }

                VStack(alignment: .leading, spacing: 6) {
                    Text(info.title)
                        .font(.title3.weight(.semibold))
                        .lineLimit(2)
                        .textSelection(.enabled)
                    HStack(spacing: 12) {
                        if let u = info.uploader { Label(u, systemImage: "person.crop.circle") }
                        if let v = info.viewCount { Label(L("views", Fmt.count(v)), systemImage: "eye") }
                        if let d = Fmt.uploadDate(info.uploadDate) { Label(d, systemImage: "calendar") }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                    FlowLayout(spacing: 6) {
                        if info.isPlaylist {
                            Pill(text: L("pill.playlist", "\(info.playlistCount ?? info.entries.count)"), systemImage: "list.and.film", color: .teal)
                        }
                        if let r = info.maxRes {
                            Pill(text: L("pill.upTo", Fmt.resName(r)), systemImage: "rectangle.on.rectangle", color: .blue)
                        }
                        if let f = info.maxFPS, f > 30 {
                            Pill(text: "\(Int(f.rounded())) fps", systemImage: "speedometer", color: .green)
                        }
                        if info.hasHDR {
                            HDRBadge(text: "HDR", size: 11)
                                .help(info.hdrTypes.joined(separator: ", ") + (info.maxHDRRes.map { " · " + L("hdr.upTo", "\($0)") } ?? ""))
                        }
                        if !info.isPlaylist && !info.formats.isEmpty {
                            SubtitleChip(info: info)
                        }
                        if !info.videoCodecs.isEmpty {
                            Pill(text: info.videoCodecs.joined(separator: " · "), systemImage: "film", color: .purple)
                        }
                        if !info.formats.isEmpty {
                            Pill(text: L("pill.formats", "\(info.formats.count)"), systemImage: "square.stack.3d.up", color: .secondary)
                        }
                    }
                    AudioChips(info: info)
                }
                Spacer(minLength: 0)
            }

            if info.isPlaylist && !info.entries.isEmpty {
                DisclosureGroup(isExpanded: $showEntries) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(info.entries.prefix(500).enumerated()), id: \.offset) { i, e in
                                HStack {
                                    Text("\(i + 1).").monospacedDigit().foregroundStyle(.tertiary).frame(width: 34, alignment: .trailing)
                                    Text(e.title).lineLimit(1)
                                    Spacer()
                                    if let d = Fmt.duration(e.duration) { Text(d).monospacedDigit().foregroundStyle(.secondary) }
                                }
                                .font(.callout)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(maxHeight: 160)
                } label: {
                    Text(L("playlist.list")).font(.callout.weight(.medium))
                }
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
    }
}
