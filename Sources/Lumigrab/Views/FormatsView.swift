import SwiftUI

struct FormatsView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: Filter = .all
    @State private var selection = Set<MediaFormat.ID>()
    @State private var sortOrder = [KeyPathComparator(\MediaFormat.sortRes, order: .reverse)]

    enum Filter: CaseIterable, Identifiable {
        case all, video, audio
        var id: Self { self }
        var title: String {
            switch self {
            case .all: L("filter.all")
            case .video: L("video")
            case .audio: L("audio")
            }
        }
    }

    var body: some View {
        if let info = model.currentInfo, !info.formats.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Text(L("tab.formatsN", "\(rows(info).count)")).font(.headline)
                    Spacer()
                    Picker("", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }

                if info.audioLanguages.count > 1 {
                    MultiLanguageBanner(info: info) { filter = .audio }
                }

                Table(rows(info), selection: $selection, sortOrder: $sortOrder) {
                    TableColumn("ID", value: \.id) { f in
                        Text(f.id).font(.body.monospaced())
                    }
                    .width(min: 44, ideal: 52)
                    TableColumn(L("col.type"), value: \.kindText) { f in
                        Label(f.kindText, systemImage: f.hasVideo ? (f.hasAudio ? "play.rectangle" : "film") : "waveform")
                    }
                    .width(min: 76, ideal: 84)
                    TableColumn(L("col.res"), value: \.sortRes) { f in
                        Text(f.resolutionText).monospacedDigit()
                    }
                    .width(min: 70, ideal: 84)
                    TableColumn("FPS", value: \.sortFPS) { f in
                        Text(f.fpsText).monospacedDigit()
                    }
                    .width(min: 30, ideal: 38)
                    TableColumn(L("col.range"), value: \.hdrText) { f in
                        if f.isHDR {
                            HDRBadge(text: "HDR").help(f.dynamicRange.map(MediaNames.dynamicRange) ?? "HDR")
                        } else {
                            Text(f.hdrText).foregroundStyle(.secondary)
                        }
                    }
                    .width(min: 48, ideal: 56)
                    TableColumn(L("codec"), value: \.codecText)
                        .width(min: 76, ideal: 90)
                    TableColumn(L("col.bitrate"), value: \.sortBitrate) { f in
                        Text(f.bitrateText).monospacedDigit()
                    }
                    .width(min: 66, ideal: 80)
                    TableColumn(L("col.size"), value: \.sortSize) { f in
                        Text(f.sizeText).monospacedDigit()
                    }
                    .width(min: 56, ideal: 66)
                    TableColumn(L("col.lang"), value: \.langText) { f in
                        Text(f.langText)
                            .fontWeight(f.isOriginalAudio ? .semibold : .regular)
                            .foregroundStyle(f.hasAudio && !f.hasVideo ? .primary : .tertiary)
                    }
                    .width(min: 70, ideal: 110)
                    TableColumn(L("col.notes"), value: \.noteText)
                }
                .contextMenu(forSelectionType: MediaFormat.ID.self) { ids in
                    if let id = ids.first, let f = info.formats.first(where: { $0.id == id }) {
                        if f.hasVideo && !f.hasAudio {
                            Button(L("ctx.vba")) { model.startDownload(formatOverride: "\(f.id)+ba") }
                        }
                        Button(L("ctx.only")) { model.startDownload(formatOverride: f.id) }
                        Divider()
                        Button(L("ctx.copy")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(f.id, forType: .string)
                        }
                    }
                } primaryAction: { ids in
                    let spec = Self.spec(for: ids, in: info.formats)
                    if !spec.isEmpty { model.startDownload(formatOverride: spec) }
                }
                .onChange(of: selection) { _, ids in
                    let spec = Self.spec(for: ids, in: info.formats)
                    guard !spec.isEmpty else { return }
                    model.manualSpec = spec
                    if model.options.mode != .manual { model.options.mode = .manual }
                }

                .scrollContentBackground(.hidden)
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.5))
                .frame(minHeight: 190, maxHeight: .infinity)

                // How to pick, until something is picked; then what it is.
                HStack(spacing: 10) {
                    if model.options.mode != .manual || model.manualSpec.isEmpty {
                        HowToPick()
                    } else {
                        Label(L("selected", Self.describe(model.manualSpec, in: info.formats)), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Theme.good)
                            .font(.callout.weight(.medium))
                            .help(model.manualSpec)
                    }
                    Spacer()
                    if !selection.isEmpty {
                        Button(L("clearSel")) {
                            selection.removeAll()
                            model.manualSpec = ""
                        }
                        .buttonStyle(SoftButtonStyle())
                    }
                }
                .frame(minHeight: 28)
            }
            .onAppear {
                // Coming back to the table: what was picked is still picked.
                let picked = Set(model.manualSpec.split(separator: "+").map(String.init))
                selection = Set(info.formats.map(\.id)).intersection(picked)
            }
            .onChange(of: model.analyzedURL) { _, _ in selection.removeAll() }
        } else {
            ContentUnavailableView {
                Label(L("fmt.emptyTitle"), systemImage: "tablecells")
            } description: {
                Text(model.currentInfo?.isPlaylist == true ? L("fmt.emptyPlaylist") : L("fmt.emptyHint"))
            }
        }
    }

    private func rows(_ info: VideoInfo) -> [MediaFormat] {
        let list: [MediaFormat]
        switch filter {
        case .all: list = info.formats
        case .video: list = info.formats.filter(\.hasVideo)
        case .audio: list = info.formats.filter { $0.hasAudio && !$0.hasVideo }
        }
        return list.sorted(using: sortOrder)
    }

    /// "137+251" → "1080p H.264 + Opus · Ruşça".
    static func describe(_ spec: String, in formats: [MediaFormat]) -> String {
        let parts = spec.split(separator: "+").map(String.init).map { id -> String in
            if id == "ba" { return L("fmt.bestAudio") }
            guard let f = formats.first(where: { $0.id == id }) else { return id }
            if f.hasVideo {
                return [f.resLabel, f.videoCodecName].compactMap { $0 }.joined(separator: " ")
            }
            let lang = f.language.flatMap { MediaNames.language($0) }
            return [f.audioCodecName ?? L("audio"), lang].compactMap { $0 }.joined(separator: " · ")
        }
        return parts.joined(separator: " + ")
    }

    /// Turns a table selection into a format expression.
    static func spec(for ids: Set<String>, in formats: [MediaFormat]) -> String {
        let sel = formats.filter { ids.contains($0.id) }
        let video = sel.filter(\.hasVideo).max { ($0.sortRes, $0.sortBitrate) < ($1.sortRes, $1.sortBitrate) }
        let audio = sel.filter { $0.hasAudio && !$0.hasVideo }.max { $0.sortBitrate < $1.sortBitrate }
        switch (video, audio) {
        case let (v?, a?): return v.hasAudio ? v.id : "\(v.id)+\(a.id)"
        case let (v?, nil): return v.hasAudio ? v.id : "\(v.id)+ba"
        case let (nil, a?): return a.id
        default: return ""
        }
    }
}

