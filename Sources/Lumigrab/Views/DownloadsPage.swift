import SwiftUI

/// Everything that is being downloaded, waits, or is done.
struct DownloadsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.panelIsOver) private var over

    var body: some View {
        let dm = model.downloads
        let open = dm.open, closed = dm.closed
        let loading = open.filter { $0.status == .downloading && !$0.speed.isEmpty }
        VStack(spacing: 0) {
            PageHead(title: L("downloads"), about: dm.activeCount > 0 ? L("side.running", "\(dm.activeCount)") + (loading.isEmpty ? "" : ", " + Fmt.bytes(loading.reduce(0) { $0 + $1.rate }) + "/s") : open.isEmpty ? nil : L("q.waiting", "\(open.count)")) {
                HStack(spacing: 8) {
                    if dm.hasPausable {
                        Button { dm.pauseAll() } label: { Label(L("pauseAll"), systemImage: "pause.fill") }.buttonStyle(SoftButtonStyle())
                    } else if dm.hasPaused {
                        Button { dm.resumeAll() } label: { Label(L("resumeAll"), systemImage: "play.fill") }.buttonStyle(SoftButtonStyle())
                    }
                    if over {
                        Button { model.panelOpen = true } label: { Image(systemName: "slider.horizontal.3") }.buttonStyle(SoftButtonStyle(circle: true))
                            .help(L("order.title")).accessibilityLabel(L("order.title"))
                    }
                }
            }
            .padding(.top, 20)
            if !NetworkMonitor.shared.isOnline {
                Note("wifi.slash", Theme.warn, L("net.offline"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .background(Theme.warnBack, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.horizontal, 28).padding(.bottom, 10)
            }
            if dm.tasks.isEmpty {
                ContentUnavailableView {
                    Label(L("q.emptyTitle"), systemImage: "arrow.down.circle")
                } description: {
                    Text(L("q.emptyText"))
                } actions: {
                    Button(L("q.emptyGo")) { model.go(.home) }.buttonStyle(PrimaryButtonStyle(height: 34))
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(open) { DownloadRow(task: $0) }
                        if !closed.isEmpty {
                            HStack {
                                Text(L("q.finished")).font(.headline)
                                Spacer()
                                Button(L("clear")) { dm.clearFinished() }.buttonStyle(LinkButtonStyle()).help(L("clear.help"))
                            }
                            .padding(.top, open.isEmpty ? 0 : 20)
                            .padding(.bottom, 2)
                            ForEach(closed) { DownloadRow(task: $0) }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 24)
                }
            }
        }
    }
}

struct DownloadRow: View {
    @Environment(AppModel.self) private var model
    let task: DownloadTask
    @State private var showLog = false
    @State private var showMedia = false
    @State private var width: CGFloat = 800

    var body: some View {
        let closed = task.status == .done || task.status == .cancelled
        let small = width < 560 || closed
        HStack(alignment: .center, spacing: 14) {
            Thumbnail(url: task.thumbnail, cornerRadius: 8, maxPixel: 300)
                .frame(width: small ? 87 : 122, height: small ? 49 : 69)
                .overlay(alignment: .bottomTrailing) {
                    if task.options.mode == .audioOnly {
                        Image(systemName: "music.note").font(.caption2.bold()).foregroundStyle(.white)
                            .padding(3).background(.black.opacity(0.6), in: Circle()).padding(3)
                    }
                }
            VStack(alignment: .leading, spacing: 5) {
                Text(task.title).fontWeight(.semibold).lineLimit(1).help(task.title)
                state
                // Whatever has become of it, the video itself is one click away.
                if task.source == nil { LinkLine(link: task.url).padding(.vertical, -2) }
                if let n = task.note, task.status != .failed {
                    Label(n, systemImage: "info.circle").font(.caption).foregroundStyle(Theme.dim).lineLimit(2)
                }
                if let w = task.warning {
                    Label(w, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Theme.warn).lineLimit(4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) { buttons; more }
        }
        .padding(.vertical, small ? 9 : 13)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
        .contentShape(Rectangle())
        .modifier(DragsOut(file: task.status == .done ? task.outputFiles.first : nil))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contextMenu { actions }
        .sheet(isPresented: $showLog) { LogSheet(task: task) }
        .sheet(isPresented: $showMedia) { MediaSheet(task: task) }
    }

    /// For which device, and how large; what exactly is asked for is in the tooltip.
    private var what: String {
        let name = task.destination?.forTitle ?? task.summary
        return [name, task.playlistText.nonEmpty, task.sizeText.nonEmpty].compactMap { $0 }.joined(separator: ", ")
    }

    @ViewBuilder private var state: some View {
        switch task.status {
        case .downloading, .processing, .converting:
            if task.indeterminate { ProgressView().progressViewStyle(.linear).tint(Theme.brand).frame(height: 10) } else { LoadBar(value: task.progress, height: 10) }
            let left = task.eta.isEmpty ? "" : L("left", task.eta)
            ViewThatFits(in: .horizontal) {
                line(percent, what, [task.speed, left].filter { !$0.isEmpty }.joined(separator: ", ").nonEmpty ?? task.stage, Theme.dim)
                line(percent, what, left.nonEmpty ?? task.speed.nonEmpty ?? task.stage, Theme.dim)
            }
            if task.isPlaylist, !task.currentItem.isEmpty { Text(task.currentItem).font(.caption).foregroundStyle(Theme.dim).lineLimit(1) }
        case .queued:
            LoadBar(value: task.progress, running: false, height: 10)
            line(percent, what, model.downloads.nightOnly && !task.startsNow ? L("night.waits") : L("queued"), Theme.dim)
        case .paused:
            LoadBar(value: task.progress, running: false, height: 10)
            line(percent, what, L("paused"), Theme.dim)
        case .waiting:
            LoadBar(value: task.progress, running: false, height: 10)
            HStack(spacing: 6) {
                Label(task.stage, systemImage: NetworkMonitor.shared.isOnline ? "arrow.triangle.2.circlepath" : "wifi.slash").lineLimit(1)
                if let at = task.retryAt, at > Date() { Text(timerInterval: Date()...at, countsDown: true).monospacedDigit() }
            }
            .font(.callout).foregroundStyle(Theme.warn)
            .help(L("q.waitHint"))
        case .failed:
            // First what happened and what to do; the engine's own words are smaller, below.
            let parts = (task.errorMessage ?? L("error")).components(separatedBy: "\n\n")
            Text(parts[0]).font(.callout.weight(.medium)).foregroundStyle(YTDLP.wantsCookies(task.errorMessage ?? "") ? Theme.warn : Theme.bad).lineLimit(4).textSelection(.enabled)
            if parts.count > 1 {
                Text(parts.dropFirst().joined(separator: " ")).font(.caption).foregroundStyle(Theme.dim).lineLimit(1)
                    .help(parts.dropFirst().joined(separator: "\n"))
            }
        case .done:
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good)
                // A finished file says what it really is, not what was asked for.
                let about = [task.media.first?.summary ?? task.summary, task.sizeText.nonEmpty].compactMap { $0 }.joined(separator: ", ")
                Text(about).foregroundStyle(Theme.dim).lineLimit(1).help(about)
                if let h = task.hdrVerified { HDRBadge(text: "HDR ✓", size: 9).help(L("hdr.verified") + " — " + h) }
            }
            .font(.callout)
        case .cancelled:
            Text([L("cancelled"), task.summary].joined(separator: ", ")).font(.callout).foregroundStyle(Theme.dim).lineLimit(1)
        }
    }

    private var percent: String? { (task.indeterminate && task.isActive) || (task.status == .queued && task.progress == 0) ? nil : "\(Int(task.progress * 100))%" }

    private func line(_ percent: String?, _ left: String, _ right: String, _ color: Color) -> some View {
        HStack(spacing: 10) {
            (Text(percent.map { $0 + ", " } ?? "").fontWeight(.semibold).foregroundStyle(Theme.accent) + Text(left)).lineLimit(1).help(task.summary + "\n" + task.stage)
            Spacer(minLength: 4)
            Text(right).foregroundStyle(color).lineLimit(1).layoutPriority(1)
        }
        .font(.callout).monospacedDigit().foregroundStyle(Theme.dim)
    }

    /// The buttons that make sense right now.
    @ViewBuilder private var buttons: some View {
        let dm = model.downloads
        switch task.status {
        case .queued:
            if dm.tasks.last(where: { $0.status == .queued })?.id != task.id { sign("chevron.up", L("dl.first")) { dm.moveToFront(task) } }
            sign("play.fill", L("dl.now")) { dm.startNow(task) }
            sign("xmark", L("stop")) { dm.cancel(task) }
        case .downloading, .processing, .converting:
            if task.canPause { sign("pause.fill", L("pause")) { dm.pause(task) } }
            sign("xmark", L("stop")) { dm.cancel(task) }
        case .paused:
            sign("play.fill", L("resume")) { dm.resume(task) }
            sign("xmark", L("stop")) { dm.cancel(task) }
        case .waiting:
            sign("arrow.clockwise", L("retryNow")) { dm.resume(task) }
            sign("xmark", L("stop")) { dm.cancel(task) }
        case .failed:
            if YTDLP.wantsCookies(task.errorMessage ?? "") {
                Button(L("acc.short")) { model.showSignIn = true }.buttonStyle(PrimaryButtonStyle(height: 30)).fixedSize().padding(.trailing, 4).help(L("acc.signIn"))
            }
            sign("arrow.clockwise", L("retry")) { dm.retry(task) }
        case .done:
            if let f = task.outputFiles.first {
                sign("play.fill", L("open")) { model.play(f) }
                sign("folder", L("showFinder")) { NSWorkspace.shared.activateFileViewerSelecting(task.outputFiles) }
            } else {
                sign("arrow.clockwise", L("dlAgain")) { dm.retry(task) }
            }
        case .cancelled:
            sign("arrow.clockwise", L("retry")) { dm.retry(task) }
        }
    }

    private func sign(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }

    /// Everything that can be done with it: under the right mouse button and behind the “…”.
    @ViewBuilder private var actions: some View {
        let dm = model.downloads
        if let f = task.outputFiles.first {
            Button(L("open")) { model.play(f) }
            if let saved = SavedFile(path: f.path, key: nil) { PlayOther(file: saved) }
            Button(L("showFinder")) { NSWorkspace.shared.activateFileViewerSelecting(task.outputFiles) }
            if !task.media.isEmpty { Button(L("mi.title")) { showMedia = true } }
            Divider()
        }
        if task.isFinished {
            Button(L("dlAgain")) { dm.retry(task) }
        } else {
            if task.status == .queued {
                Button(L("dl.first")) { dm.moveToFront(task) }
                Button(L("dl.now")) { dm.startNow(task) }
            } else if task.status == .paused {
                Button(L("resume")) { dm.resume(task) }
            } else if task.status == .waiting {
                Button(L("retryNow")) { dm.resume(task) }
            }
            if task.status != .paused && task.canPause { Button(L("pause")) { dm.pause(task) } }
            Button(L("stop")) { dm.cancel(task) }
        }
        if task.source == nil {
            LinkMenu(link: task.url)
        }
        Button(L("viewLog")) { showLog = true }
        Divider()
        Button(L("remove"), role: .destructive) { dm.remove(task) }
    }

    private var more: some View {
        Menu { actions } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32).contentShape(Rectangle()) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .foregroundStyle(Theme.dim)
            .help(L("dl.more")).accessibilityLabel(L("dl.more"))
    }
}
