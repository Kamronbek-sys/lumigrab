import SwiftUI

/// Measures of a grid of pictures: as many columns as fit, and the first picture as large as four.
struct GridPlan {
    static let gap: CGFloat = 16, words: CGFloat = 73, side: CGFloat = 28
    let columns: Int
    let cell: CGFloat

    init(width: CGFloat) {
        let room = max(width - Self.side * 2, 160)
        columns = max(2, Int((room + Self.gap) / (196 + Self.gap)))
        cell = ((room - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
    }

    var picture: CGFloat { (cell * 9 / 16).rounded() }
    var row: CGFloat { picture + Self.words }
    var bigWidth: CGFloat { cell * 2 + Self.gap }
    /// Whole, as its author drew it: the words on a cover must not be cut off.
    var bigPicture: CGFloat { (bigWidth * 9 / 16).rounded() }
    /// Room for the words under the big one, so that it ends where the two rows beside it end.
    static func bigWords(beside big: CGSize) -> CGFloat {
        let picture = ((big.width - gap) / 2 * 9 / 16).rounded()
        return (picture + words) * 2 + gap - big.height
    }
    /// Beside the big picture there must be room for others.
    var hasBig: Bool { columns >= 3 }
    /// How many small ones stand beside the big one.
    var beside: Int { (columns - 2) * 2 }
}

/// The end of a list that goes on: it brings the next videos as soon as it comes into sight.
struct ListEnd: View {
    let tail: ListTail?
    /// How many there are now. With more of them this is another end, and it may be in sight again.
    let count: Int
    let more: (_ again: Bool) -> Void

    var body: some View {
        ZStack {
            if let error = tail?.error {
                HStack(spacing: 12) {
                    Text(error.components(separatedBy: "\n\n")[0]).font(.callout).foregroundStyle(Theme.dim).lineLimit(2).help(error)
                    Button { more(true) } label: { Label(L("retry"), systemImage: "arrow.clockwise") }.buttonStyle(SoftButtonStyle()).fixedSize()
                }
            } else if tail?.isBusy == true {
                ProgressView().controlSize(.small).accessibilityLabel(L("find.searching"))
            }
        }
        .frame(maxWidth: .infinity, minHeight: tail?.hasEnded == true ? 1 : 44)
        .onAppear { more(false) }
        // While the first page replaces the one from the last time, the end may be in sight and nobody has listened to it.
        .id(tail?.isBusy == true ? -count - 1 : count)
    }
}

/// Pictures in rows, only those that are in sight. `big`: the first one is larger.
struct PictureGrid<Item: Identifiable, Card: View>: View {
    let items: [Item]
    var big = true
    /// The list goes on behind its end.
    var tail: ListTail?
    var more: ((_ again: Bool) -> Void)?
    /// Somebody has scrolled.
    var moved: () -> Void = {}
    @ViewBuilder let card: (Item, _ size: CGSize, _ big: Bool) -> Card
    @State private var width: CGFloat = 860

    var body: some View {
        let plan = GridPlan(width: width)
        let large = big && plan.hasBig && items.count > 1
        let size = CGSize(width: plan.cell, height: plan.picture)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: GridPlan.gap) {
                if large, let first = items.first {
                    let near = Array(items.dropFirst().prefix(plan.beside))
                    HStack(alignment: .top, spacing: GridPlan.gap) {
                        card(first, CGSize(width: plan.bigWidth, height: plan.bigPicture), true)
                        VStack(alignment: .leading, spacing: GridPlan.gap) {
                            ForEach(rows(near, plan.columns - 2), id: \.first?.id) { line($0, size) }
                        }
                    }
                    ForEach(rows(Array(items.dropFirst(1 + plan.beside)), plan.columns), id: \.first?.id) { line($0, size) }
                } else {
                    ForEach(rows(items, plan.columns), id: \.first?.id) { line($0, size) }
                }
                if let more { ListEnd(tail: tail, count: items.count, more: more) }
            }
            .padding(.horizontal, GridPlan.side)
            // The ring around a chosen picture is wider than the picture.
            .padding(.top, 7)
            .padding(.bottom, 24)
            .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -30 } action: { if $0 { moved() } }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func line(_ row: [Item], _ size: CGSize) -> some View {
        HStack(alignment: .top, spacing: GridPlan.gap) { ForEach(row) { card($0, size, false) } }
            // Two rows before the end: nobody should have to wait there.
            .onAppear { if let more, let first = row.first?.id, items.suffix(row.count * 3).contains(where: { $0.id == first }) { more(false) } }
    }

    private func rows(_ items: [Item], _ count: Int) -> [[Item]] {
        stride(from: 0, to: items.count, by: max(count, 1)).map { Array(items[$0..<min($0 + max(count, 1), items.count)]) }
    }
}

struct VideoGrid: View {
    @Environment(AppModel.self) private var model
    let videos: [FoundVideo]
    var big = true
    var tail: ListTail?
    var more: ((_ again: Bool) -> Void)?

