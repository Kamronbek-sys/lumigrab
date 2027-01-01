import SwiftUI

/// The one field for a name or a link, and below it what came out, or what is new in the channels.
struct HomePage: View {
    static let space = "home"
    @Environment(AppModel.self) private var model
    @State private var height: CGFloat = 820
    /// Where the field is on this page; the offers hang below it.
    @State private var field = CGRect.zero
    @FocusState private var typing: Bool

    var body: some View {
        let links = model.listing?.kind == .links
        // A link that is being looked at, or can't be: nothing else is on the page then.
        let waits = model.subject == nil && !model.isList && !links && (model.isAnalyzing || model.analyzeError != nil)
        let welcome = model.listing == nil && !waits
        let band = min(218, max(136, height * 0.26))
        let topics = switch model.listing?.kind { case .search, .topic, .shelf(.forYou): true; default: false }
        VStack(spacing: 0) {
            SearchField(look: welcome ? .welcome : .slim, topics: band > 150, typing: $typing) { field = $0 }
                .frame(maxWidth: welcome ? 640 : .infinity)
                .padding(.horizontal, welcome ? 28 : 24)
                .padding(.top, welcome ? 10 : 30)
                .padding(.bottom, welcome ? 16 : 8)
                // The field lies low, so that the flowers above it can be seen.
                .frame(maxWidth: .infinity, minHeight: welcome ? band : nil, maxHeight: welcome ? band : nil, alignment: .bottom)
                .background { if welcome { SuzaniFill() } }
            if !welcome, !waits, topics { TopicBar().padding(.horizontal, 24).padding(.top, 2).padding(.bottom, 4) }
            if welcome {
                if model.channels.all.isEmpty, !model.account.signedIn { FirstSteps() } else { NewsPage() }
            } else if waits {
                Waiting()
            } else if let list = model.listing {
                Results(list: list)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .coordinateSpace(.named(Self.space))
        .overlay(alignment: .top) {
            if model.suggest.isOpen, !model.suggest.isEmpty {
                let top = field.maxY + 7
                ZStack(alignment: .top) {
                    // A click anywhere below the field closes the list and does nothing else.
                    Button { model.suggest.close(settled: model.urlText) } label: { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityHidden(true)
                    SuggestionList(room: height - top - 14).frame(width: field.width)
                }
                .padding(.top, top)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onAppear { if model.urlText.isEmpty { typing = true } }
        .onChange(of: typing) { _, now in
            // The field was left with the Tab key. A click on a line comes first, if that is why.
            guard !now else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(200))
                if !typing { model.suggest.close(settled: model.urlText) }
            }
        }
    }
}

struct SearchField: View {
    /// On its card over the flowers, above a list, or above the player.
    enum Look { case welcome, slim, player }
    @Environment(AppModel.self) private var model
    var look = Look.slim
    /// The groups of topics below it.
    var topics = false
    @FocusState.Binding var typing: Bool
    var place: (CGRect) -> Void = { _ in }

    var body: some View {
        @Bindable var model = model
        // While a video is being watched, the page it was found on stays as it is until something else is searched for.
        let player = look == .player, welcome = look == .welcome
        let text = player ? $model.watchWords : $model.urlText
        let empty = text.wrappedValue.trimmed.isEmpty
        let isLink: Bool = switch Finder.meaning(text.wrappedValue) { case .link, .links: true; default: false }
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: isLink ? "link" : "magnifyingglass").foregroundStyle(Theme.dim).frame(width: 18)
                TextField(L("find.prompt"), text: text, prompt: Text(L("find.prompt")).foregroundStyle(Theme.dim))
                    .textFieldStyle(.plain)
                    .font(.system(size: welcome ? 15 : player ? 13 : 14))
                    .focused($typing)
                    .onSubmit { if let row = model.suggest.marked { model.take(row) } else if !player { model.find() } else if !empty { model.open(text.wrappedValue) } }
                    .onChange(of: text.wrappedValue) { old, new in
                        if !player { model.textChanged(from: old, to: new) }
                        // A pasted link opens at once, here as on the home page.
                        else if new.count > old.count + 3, !YTDLP.links(in: new).isEmpty { model.open(new); return }
                        if typing { model.suggest.type(text.wrappedValue) }
                    }
                    .onKeyPress(.downArrow) { move(1) }
                    .onKeyPress(.upArrow) { move(-1) }
                    .onKeyPress(.escape) {
                        guard model.suggest.isOpen else { return .ignored }
                        model.suggest.close(settled: text.wrappedValue)
                        return .handled
                    }
                if !empty {
                    sign("xmark", L("clear")) { text.wrappedValue = ""; if !player { model.clearInfo() }; typing = true }
                    if !player { sign("doc.on.clipboard", L("paste")) { model.pasteAndAnalyze() } }
                }
                if welcome {
                    Button(empty ? L("find.paste") : isLink ? L("find.open") : L("find.go")) { empty ? model.pasteAndAnalyze() : model.find() }
                        .buttonStyle(PrimaryButtonStyle(height: 34))
                        .fixedSize()
                        .padding(.trailing, -6)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: welcome ? 46 : player ? 32 : 38)
            .background(welcome ? Theme.raised.opacity(0.7) : Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2).opacity(typing && !welcome ? 1 : 0))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(HomePage.space)) } action: { place($0) }
            if welcome, topics { TopicBar() }
        }
        .padding(welcome ? 10 : 0)
        .background {
            if welcome {
                RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Theme.background).strokeBorder(Theme.line, lineWidth: 1)
                    .shadow(color: .black.opacity(0.28), radius: 18, y: 7)
            }
        }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard let words = model.suggest.move(step) else { return .ignored }
        if look == .player { model.watchWords = words } else { model.urlText = words }
        return .handled
    }

    private func sign(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 26, height: 26).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(Theme.dim).help(name).accessibilityLabel(name)
    }
}

