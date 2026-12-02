import SwiftUI

struct QueueView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let dm = model.downloads
        VStack(spacing: 0) {
            HStack {
                Text(L("downloads")).font(.headline)
                if dm.activeCount > 0 {
                    Text(L("active", "\(dm.activeCount)"))
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
                Spacer()
                if dm.hasPausable {
                    Button { dm.pauseAll() } label: { Label(L("pauseAll"), systemImage: "pause.fill") }
                        .controlSize(.small)
                } else if dm.hasPaused {
                    Button { dm.resumeAll() } label: { Label(L("resumeAll"), systemImage: "play.fill") }
                        .controlSize(.small)
                }
                Button(L("clear")) { dm.clearFinished() }
                    .controlSize(.small)
                    .disabled(!dm.hasFinished)
                    .help(L("clear.help"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            if !NetworkMonitor.shared.isOnline {
                Label(L("net.offline"), systemImage: "wifi.slash")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .background(Color.orange.opacity(0.1))
            }
            Divider()
            if dm.tasks.isEmpty {
                ContentUnavailableView {
                    Label(L("q.emptyTitle"), systemImage: "arrow.down.circle")
                } description: {
                    Text(L("q.emptyText"))
                }
                .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(dm.tasks) { t in
                        DownloadRow(task: t)
                            .listRowSeparator(.visible)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct DownloadRow: View {
    @Environment(AppModel.self) private var model
    let task: DownloadTask
    @State private var showLog = false
    @State private var showMedia = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Thumbnail(url: task.thumbnail, cornerRadius: 6, maxPixel: 200)
                .frame(width: 80, height: 45)
                .overlay(alignment: .bottomTrailing) {
                    if task.options.mode == .audioOnly {
                        Image(systemName: "music.note")
                            .font(.caption2.bold()).foregroundStyle(.white)
                            .padding(3).background(.black.opacity(0.6), in: Circle()).padding(3)
                    }
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                Text(task.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                switch task.status {
                case .queued:
                    Label(L("queued"), systemImage: "clock").font(.caption).foregroundStyle(.secondary)
                case .downloading, .processing, .converting:
                    if task.indeterminate {
                        ProgressView().progressViewStyle(.linear)
                    } else {
                        ProgressView(value: task.progress).progressViewStyle(.linear)
                            .tint(task.status == .converting ? .purple : .accentColor)
                    }
                    HStack(spacing: 6) {
                        Text(task.stage).lineLimit(1)
                        Spacer(minLength: 4)
                        if !task.indeterminate { Text("\(Int(task.progress * 100))%").monospacedDigit() }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    let stats = [task.playlistText.isEmpty ? nil : "📋 \(task.playlistText)",
                                 task.sizeText.nonEmpty, task.speed.nonEmpty,
                                 task.eta.isEmpty ? nil : L("left", task.eta)].compactMap { $0 }
                    if !stats.isEmpty {
                        Text(stats.joined(separator: " · "))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    if task.isPlaylist, !task.currentItem.isEmpty {
                        Text(task.currentItem).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                    }
                case .done:
                    HStack(spacing: 6) {
                        Label(L("done") + (task.sizeText.isEmpty ? "" : " · \(task.sizeText)"), systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                        if let h = task.hdrVerified {
                            HDRBadge(text: "HDR ✓", size: 9).help(L("hdr.verified") + " — " + h)
                        }
                    }
                    if let m = task.media.first {
                        Text(m.summary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(m.fileName)
                    }
                case .failed:
                    Label {
                        Text(task.errorMessage ?? L("error")).lineLimit(4).textSelection(.enabled)
                    } icon: {
                        Image(systemName: "xmark.octagon.fill")
                    }
                    .font(.caption)
                    .foregroundStyle(.red)
                case .paused:
                    if task.progress > 0 {
                        ProgressView(value: task.progress).progressViewStyle(.linear).tint(.gray)
                    }
                    HStack(spacing: 6) {
                        Label(L("paused"), systemImage: "pause.circle")
                        Spacer(minLength: 4)
                        if task.progress > 0 { Text("\(Int(task.progress * 100))%").monospacedDigit() }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    let stats = [task.playlistText.isEmpty ? nil : "📋 \(task.playlistText)",
                                 task.sizeText.nonEmpty].compactMap { $0 }
                    if !stats.isEmpty {
                        Text(stats.joined(separator: " · "))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                case .waiting:
                    if task.progress > 0 {
                        ProgressView(value: task.progress).progressViewStyle(.linear).tint(.orange)
                    }
                    HStack(spacing: 6) {
                        Label(task.stage, systemImage: NetworkMonitor.shared.isOnline ? "arrow.triangle.2.circlepath" : "wifi.slash")
                            .lineLimit(1)
                        if let at = task.retryAt, at > Date() {
                            Text(timerInterval: Date()...at, countsDown: true).monospacedDigit()
                        }
                        Spacer(minLength: 4)
                        if task.progress > 0 { Text("\(Int(task.progress * 100))%").monospacedDigit() }
                    }
                    .font(.caption)
                    .foregroundStyle(.orange)
                    Text(L("q.waitHint"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                case .cancelled:
                    Label(L("cancelled"), systemImage: "stop.circle").font(.caption).foregroundStyle(.secondary)
                }

                if let n = task.note, task.status != .failed {
                    Label(n, systemImage: "info.circle")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if let w = task.warning {
                    Label(w, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(3)
                }
            }

            Spacer(minLength: 0)

            VStack(spacing: 6) {
                if task.isFinished {
                    if task.status == .done, let f = task.outputFiles.first {
                        iconButton("play.circle", L("open")) { NSWorkspace.shared.open(f) }
                        iconButton("magnifyingglass.circle", L("showFinder")) {
                            NSWorkspace.shared.activateFileViewerSelecting(task.outputFiles)
                        }
                        if !task.media.isEmpty {
                            iconButton("info.circle", L("mi.title")) { showMedia = true }
                        }
                    } else {
                        iconButton("arrow.clockwise.circle", L("retry")) { model.downloads.retry(task) }
                    }
                } else {
                    if task.status == .paused {
                        iconButton("play.circle.fill", L("resume")) { model.downloads.resume(task) }
                    } else if task.status == .waiting {
                        iconButton("arrow.clockwise.circle", L("retryNow")) { model.downloads.resume(task) }
                    }
                    if task.status != .paused && task.canPause {
                        iconButton("pause.circle", L("pause")) { model.downloads.pause(task) }
                    }
                    iconButton("xmark.circle", L("stop")) { model.downloads.cancel(task) }
                }
            }
        }
        .padding(.vertical, 6)
        .contextMenu {
            if let f = task.outputFiles.first {
                Button(L("open")) { NSWorkspace.shared.open(f) }
                Button(L("showFinder")) { NSWorkspace.shared.activateFileViewerSelecting(task.outputFiles) }
                if !task.media.isEmpty { Button(L("mi.title")) { showMedia = true } }
                Divider()
            }
            if task.isFinished {
                Button(L("dlAgain")) { model.downloads.retry(task) }
            } else {
                if task.status == .paused {
                    Button(L("resume")) { model.downloads.resume(task) }
                } else if task.status == .waiting {
                    Button(L("retryNow")) { model.downloads.resume(task) }
                }
                if task.status != .paused && task.canPause {
                    Button(L("pause")) { model.downloads.pause(task) }
                }
                Button(L("stop")) { model.downloads.cancel(task) }
            }
            Button(L("copyLink")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(task.url, forType: .string)
            }
            Button(L("viewLog")) { showLog = true }
            Divider()
            Button(L("remove"), role: .destructive) { model.downloads.remove(task) }
        }
        .sheet(isPresented: $showLog) { LogSheet(task: task) }
        .sheet(isPresented: $showMedia) { MediaSheet(task: task) }
    }

    private func iconButton(_ icon: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title2)
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}

/// What each finished file really contains: quality, codecs, HDR metadata and every audio track.
struct MediaSheet: View {
    let task: DownloadTask
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("mi.title")).font(.headline)
            Text(task.title).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(task.media, id: \.path) { m in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: m.video == nil ? "waveform" : "film")
                                Text(m.fileName).font(.callout.weight(.semibold)).lineLimit(2).textSelection(.enabled)
                                if let h = m.video?.hdr { HDRBadge(text: h, size: 9) }
                            }
                            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                                ForEach(Array(m.detailLines.enumerated()), id: \.offset) { _, row in
                                    GridRow {
                                        Text(row.0).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                                        Text(row.1).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .font(.callout)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            HStack {
                Spacer()
                Button(L("close")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620, height: 520)
    }
}

struct LogSheet: View {
    let task: DownloadTask
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("log.title", task.title)).font(.headline).lineLimit(1)
            ScrollView {
                Text(task.log.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Button(L("copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(task.log.joined(separator: "\n"), forType: .string)
                }
                Spacer()
                Button(L("close")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 720, height: 480)
    }
}