    var body: some View {
        PictureGrid(items: videos, big: big, tail: tail, more: more, moved: { model.touched = true }) { v, size, large in
            VideoCard(video: v, size: size, big: large, picked: model.isPicked(v), picking: !model.picks.isEmpty,
                      chosen: model.picks.isEmpty && model.subject?.key == v.key,
                      tick: { model.toggle(v) }, click: { model.click(v, in: videos) }, play: { model.watch(v, in: videos) })
                .task(id: v.key) { Titles.shared.want(near: v, in: videos) }
        }
    }
}

/// A video: its picture with what is going on with it, its name, and one button that downloads it.
struct VideoCard: View {
    @Environment(AppModel.self) private var model
    let video: FoundVideo
    let size: CGSize
    var big = false
    var picked = false
    var picking = false
    var chosen = false
    /// In a playlist the videos are ticked; one of them can't be downloaded from its picture.
    var inList = false
    /// Saved in the chosen quality, when a playlist knows better.
    var have: Bool?
    var number: Int?
    let tick: () -> Void
    let click: () -> Void
    var play: (() -> Void)?
    @State private var over = false

    var body: some View {
        let job = inList ? nil : model.downloads.job(video.key)
        let file = model.saved(video)
        let saved = have ?? (file != nil)
        // Two channels need the line that would say so in words.
        let mark = saved && MakerNames.lines(Makers.shared.of(video)).count > 1
        VStack(alignment: .leading, spacing: 0) {
            Button(action: click) {
                Thumbnail(url: video.cover, cornerRadius: 10, maxPixel: big ? 1100 : 560)
                    .frame(width: size.width, height: size.height)
                    .overlay(alignment: .bottomLeading) {
                        if job == nil, let d = Fmt.duration(video.duration) { Length(text: d) }
                        else if video.upcoming { Length(text: L("ch.soon")) }
                    }
                    .overlay { if let job { JobCover(task: job, big: big) } else { SeenLine(place: Watch.Item.video(video).place) } }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel([video.name, video.channel, Fmt.duration(video.duration)].compactMap { $0 }.joined(separator: ", "))
            .accessibilityValue(model.seen(Watch.Item.video(video).place))
            .accessibilityAddTraits(chosen || picked ? .isSelected : [])
            .overlay {
                if chosen { RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Theme.accent, lineWidth: 3).padding(-6).allowsHitTesting(false) }
            }
            .overlay(alignment: .topLeading) {
                if picking || over || inList, !video.upcoming || inList { Tick(on: picked, action: tick) }
            }
            .overlay {
                if over, let play, job == nil, !video.upcoming, !picking || inList {
                    PlaySign(size: big ? 62 : 42) {
                        // With a key held the picture is meant, not the video.
                        if NSApp.currentEvent?.modifierFlags.intersection([.command, .shift]).isEmpty == false { click() } else { play() }
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !picking, !inList, job == nil, over || chosen, !video.upcoming { quick(file) }
            }
            .onHover { over = $0 }
            VStack(alignment: .leading, spacing: 1) {
                ((mark ? Text(Image(systemName: "checkmark.circle.fill")).foregroundStyle(Theme.good) + Text(" ") : Text("")) + Text((number.map { "\($0). " } ?? "") + video.name))
                    .font(big ? .system(size: 20, weight: .bold) : .callout.weight(.semibold))
                    .lineLimit(2)
                    .help(video.name + (mark ? "\n" + L("pl.have") : ""))
                Group {
                    if saved, !mark { Text(L("pl.have")).fontWeight(.semibold).foregroundStyle(Theme.good).lineLimit(1) }
                    MakerNames(video: video, more: video.date.map(Fmt.ago)).foregroundStyle(Theme.dim)
                }
                .font(big ? .callout : .caption)
            }
            .padding(.top, big ? 11 : 7)
            .frame(width: size.width, height: words, alignment: .topLeading)
        }
        .frame(width: size.width)
        .contextMenu { if !inList { VideoMenu(video: video, file: file) } }
    }

    private var words: CGFloat { big ? GridPlan.bigWords(beside: size) : GridPlan.words }

    private func quick(_ file: SavedFile?) -> some View {
        let name = file == nil ? model.last.forTitle : L("lib.play"), icon = file == nil ? "arrow.down.to.line" : "play.fill"
        return Button { if let file { model.play(file) } else { model.quick(video) } } label: {
            ViewThatFits(in: .horizontal) {
                Label(name, systemImage: icon).fixedSize()
                Image(systemName: icon)
            }
            .font((big ? Font.body : .callout).weight(.semibold))
            .foregroundStyle(Color(hex: 0x1B1820))
            .padding(.horizontal, big ? 14 : 10)
            .frame(height: big ? 36 : 28)
            .background(.white, in: RoundedRectangle(cornerRadius: big ? 11 : 8, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The length stays in sight.
        .frame(maxWidth: size.width - 64, alignment: .trailing)
        .padding(big ? 12 : 7)
        .help(name).accessibilityLabel(name)
    }
}

/// What can be done with a video, under the right mouse button.
private struct VideoMenu: View {
    @Environment(AppModel.self) private var model
    let video: FoundVideo
    let file: SavedFile?

    var body: some View {
        if let file {
            Button(L("lib.play")) { model.play(file) }
            PlayOther(file: file)
            Button(L("showFinder")) { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
            Divider()
        }
        Button(L("watch.play")) { model.watch(video, in: model.neighbours(of: video)) }.disabled(video.upcoming)
        Forget(place: Watch.Item.video(video).place)
        ForEach(model.destinations) { d in Button(d.forTitle) { model.quick(video, to: d) }.disabled(video.upcoming) }
        Divider()
        let makers = Makers.shared.of(video).channels.filter { YouTubeAccount.isYouTube($0.link) }
        ForEach(makers) { c in Button(L("mk.goTo", c.name)) { model.enter(c) } }
        ForEach(makers.filter { model.channels[$0.link] == nil }) { c in
            Button(makers.count > 1 ? L("mk.followOne", c.name) : L("ch.follow")) { model.follow(c) }
        }
        if !makers.isEmpty { Divider() }
        Button(LinkMenu.outside(video.link)) { LinkMenu.show(video.link) }
        Button(L("copyLink")) { model.copy(video.link) }
    }
}

struct Length: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold)).monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 2.5)
            .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .padding(7)
    }
}

/// The round tick on a picture.
struct Tick: View {
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(on ? Theme.brand : .black.opacity(0.42))
                Circle().strokeBorder(.white, lineWidth: 1.8)
                if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white) }
            }
            .frame(width: 22, height: 22)
            .padding(7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("sel.tick"))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Over a picture while its video is being downloaded.
private struct JobCover: View {
    let task: DownloadTask
    let big: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.52)
            Text(word)
                .font(.system(size: big ? 34 : 20, weight: .bold)).monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, big ? 16 : 10).padding(.vertical, big ? 5 : 3)
                // White on the app's colour can be read on every picture.
                .background { if task.isActive { Capsule().fill(Night.brand) } }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if task.progress > 0 { LoadBar(value: task.progress, running: task.isActive, height: big ? 16 : 11) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .allowsHitTesting(false)
    }

    private var word: String {
        switch task.status {
        case .queued: L("queued")
        case .paused: L("paused")
        case .waiting: L("dl.waits")
        case .failed: L("error")
        default: task.indeterminate ? "…" : "\(Int(task.progress * 100))%"
        }
    }
}