/// Step-by-step: how to pick a video and an audio row.
struct HowToPick: View {
    var body: some View {
        FlowLayout(spacing: 6) {
            step("1", L("how.1"), "film")
            Image(systemName: "chevron.right").foregroundStyle(.tertiary).font(.caption).frame(height: 18)
            step("2", L("how.2"), "command")
            Image(systemName: "chevron.right").foregroundStyle(.tertiary).font(.caption).frame(height: 18)
            step("3", L("how.3"), "arrow.down.circle")
        }
        .help(L("how.note"))
    }

    private func step(_ n: String, _ text: String, _ icon: String) -> some View {
        HStack(spacing: 6) {
            Text(n)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Color(hex: 0x7434E0), in: Circle())
            Image(systemName: icon).foregroundStyle(.secondary)
            Text(text)
        }
        .font(.callout)
        .fixedSize()
    }
}

/// Shown when the video has several audio languages (dubbed tracks).
struct MultiLanguageBanner: View {
    let info: VideoInfo
    let showAudio: () -> Void

    var body: some View {
        let original = info.audioTracks.first(where: \.isOriginal)?.language
        let names = info.audioLanguages.map { code -> String in
            let n = MediaNames.language(code) ?? code
            return code == original ? "\(n) (\(L("aud.original")))" : n
        }
        HStack(spacing: 10) {
            Image(systemName: "globe").foregroundStyle(Theme.accent)
            Text(L("ml.title", "\(info.audioLanguages.count)")).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
            Text(names.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            Button(L("ml.showAudio"), action: showAudio).buttonStyle(SoftButtonStyle()).fixedSize()
        }
        .font(.callout)
        .padding(.leading, 12)
        .padding([.trailing, .vertical], 6)
        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .help(names.joined(separator: ", ") + "\n\n" + L("ml.how"))
    }
}

extension MediaFormat {
    /// The site marks the video's own language as "original".
    var isOriginalAudio: Bool { hasAudio && (note ?? "").lowercased().contains("original") }

    var langText: String {
        guard hasAudio, let name = language.flatMap({ MediaNames.language($0) }) else { return "—" }
        return isOriginalAudio ? "\(name) (\(L("aud.original")))" : name
    }

    var sortRes: Int { (res ?? 0) * 1000 + Int(fps ?? 0) }
    var sortFPS: Double { fps ?? 0 }
    var sortBitrate: Double { tbr ?? vbr ?? abr ?? 0 }
    var sortSize: Int64 { size ?? 0 }
}
