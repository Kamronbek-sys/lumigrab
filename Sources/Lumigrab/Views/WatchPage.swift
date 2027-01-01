import SwiftUI

/// Watching: room for the picture, what it is called, and what comes next. The player itself lies over the room.
struct WatchPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.panelIsOver) private var panelIsOver
    @FocusState private var typing: Bool

    var body: some View {
        // The room given, not the room taken: else a wide picture would keep the page wide when the window gets narrower.
        GeometryReader { page($0.size) }
            .onAppear {
                leaveIfEmpty()
                model.watchWords = if case .search(let words) = model.listing?.kind { words } else { "" }
            }
            .onChange(of: typing) { _, now in
                guard !now else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(200))
                    if !typing, model.place == .watch { model.suggest.close(settled: model.watchWords) }
                }
            }
            .onChange(of: model.watch.item == nil) { _, _ in leaveIfEmpty() }
    }

    private func leaveIfEmpty() { if model.place == .watch, model.watch.item == nil { model.leaveWatch() } }

    private func page(_ size: CGSize) -> some View {
        let w = model.watch, wide = w.habits.wide, side: CGFloat = wide ? 0 : size.width < 640 ? 16 : 24
        let rest = w.list.isEmpty ? CGFloat(14) : size.height < 700 ? 96 : 132
        let width = size.width - side * 2
        let height = max(min((width * 9 / 16).rounded(), size.height - 48 - 66 - rest), 160)
        return VStack(spacing: 0) {
            head(w, narrow: size.width < 700)
            Color.clear.overlay { if w.out { Away(item: w.item, corner: wide ? 0 : 12) } }
                .frame(width: max(width, 0), height: height)
                .anchorPreference(key: Rooms.self, value: .bounds) { Rooms(picture: $0) }
            about(w).padding(.horizontal, wide ? 24 : side + 2)
            if !w.list.isEmpty { Next(list: w.list, now: w.item?.key, side: wide ? 24 : side) } else { Spacer(minLength: 0) }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    /// In a narrow window signs are enough: the search field needs the room.
    private func head(_ w: Watch, narrow: Bool) -> some View {
        HStack(spacing: 8) {
            Button { model.leaveWatch() } label: { Label(L("watch.back"), systemImage: "chevron.backward") }.buttonStyle(SoftButtonStyle())
                .fixedSize()
                .help(L("watch.backHelp"))
            // The list of offers hangs below it, over the picture: the window draws it.
            SearchField(look: .player, typing: $typing)
                .anchorPreference(key: Rooms.self, value: .bounds) { Rooms(field: $0) }
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 6)
            if let f = w.item?.file {
                Button { w.pause(); NSWorkspace.shared.open(f.url) } label: { Image(systemName: "arrow.up.forward.app") }.buttonStyle(SoftButtonStyle(circle: true))
                    .help(L("lib.other")).accessibilityLabel(L("lib.other"))
            } else if let link = w.item?.video?.link, let u = URL(string: link) {
                Button { w.pause(); NSWorkspace.shared.open(u) } label: { Image(systemName: "safari") }.buttonStyle(SoftButtonStyle(circle: true))
                    .help(LinkMenu.outside(link)).accessibilityLabel(LinkMenu.outside(link))
            }
            if panelIsOver {
                let isVideo = w.item?.file == nil, name = isVideo ? L("download") : L("watch.file"), icon = isVideo ? "arrow.down.to.line" : "info.circle"
                Button { model.panelOpen = true } label: { if narrow { Image(systemName: icon) } else { Label(name, systemImage: icon) } }
                    .buttonStyle(SoftButtonStyle(circle: narrow, lit: isVideo)).fixedSize()
                    .help(name).accessibilityLabel(name)
            }
            Button { w.close() } label: { Image(systemName: "xmark") }.buttonStyle(SoftButtonStyle(circle: true))
                .help(L("watch.close")).accessibilityLabel(L("watch.close"))
        }
        .padding(.horizontal, 24)
        .frame(height: 48)
    }

    private func about(_ w: Watch) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(w.item?.title ?? "").font(.system(size: 17, weight: .bold)).lineLimit(1).help(w.item?.title ?? "").textSelection(.enabled).accessibilityAddTraits(.isHeader)
            if let v = w.item?.video {
                MakerNames(video: v, more: [model.currentInfo?.viewCount.map { L("views", Fmt.count($0)) }, v.date.map(Fmt.ago)].compactMap { $0 }.joined(separator: ", ").nonEmpty)
                    .foregroundStyle(Theme.dim)
            } else if let f = w.item?.file {
                Text([f.quality, Fmt.bytes(f.size)].compactMap { $0 }.joined(separator: ", ")).foregroundStyle(Theme.dim).lineLimit(1)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, minHeight: 66, maxHeight: 66, alignment: .leading)
    }

    /// Where the picture was, while it is in its small window.
    private struct Away: View {
        @Environment(AppModel.self) private var model
        let item: Watch.Item?
        let corner: CGFloat

        var body: some View {
            ZStack {
                VStack(spacing: 12) {
                    Image(systemName: "pip.fill").font(.system(size: 34, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                    Text(L("watch.away")).font(.body.weight(.medium)).foregroundStyle(.white).multilineTextAlignment(.center)
                    Button(L("watch.show")) { model.showWatch() }.buttonStyle(PrimaryButtonStyle(height: 34))
                }
                .padding(20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if let item { ItemPicture(item: item, cornerRadius: 0, maxPixel: 1100).opacity(0.28) } }
            .background(.black)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
    }

    /// The list the video was opened from.
    private struct Next: View {
        @Environment(AppModel.self) private var model
        let list: [Watch.Item]
        let now: String?
        let side: CGFloat

        var body: some View {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 10)], spacing: 4) {
                        Section {
                            ForEach(Array(list.enumerated()), id: \.offset) { n, i in NextRow(item: i, on: i.key == now, list: list).id(n) }
                        } footer: {
                            // Files have an end.
                            if list.last?.video != nil { ListEnd(tail: model.watchTail, count: list.count) { model.moreToWatch(again: $0) } }
                        }
                    }
                    .padding(.horizontal, side - 6).padding(.bottom, 18)
                }
                .onAppear { show(reader) }
                .onChange(of: now) { _, _ in withAnimation { show(reader) } }
            }
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L("watch.next"))
        }

        private func show(_ reader: ScrollViewProxy) {
            if let n = list.firstIndex(where: { $0.key == now }) { reader.scrollTo(n, anchor: .top) }
        }
    }
}

