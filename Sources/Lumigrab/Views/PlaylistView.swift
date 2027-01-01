import SwiftUI

/// The videos of a playlist or channel, with a tick for each one to download.
struct PlaylistView: View {
    @Environment(AppModel.self) private var model
    let info: VideoInfo
    @State private var search = ""
    @State private var lastTicked: Int?
    @State private var width: CGFloat = 860

    private struct Group: Identifiable {
        let name: String?
        var entries: [PlaylistEntry]
        var id: Int { entries[0].position }
    }

    var body: some View {
        let shown = search.trimmed.isEmpty ? info.entries
            : info.entries.filter { $0.title.localizedStandardContains(search.trimmed) }
        let plan = GridPlan(width: width)
        VStack(spacing: 0) {
            PageHead(title: info.title, about: counts) {
                if let c = channel { Button(L("ch.follow")) { model.follow(c) }.buttonStyle(SoftButtonStyle()).help(L("ch.followHelp")) }
            }
            HStack(spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim)
                    TextField(L("pl.search"), text: $search).textFieldStyle(.plain)
                }
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(maxWidth: 260)
                Spacer(minLength: 0)
                Button(L("filter.all")) { set(shown, true) }.buttonStyle(LinkButtonStyle())
                Button(L("pl.none")) { set(shown, false) }.buttonStyle(LinkButtonStyle())
                if !model.playlistChoice.downloaded.isEmpty {
                    Button(L("pl.new")) {
                        set(shown, false)
                        set(shown.filter { !model.playlistChoice.downloaded.contains($0.position) }, true)
                    }
                    .buttonStyle(LinkButtonStyle())
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 10)
            if info.entries.isEmpty {
                ContentUnavailableView(L("ch.none"), systemImage: "play.rectangle").frame(maxHeight: .infinity)
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: search).frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: GridPlan.gap) {
                        ForEach(groups(shown)) { g in
                            if let name = g.name { header(name, g.entries) }
                            ForEach(rows(g.entries, plan.columns), id: \.first?.id) { line in
                                HStack(alignment: .top, spacing: GridPlan.gap) { ForEach(line) { card($0, shown, plan) } }
                            }
                        }
                    }
                    .padding(.horizontal, GridPlan.side)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            }
        }
        .onChange(of: model.analyzedURL) { _, _ in
            search = ""
            lastTicked = nil
        }
    }

    /// "Selected: 12 / 74, already downloaded: 3"
    private var counts: String {
        let saved = model.playlistChoice.downloaded.count
        return L("pl.selected", "\(model.playlistChoice.chosenCount) / \(info.entries.count)") + (saved > 0 ? ", " + L("pl.downloaded", "\(saved)") : "")
    }

    /// The link leads to a channel that isn't followed yet.
    private var channel: Channel? {
        let link = model.normalizedURL
        guard Finder.videosPage(link) != link || link.hasSuffix("/videos"), let to = info.channelLink, model.channels[to] == nil else { return nil }
        return Channel(link: to, name: info.uploader ?? info.title)
    }

    /// Neighbours from the same list ("Videos", "Shorts") go under one header.
    private func groups(_ entries: [PlaylistEntry]) -> [Group] {
        var out: [Group] = []
        for e in entries {
            if out.last?.name == e.group, !out.isEmpty { out[out.count - 1].entries.append(e) }
            else { out.append(Group(name: e.group, entries: [e])) }
        }
        return out
    }

    private func rows(_ entries: [PlaylistEntry], _ count: Int) -> [[PlaylistEntry]] {
        stride(from: 0, to: entries.count, by: count).map { Array(entries[$0..<min($0 + count, entries.count)]) }
    }

    private func set(_ entries: [PlaylistEntry], _ on: Bool) {
        model.playlistChoice.set(entries.map(\.position), to: on)
        lastTicked = nil   // "All", "None" and a section's tick start afresh: Shift must not reach back past them.
    }

    private func header(_ name: String, _ entries: [PlaylistEntry]) -> some View {
        let ticked = entries.filter { model.playlistChoice.contains($0.position) }.count
        return HStack(spacing: 12) {
            Text(name).font(.headline).accessibilityAddTraits(.isHeader)
            Text("\(ticked) / \(entries.count)").font(.callout).monospacedDigit().foregroundStyle(Theme.dim)
            Spacer()
            Button(ticked == entries.count ? L("pl.none") : L("sel.all")) { set(entries, ticked != entries.count) }.buttonStyle(LinkButtonStyle())
        }
        .padding(.top, 6)
    }

    private func card(_ e: PlaylistEntry, _ shown: [PlaylistEntry], _ plan: GridPlan) -> some View {
        let on = model.playlistChoice.contains(e.position)
        return VideoCard(video: FoundVideo(e), size: CGSize(width: plan.cell, height: plan.picture), picked: on, picking: true, inList: true,
                         have: model.playlistChoice.downloaded.contains(e.position), number: e.number,
                         tick: { tick(e, !on, shown) }, click: { tick(e, !on, shown) },
                         play: e.link == nil ? nil : { model.watch(FoundVideo(e), in: shown.map { FoundVideo($0) }) })
            .task(id: e.position) { Titles.shared.want(near: FoundVideo(e), in: shown.map { FoundVideo($0) }) }
    }

    /// A click, also with Command held, changes only this video. With Shift, everything between the video
    /// clicked before it and this one changes too.
    private func tick(_ e: PlaylistEntry, _ on: Bool, _ shown: [PlaylistEntry]) {
        var changed = [e]
        let keys = NSApp.currentEvent?.modifierFlags ?? []
        if keys.contains(.shift), !keys.contains(.command), let last = lastTicked {
            changed = shown.filter { (min(last, e.position)...max(last, e.position)).contains($0.position) }
        }
        set(changed, on)
        lastTicked = e.position
    }
}
