import SwiftUI

/// Who a video is by: every channel on a line of its own. A click tells more about them.
struct MakerNames: View {
    @Environment(AppModel.self) private var model
    let video: FoundVideo
    /// Stands behind the last name: the date, the length.
    var more: String?
    @State private var open = false
    @State private var over = false

    /// At most two lines, so that every picture of a grid has the same room below it.
    static func lines(_ who: Makers.Names) -> [String] {
        let all = who.channels.map(\.name), rest = all.count + who.more
        return rest <= 2 && who.more == 0 ? all : [all.first, L("mk.more", "\(rest - 1)")].compactMap { $0 }
    }

    var body: some View {
        let who = Makers.shared.of(video), lines = Self.lines(who)
        if lines.isEmpty {
            if let more { Text(more).lineLimit(1) }
        } else if YTDLP.youtubeID(video.link) != nil || who.channels.contains(where: { YouTubeAccount.isYouTube($0.link) }) {
            Button { open = true } label: { words(lines).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .onHover { over = $0 }
                .help(L("mk.help"))
                .accessibilityLabel(lines.joined(separator: ", "))
                .accessibilityHint(L("mk.help"))
                .popover(isPresented: $open, arrowEdge: .bottom) { MakerCard(video: video) { open = false } }
        } else {
            words(lines)
        }
    }

    private func words(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(lines.enumerated()), id: \.offset) { n, name in
                let last = n == lines.count - 1
                (Text(name).underline(over) + Text(last ? more.map { ", " + $0 } ?? "" : "")).lineLimit(1)
            }
        }
    }
}

/// The channels of a video, one below the other: picture, name, how many subscribers, and what can be done.
struct MakerCard: View {
    @Environment(AppModel.self) private var model
    let video: FoundVideo
    let close: () -> Void

    var body: some View {
        let all = Makers.shared, who = all.of(video), busy = all.busy.contains(video.key)
        Group {
            if who.channels.count > 4 { ScrollView { list(who, busy) }.frame(height: 460) } else { list(who, busy) }
        }
        .frame(width: 312)
        .foregroundStyle(Theme.ink)
        .task(id: video.key) { await all.look(video) }
    }

    private func list(_ who: Makers.Names, _ busy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(who.channels.enumerated()), id: \.offset) { n, c in
                if n > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                person(c, busy)
            }
            if who.more > 0 {
                HStack(spacing: 8) {
                    if busy { ProgressView().controlSize(.small) }
                    Text(L("mk.more", "\(who.more)")).font(.callout).foregroundStyle(Theme.dim)
                }
            }
            if Makers.shared.failed.contains(video.key) { Note("wifi.exclamationmark", Theme.warn, L("mk.failed")) }
        }
        .padding(16)
    }

    private func person(_ c: Channel, _ busy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 12) {
                Portrait(channel: c, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).font(.system(size: 15, weight: .semibold)).lineLimit(2).textSelection(.enabled)
                    if let n = c.followers { Text(L("ch.followers", Fmt.count(n))).font(.callout).foregroundStyle(Theme.dim).lineLimit(1) }
                    else if busy { ProgressView().controlSize(.mini) }
                    if model.subscriptions.contains(c.link) { Text(L("yt.subscribed")).font(.callout).foregroundStyle(Theme.good).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                if model.channels[c.link] != nil {
                    Label(L("ch.following"), systemImage: "checkmark").font(.callout.weight(.medium)).foregroundStyle(Theme.good).lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 28)
                } else {
                    Button(L("ch.follow")) { model.follow(c) }.buttonStyle(SoftButtonStyle(lit: true, wide: true)).help(L("ch.followHelp")).disabled(c.link.isEmpty)
                }
                // Without its address the channel is looked for by its name.
                Button(L("mk.go")) { close(); if c.link.isEmpty { model.open(c.name) } else { model.enter(c) } }
                    .buttonStyle(SoftButtonStyle(wide: true)).disabled(c.link.isEmpty && busy)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(c.name)
    }
}

/// Where something came from. The address itself opens the video here; the signs behind it open it on its site, or copy it.
struct LinkLine: View {
    @Environment(AppModel.self) private var model
    let link: String
    @State private var over = false

    var body: some View {
        if let short = Fmt.link(link) {
            HStack(spacing: 0) {
                Button { model.openHere(link) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "link").font(.caption2.weight(.semibold))
                        Text(short).underline(over).lineLimit(1).truncationMode(.middle)
                    }
                    .frame(height: 17).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Theme.accent)
                .onHover { over = $0 }
                .help(L("link.here") + "\n" + link).accessibilityLabel(L("link.here") + ", " + short)
                sign("arrow.up.forward.square", LinkMenu.outside(link)) { LinkMenu.show(link) }.padding(.leading, 5)
                sign("doc.on.doc", L("copyLink")) { model.copy(link) }
            }
            .font(.caption)
        }
    }

    private func sign(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 22, height: 17).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(Theme.dim).help(name).accessibilityLabel(name)
    }
}

/// The same in a menu.
struct LinkMenu: View {
    @Environment(AppModel.self) private var model
    let link: String

    static func outside(_ link: String) -> String { YouTubeAccount.isYouTube(link) ? L("link.youtube") : L("ch.browser") }
    static func show(_ link: String) { if let u = URL(string: link) { NSWorkspace.shared.open(u) } }

    var body: some View {
        Button(L("link.here")) { model.openHere(link) }
        Button(Self.outside(link)) { Self.show(link) }
        Button(L("copyLink")) { model.copy(link) }
    }
}