private struct NextRow: View {
    @Environment(AppModel.self) private var model
    let item: Watch.Item
    let on: Bool
    let list: [Watch.Item]
    @State private var over = false

    var body: some View {
        let length = item.video.flatMap { Fmt.duration($0.duration) }, soon = item.video?.upcoming == true
        let about = item.video.map { soon ? L("ch.soon") : $0.channel } ?? item.file.map { [$0.quality, Fmt.bytes($0.size)].compactMap { $0 }.joined(separator: ", ") }
        // The names of the channels can be pressed too, so the row can't be one single button.
        HStack(spacing: 11) {
            Button { if !on { open() } } label: {
                ItemPicture(item: item, cornerRadius: 7, maxPixel: 300).frame(width: 106, height: 60)
                    .overlay(alignment: .bottomTrailing) { if let length { Length(text: length).padding(-4) } }
                    .overlay { if !on { SeenLine(place: item.place) } }
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay {
                        if on { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.black.opacity(0.5)); Image(systemName: "waveform").font(.title3.weight(.bold)).foregroundStyle(.white) }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel([item.title, about, length].compactMap { $0 }.joined(separator: ", "))
            .accessibilityValue(on ? "" : model.seen(item.place))
            .accessibilityAddTraits(on ? .isSelected : [])
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.callout.weight(on ? .bold : .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    .accessibilityHidden(true).allowsHitTesting(false)
                Group {
                    if let v = item.video, !soon { MakerNames(video: v) } else if let about { Text(about).lineLimit(1).allowsHitTesting(false) }
                }
                .font(.caption).foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background {
            // Everywhere else in the row a click means the video.
            Button { if !on { open() } } label: {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(on ? 0.09 : over ? 0.05 : 0)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHidden(true)
        }
        .disabled(soon)
        .onHover { over = $0 }
        .help(item.title)
        .task(id: item.key) { if let v = item.video { Titles.shared.want(near: v, in: list.compactMap(\.video)) } }
    }

    private func open() {
        if let v = item.video { model.watch(v, in: list.compactMap(\.video)) }
        else if let f = item.file { model.play(f, among: list.compactMap(\.file), here: true) }
    }
}

/// The round sign in the middle of a picture that begins the video.
struct PlaySign: View {
    var size: CGFloat = 44
    let action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(.white)
                .offset(x: size * 0.03)
                .frame(width: size, height: size)
                .background(over ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(.black.opacity(0.58)), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .animation(.easeOut(duration: 0.12), value: over)
        .help(L("watch.play")).accessibilityLabel(L("watch.play"))
    }
}