/// Heading of a page: its name, a word about it, and what can be done with everything on it.
struct PageHead<Actions: View>: View {
    let title: String
    var about: String?
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 20, weight: .bold)).lineLimit(1).truncationMode(.middle).help(title).accessibilityAddTraits(.isHeader)
                if let about, !about.isEmpty { Text(about).font(.callout).foregroundStyle(Theme.dim).monospacedDigit().lineLimit(1) }
            }
            Spacer(minLength: 0)
            actions.fixedSize()
        }
        .frame(minHeight: 32)
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
    }
}

/// What is new in the channels the user follows.
private struct NewsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let news = model.news.videos
        let today = news.filter { $0.date.map(Calendar.current.isDateInToday) == true }
        let pool = today.isEmpty ? news : today
        VStack(spacing: 0) {
            PageHead(title: L("home.news")) {
                if !news.isEmpty {
                    Button(pool.allSatisfy(model.isPicked) ? L("pl.none") : today.isEmpty ? L("sel.all") : L("sel.today")) { model.toggleAll(pool) }
                        .buttonStyle(LinkButtonStyle())
                }
            }
            if news.isEmpty {
                if model.channels.all.isEmpty, let problem = model.accountProblem {
                    ProblemBox(text: problem) { Task { await model.syncAccount(olderThan: 0) } }.frame(maxWidth: 440).padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VideoGrid(videos: news, tail: model.newsTail) { model.moreNews(again: $0) }
            }
        }
        .onAppear { offer(news) }
        .onChange(of: news.first?.key) { _, _ in offer(news) }
    }

    private func offer(_ news: [FoundVideo]) {
        if model.subject == nil, model.picks.isEmpty, let first = news.first { model.offer(first) }
    }
}

/// Before there are channels: what this window is for.
private struct FirstSteps: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                step("magnifyingglass", L("first.find"), L("first.findText"), nil) {}
                step("link", L("first.link"), L("first.linkText"), nil) {}
                step("person.crop.circle.badge.plus", L("first.channel"), L("first.channelText"), L("ch.add")) { model.addingChannel = true }
                step("play.rectangle.on.rectangle", L("first.account"), L("first.accountText"), L("acc.signIn")) { model.showSignIn = true }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.vertical, 30)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func step(_ icon: String, _ title: String, _ text: String, _ button: String?, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon).font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.accent).frame(width: 30, height: 26)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.weight(.semibold))
                Text(text).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                if let button { Button(button, action: action).buttonStyle(SoftButtonStyle()).padding(.top, 6) }
            }
        }
    }
}

/// A link is being looked at, or it couldn't be.
private struct Waiting: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.isAnalyzing {
                VStack(spacing: 14) {
                    ProgressView().controlSize(.small)
                    Text(L("analyzing")).foregroundStyle(Theme.dim)
                }
            } else if let error = model.analyzeError {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("analyze.failed")).font(.title3.weight(.semibold))
                    ProblemBox(text: error) { model.analyze() }
                }
                .frame(maxWidth: 440)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// What went wrong and the way out of it.
struct ProblemBox: View {
    @Environment(AppModel.self) private var model
    let text: String
    var signIn = true
    let again: () -> Void

    var body: some View {
        // First what happened and what to do; the engine's own words are smaller, below.
        let parts = text.components(separatedBy: "\n\n")
        let account = YTDLP.wantsCookies(text)
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                Text(parts[0]).font(.callout.weight(.medium)).foregroundStyle(Theme.warn).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if parts.count > 1 {
                    Text(parts.dropFirst().joined(separator: " ")).font(.caption).foregroundStyle(Theme.dim).lineLimit(3)
                        .help(parts.dropFirst().joined(separator: "\n"))
                }
                if account {
                    Button { model.showSignIn = true } label: { Text(L("acc.signIn")) }.buttonStyle(PrimaryButtonStyle(wide: true, height: 34))
                }
                Button(action: again) { Label(L("retry"), systemImage: "arrow.clockwise") }.buttonStyle(SoftButtonStyle(lit: !account, wide: true))
            }
            .padding(12)
            .background(Theme.warnBack, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            if account { Text(L("acc.promise")).font(.callout).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What a search or a link has brought.
private struct Results: View {
    @Environment(AppModel.self) private var model
    let list: AppModel.Listing

    var body: some View {
        VStack(spacing: 0) {
            switch list.kind {
            case .search(let words):
                PageHead(title: model.isSearching ? L("find.searching") : L("find.found", words), about: count) {
                    if !list.videos.isEmpty { all(list.videos) }
                }
                found { model.search(words) } nothing: { ContentUnavailableView.search(text: words) }
            case .topic(let topic, let part):
                TopicParts(topic: topic, chosen: part) { if !list.videos.isEmpty { all(list.videos) } }
                found { model.open(topic, part) } nothing: { ContentUnavailableView.search(text: part.name) }
            case .shelf(.playlists):
                PageHead(title: Shelf.playlists.title) {}
                if let lists = model.lists { Playlists(lists: lists) } else { Spacer() }
            case .shelf(let shelf):
                PageHead(title: shelf.title, about: count) { if !list.videos.isEmpty { all(list.videos) } }
                found { model.open(shelf) } nothing: { EmptyShelf(shelf: shelf, text: L("ch.none")) }
            case .channel(let c):
                HStack(spacing: 14) {
                    Portrait(channel: c, size: 46)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.name).font(.system(size: 20, weight: .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                        if let n = c.followers { Text(L("ch.followers", Fmt.count(n))).font(.callout).foregroundStyle(Theme.dim).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    Button(L("ch.whole")) { model.openWhole(c) }.buttonStyle(LinkButtonStyle()).fixedSize()
                    if model.channels[c.link] == nil {
                        Button(L("ch.follow")) { model.follow(c) }.buttonStyle(PrimaryButtonStyle(height: 34)).fixedSize()
                    } else {
                        Label(L("ch.following"), systemImage: "checkmark").font(.callout.weight(.medium)).foregroundStyle(Theme.good).fixedSize()
                    }
                }
                .padding(EdgeInsets(top: 10, leading: 28, bottom: 14, trailing: 28))
                found { model.visit(c) } nothing: { ContentUnavailableView(L("ch.none"), systemImage: "play.rectangle") }
            case .link:
                PageHead(title: list.others.isEmpty ? L("link.one") : L("link.more"), about: list.others.isEmpty ? nil : list.videos.first?.channel) {
                    if !list.others.isEmpty { all(list.all) }
                }
                VideoGrid(videos: list.all, tail: model.tail?.tail, more: model.tail == nil ? nil : { model.tail?.more(again: $0) })
            case .links:
                PageHead(title: L("links.title", "\(list.videos.count)"), about: L("links.pick")) { all(list.videos) }
                VideoGrid(videos: list.videos, big: false)
            case .playlist:
                if let info = model.currentInfo { PlaylistView(info: info) } else { Spacer() }
            }
        }
    }

    /// The list from the last time is on the page, the new one is on its way.
    @ViewBuilder private var renewing: some View {
        // In the margin: nothing moves when it goes.
        if model.isRenewing { ProgressView().controlSize(.small).accessibilityLabel(L("find.searching")).padding(.top, 9).padding(.trailing, 6).allowsHitTesting(false) }
    }

    private var count: String? { model.isSearching ? nil : L("n.videos", "\(list.videos.count)" + (model.tail?.hasEnded == false ? "+" : "")) }

    /// The videos of a list that goes on, or why there are none.
    @ViewBuilder private func found<Nothing: View>(again: @escaping () -> Void, @ViewBuilder nothing: () -> Nothing) -> some View {
        if model.isSearching {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.searchError {
            ProblemBox(text: error, again: again).frame(maxWidth: 440).padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if list.videos.isEmpty {
            nothing().frame(maxHeight: .infinity)
        } else {
            VideoGrid(videos: list.videos, tail: model.tail?.tail) { model.tail?.more(again: $0) }
                .id(model.tail.map(ObjectIdentifier.init))   // another list begins at its top
                .overlay(alignment: .topTrailing) { renewing }
        }
    }

    private func all(_ videos: [FoundVideo]) -> some View {
        Button(videos.allSatisfy(model.isPicked) ? L("pl.none") : L("sel.all")) { model.toggleAll(videos) }.buttonStyle(LinkButtonStyle())
    }
}

/// A list of the account with nothing in it. YouTube shows the same to somebody whose sign-in has run out, so that is looked at first.
private struct EmptyShelf: View {
    @Environment(AppModel.self) private var model
    let shelf: Shelf, text: String

    var body: some View {
        Group {
            if let problem = model.accountProblem {
                ProblemBox(text: problem) { model.open(shelf) }.frame(maxWidth: 440).padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(text, systemImage: shelf.icon)
            }
        }
        .task { await model.syncAccount(olderThan: 60) }
    }
}

/// The playlists of the account. One of them opens like a pasted link.
private struct Playlists: View {
    @Environment(AppModel.self) private var model
    let lists: LongList<FoundList>

    var body: some View {
        let all = lists.items.isEmpty && !lists.hasEnded && !YTDLP.wantsCookies(lists.error ?? "") ? model.oldLists : lists.items
        if !all.isEmpty {
            PictureGrid(items: all, big: false, tail: lists.tail, more: { lists.more(again: $0) }) { l, size, _ in
                Button { model.open(l.link) } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        Thumbnail(url: l.cover, cornerRadius: 10, maxPixel: 560).frame(width: size.width, height: size.height)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: Shelf.playlists.icon).font(.callout.weight(.semibold)).foregroundStyle(.white)
                                    .padding(6).background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 6, style: .continuous)).padding(7)
                            }
                        Text(l.title).font(.callout.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading).help(l.title)
                    }
                    .frame(width: size.width, height: size.height + 46, alignment: .topLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { LinkMenu(link: l.link) }
            }
        } else if let error = lists.error {
            ProblemBox(text: error) { lists.more(again: true) }.frame(maxWidth: 440).padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if lists.hasEnded {
            EmptyShelf(shelf: .playlists, text: L("yt.noLists")).frame(maxHeight: .infinity)
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// A channel: its videos, and whether the new ones come by themselves.
struct ChannelPage: View {
    @Environment(AppModel.self) private var model
    let link: String

    var body: some View {
        if let c = model.channels[link] {
            let videos = model.videos(of: c)
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Portrait(channel: c, size: 46)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.name).font(.system(size: 20, weight: .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                        Text(c.followers.map { L("ch.followers", Fmt.count($0)) } ?? L("ch.latest", "\(c.videos.count)")).font(.callout).foregroundStyle(Theme.dim).lineLimit(1)
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                    // Only words may be tried for size: with the system's switch in here the window never finished its layout, and the app crashed.
                    ViewThatFits(in: .horizontal) { whole(c); Color.clear.frame(width: 0, height: 0) }.layoutPriority(-1)
                    auto(c)
                    Menu {
                        Button(L("ch.whole")) { model.openWhole(c) }
                        Button(L("sel.all")) { model.toggleAll(videos.filter { !$0.upcoming }) }
                        Button(L("ch.browser")) { if let u = URL(string: c.link) { NSWorkspace.shared.open(u) } }
                        Divider()
                        Button(L("ch.unfollow")) { model.unfollow(c) }
                    } label: { Image(systemName: "ellipsis") }
                        .menuStyle(.button).buttonStyle(SoftButtonStyle(circle: true)).menuIndicator(.hidden).fixedSize()
                        .help(L("dl.more")).accessibilityLabel(L("dl.more"))
                }
                .padding(EdgeInsets(top: 30, leading: 28, bottom: 14, trailing: 28))
                if videos.isEmpty {
                    if model.channels.busy.contains(c.link) { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
                    else { ContentUnavailableView(L("ch.none"), systemImage: "play.rectangle").frame(maxHeight: .infinity) }
                } else {
                    VideoGrid(videos: videos, tail: model.older[c.link]?.tail) { model.more(of: c, again: $0) }
                }
            }
            .onChange(of: videos.first?.key) { _, _ in
                if model.subject == nil, let first = videos.first(where: { !$0.upcoming }) { model.offer(first) }
            }
        }
    }

    private func whole(_ c: Channel) -> some View {
        Button(L("ch.whole")) { model.openWhole(c) }.buttonStyle(LinkButtonStyle()).fixedSize()
    }

    private func auto(_ c: Channel) -> some View {
        Toggle(isOn: Binding(get: { c.auto }, set: { model.channels.setAuto(c.link, $0) })) {
            // In a narrow window it takes two lines; the name of the channel comes first.
            Text(L("ch.auto")).font(.callout).lineLimit(2).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true).frame(minWidth: 118, alignment: .trailing)
        }
            .toggleStyle(.switch).controlSize(.small).tint(Theme.brand)
            .help(L("ch.autoHelp", model.last.forTitle))
    }
}
