import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Look.key) private var look = Look.system
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        Group {
            if !model.tools.checked {
                ProgressView(L("setup.checking"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !model.tools.ready {
                SetupView()
            } else {
                MainView()
            }
        }
        .background(Theme.background)
        .ignoresSafeArea(.container, edges: .top)
        .tint(Theme.accent)
        .task { await model.refreshTools() }
        .onAppear {
            AppIcon.shared.startObserving()
            model.front = {
                NSApp.activate()
                if let w = model.watch.screen.home, w.isVisible || w.isMiniaturized { w.deminiaturize(nil); w.makeKeyAndOrderFront(nil) } else { openWindow(id: "main") }
            }
            look.apply()
        }
        .onChange(of: look) { _, new in new.apply() }
        .environment(\.layoutDirection, Localizer.shared.isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, Localizer.shared.locale)
        .alert(model.alert?.title ?? "", isPresented: Binding(get: { model.alert != nil },
                                                              set: { if !$0 { model.alert = nil } })) {
            Button(L("ok")) { model.alert = nil }
        } message: {
            Text(model.alert?.message ?? "")
        }
    }
}

/// Light, dark, or as the Mac is.
enum Look: String, CaseIterable {
    case system, light, dark
    static let key = "appearance"

    var title: String {
        switch self {
        case .system: L("look.system")
        case .light: L("look.light")
        case .dark: L("look.dark")
        }
    }

    @MainActor func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// Where the pages are, and where the page of the player has room for the picture.
struct Rooms: PreferenceKey {
    var pages: Anchor<CGRect>?
    var picture: Anchor<CGRect>?
    /// The search field above the player.
    var field: Anchor<CGRect>?
    static let defaultValue = Rooms()
    static func reduce(value: inout Rooms, nextValue: () -> Rooms) {
        let next = nextValue()
        value.pages = next.pages ?? value.pages
        value.picture = next.picture ?? value.picture
        value.field = next.field ?? value.field
    }
}

/// Three columns: where to go, what there is, and what to do with the one that is chosen.
/// In a narrow window the first becomes a row of signs and the last lies over the middle.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var width: CGFloat = 1240
    @State private var wasFull = false
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        @Bindable var model = model
        // Beside a wide picture there is no place for the side panel.
        let signs = width <= 960, over = width < 800 || (model.place == .watch && model.watch.habits.wide)
        let panel: CGFloat = over ? 320 : width <= 1180 ? 312 : 336
        HStack(spacing: 0) {
            Sidebar(signs: signs).frame(width: signs ? 64 : width <= 1180 ? 184 : 208)
            edge
            page
                // What doesn't fit is cut; it must never push the window wider.
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
                .transformAnchorPreference(key: Rooms.self, value: .bounds) { $0.pages = $1 }
                .overlay(alignment: .bottom) { Messages(pickBar: over && !model.panelOpen && (!model.picks.isEmpty || onList)) }
            if hasPanel, !over {
                edge
                Inspector().frame(width: panel)
            }
        }
        .overlayPreferenceValue(Rooms.self) { rooms in
            GeometryReader { all in
                player(rooms, in: all)
                offers(rooms, in: all)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .overlay(alignment: .trailing) {
            if hasPanel, over, model.panelOpen, !model.watch.full {
                ZStack(alignment: .trailing) {
                    Color.black.opacity(0.3).contentShape(Rectangle()).onTapGesture { model.panelOpen = false }
                        .accessibilityHidden(true)
                    Inspector(close: { model.panelOpen = false })
                        .frame(width: panel)
                        .background { Theme.panel.shadow(color: .black.opacity(0.3), radius: 24) }
                }
                .transition(still ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.panelOpen)
        .environment(\.panelIsOver, over)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onAppear { SmallWindow.shared.follow(model) }
        .onChange(of: model.watch.full) { _, full in fill(full) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { n in
            // Left with the green button or Mission Control.
            if model.watch.full, n.object as? NSWindow === model.watch.screen.home { wasFull = true; model.watch.full = false }
        }
        .background(Theme.background)
        .foregroundStyle(Theme.ink)
        .sheet(isPresented: $model.showSignIn) { SignInSheet() }
        .sheet(isPresented: $model.showFormats) { FormatsSheet() }
        .sheet(isPresented: $model.addingChannel) { AddChannelSheet() }
        .dropDestination(for: URL.self) { urls, _ in
            // Not a file, like one dragged out of the list.
            let links = urls.filter { !$0.isFileURL }.map(\.absoluteString)
            guard !links.isEmpty else { return false }
            model.open(links.joined(separator: " "))
            return true
        }
        .task {
            // What is new in the channels, now and every half an hour.
            while !Task.isCancelled {
                await model.lookAround()
                try? await Task.sleep(for: .seconds(1800))
            }
        }
    }

    private var edge: some View { Rectangle().fill(Theme.line).frame(width: 1) }

    @ViewBuilder private var page: some View {
        switch model.place {
        case .home: HomePage()
        case .downloads: DownloadsPage()
        case .library: LibraryPage()
        case .settings: SettingsPage()
        case .channel(let link): ChannelPage(link: link).id(link)
        case .watch: WatchPage()
        }
    }

    /// The one player: on its page, small in the corner of every other page, or over everything.
    @ViewBuilder private func player(_ rooms: Rooms, in all: GeometryProxy) -> some View {
        if model.watch.item != nil, !model.watch.out {
            let mode: PlayerBox.Mode = model.watch.full ? .full : model.place == .watch ? .page : .corner
            let small = CGSize(width: 264, height: 149)
            let middle = rooms.pages.map { all[$0] } ?? CGRect(origin: .zero, size: all.size)
            let place = switch mode {
            case .full: CGRect(origin: .zero, size: all.size)
            case .page: rooms.picture.map { all[$0] } ?? .zero
            case .corner, .small: CGRect(x: middle.maxX - small.width - 16, y: middle.maxY - small.height - 16, width: small.width, height: small.height)
            }
            PlayerBox(mode: mode)
                .frame(width: max(place.width, 1), height: max(place.height, 1))
                .position(x: place.midX, y: place.midY)
        }
    }

    /// What the field above the player offers: over the picture, which lies over the page.
    @ViewBuilder private func offers(_ rooms: Rooms, in all: GeometryProxy) -> some View {
        if model.place == .watch, !model.watch.full, model.suggest.isOpen, !model.suggest.isEmpty, let field = rooms.field.map({ all[$0] }) {
            let top = field.maxY + 7, wide = max(field.width, 340)
            ZStack(alignment: .topLeading) {
                Button { model.suggest.close(settled: model.watchWords) } label: { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityHidden(true)
                SuggestionList(room: all.size.height - top - 14).environment(\.layoutDirection, direction)
                    .frame(width: wide).offset(x: min(field.minX, all.size.width - wide - 12))
            }
            .padding(.top, top)
        }
    }

    /// The window itself fills the screen, unless it did so before.
    private func fill(_ full: Bool) {
        guard let window = model.watch.screen.home else { return }
        let isFull = window.styleMask.contains(.fullScreen)
        if full { wasFull = isFull; if !isFull { window.toggleFullScreen(nil) } }
        else if isFull, !wasFull { window.toggleFullScreen(nil) }
    }

    private var onList: Bool { model.place == .home && model.isList }

    private var hasPanel: Bool {
        switch model.place {
        case .downloads: true
        case .settings: false
        case .library: model.chosenFile != nil
        case .home, .channel: !model.picks.isEmpty || model.subject != nil || onList
        case .watch: model.watch.item?.file != nil || model.subject != nil
        }
    }
}

extension EnvironmentValues {
    /// The side panel lies over the page and has to be called.
    @Entry var panelIsOver = false
    /// Where there is little height, rows stand closer.
    @Entry var panelHeight: CGFloat = 820
}

/// A short word about what has just happened, and the last minute before the Mac goes to sleep.
private struct Messages: View {
    @Environment(AppModel.self) private var model
    /// Where the side panel is hidden, this leads to it once videos are ticked.
    let pickBar: Bool

    var body: some View {
        VStack(spacing: 8) {
            if let text = model.toast {
                Text(text)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(Color(hex: 0x1B1820).opacity(0.94), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
            if pickBar {
                let n = model.picks.isEmpty ? model.chosenCount ?? 0 : model.picks.count
                Button { model.panelOpen = true } label: { Label(L("sel.count", "\(n)"), systemImage: "arrow.down.to.line") }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(n == 0)
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
            }
            if let bye = model.goodbye {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("notif.allDone")).font(.headline)
                        HStack(spacing: 5) {
                            Text(bye.what == .sleep ? L("bye.sleep") : L("bye.quit"))
                            Text(timerInterval: min(Date(), bye.at)...bye.at, countsDown: true).monospacedDigit()
                        }
                        .font(.callout).foregroundStyle(Theme.dim)
                    }
                    Button(L("bye.stay")) { model.stay() }.buttonStyle(PrimaryButtonStyle(height: 34))
                }
                .padding(14)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
                .shadow(color: .black.opacity(0.18), radius: 16, y: 5)
            }
        }
        .padding(18)
        .animation(.easeOut(duration: 0.18), value: model.toast)
    }
}

/// Where to go, the channels, and what is being downloaded right now.
struct Sidebar: View {
    @Environment(AppModel.self) private var model
    /// Only the signs, no words.
    var signs = false

    var body: some View {
        let dm = model.downloads
        VStack(alignment: signs ? .center : .leading, spacing: 2) {
            row(.home, "house", L("nav.home"), here: model.shelf == nil && !subscriptionIsOpen)
            row(.downloads, "arrow.down.circle", L("downloads"), count: dm.open.count)
            row(.library, "square.grid.2x2", L("nav.library"), count: model.fresh, lit: true)
            HStack {
                if !signs { Text(L("nav.channels")).font(.caption.weight(.semibold)).foregroundStyle(Theme.dim) }
                Spacer(minLength: 0)
                Button { model.addingChannel = true } label: {
                    Image(systemName: "plus").font(.callout.weight(.medium)).frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.dim)
                .help(L("ch.add")).accessibilityLabel(L("ch.add"))
                if signs { Spacer(minLength: 0) }
            }
            .padding(.leading, signs ? 0 : 10).padding(.trailing, signs ? 0 : 6)
            .padding(.top, 14)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(model.channels.all) { ChannelRow(channel: $0, signs: signs) }
                    AccountRows(signs: signs)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)
            .frame(maxHeight: .infinity)
            if dm.activeCount > 0 { Activity(signs: signs).padding(.vertical, 6) }
            row(.settings, "gearshape", L("tab.settings"))
                .keyboardShortcut(",", modifiers: .command)
        }
        .padding(.horizontal, 10)
        .padding(.top, 46)
        .padding(.bottom, 12)
        .frame(maxHeight: .infinity)
        .background(Theme.side)
    }

    private var subscriptionIsOpen: Bool { model.account.signedIn && model.subscriptions.channels.contains { model.isShown($0) && model.channels[$0.link] == nil } }

    private func row(_ place: AppModel.Place, _ icon: String, _ name: String, count: Int = 0, lit: Bool = false, here: Bool = true) -> some View {
        SideRow(on: here && model.isAt(place), signs: signs, name: name, count: count, lit: lit) { model.go(place) } icon: {
            Image(systemName: icon).foregroundStyle(Theme.accent).font(.system(size: 14, weight: .medium)).frame(width: 18)
        }
    }
}

/// What the signed-in YouTube account has: its lists and the channels it is subscribed to.
private struct AccountRows: View {
    @Environment(AppModel.self) private var model
    let signs: Bool

    var body: some View {
        if model.account.signedIn {
            head("YouTube")
            if model.accountIsLost {
                SideRow(on: false, signs: signs, name: L("acc.signIn")) { model.showSignIn = true } icon: { sign("exclamationmark.triangle.fill", Theme.warn) }
                    .help(L("acc.again"))
            }
            ForEach(Shelf.own) { s in
                SideRow(on: model.shelf == s, signs: signs, name: s.title) { model.open(s) } icon: { sign(s.icon, Theme.accent) }
            }
            // The ones that are followed here stand above already.
            let mine = model.subscriptions.channels.filter { model.channels[$0.link] == nil }
            if !mine.isEmpty {
                head(L("yt.subs"))
                ForEach(mine) { c in
                    SideRow(on: model.isShown(c), signs: signs, name: c.name) { model.visit(c) } icon: { Portrait(channel: c, size: 22) }
                        .contextMenu {
                            Button(L("ch.follow")) { model.follow(c) }
                            Button(L("ch.whole")) { model.openWhole(c) }
                            LinkOutside(link: c.link)
                        }
                }
            }
        } else {
            if !model.channels.all.isEmpty { Color.clear.frame(height: 6) }
            SideRow(on: false, signs: signs, name: L("acc.signIn")) { model.showSignIn = true } icon: { sign("person.crop.circle", Theme.accent) }
                .help(L("first.accountText"))
        }
    }

    private struct LinkOutside: View {
        let link: String
        var body: some View { Button(LinkMenu.outside(link)) { LinkMenu.show(link) } }
    }

    private func sign(_ icon: String, _ color: Color) -> some View {
        Image(systemName: icon).foregroundStyle(color).font(.system(size: 13, weight: .medium)).frame(width: 22)
    }

    @ViewBuilder private func head(_ name: String) -> some View {
        if signs {
            Rectangle().fill(Theme.line).frame(width: 28, height: 1).padding(.vertical, 6)
        } else {
            Text(name).font(.caption.weight(.semibold)).foregroundStyle(Theme.dim).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 10).padding(.top, 14).padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

private struct SideRow<Icon: View>: View {
    let on: Bool
    let signs: Bool
    let name: String
    var count = 0
    /// What is new, in the main colour.
    var lit = false
    let action: () -> Void
    @ViewBuilder let icon: Icon
    @State private var over = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon
                if !signs {
                    Text(name).fontWeight(on ? .semibold : .regular).lineLimit(1)
                    Spacer(minLength: 4)
                    if count > 0 {
                        Text("\(count)").font(.caption.weight(lit ? .bold : .medium)).monospacedDigit().foregroundStyle(lit ? Theme.accent : Theme.dim)
                    }
                }
            }
            .padding(.horizontal, signs ? 0 : 10)
            .frame(maxWidth: .infinity, minHeight: 34)
            .overlay(alignment: .topTrailing) {
                if signs, count > 0 {
                    Text(count > 99 ? "99+" : "\(count)").font(.system(size: 9, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 4).frame(minWidth: 15, minHeight: 15)
                        .background(Theme.brand, in: Capsule())
                        .offset(x: -3, y: 2)
                }
            }
            .background(on ? Theme.ink.opacity(0.11) : over ? Theme.ink.opacity(0.055) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .help(signs ? name : "")
        .accessibilityLabel(count > 0 ? "\(name), \(count)" : name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct ChannelRow: View {
    @Environment(AppModel.self) private var model
    let channel: Channel
    let signs: Bool

    var body: some View {
        let place = AppModel.Place.channel(channel.link)
        SideRow(on: model.isAt(place), signs: signs, name: channel.name, count: channel.fresh.count, lit: true) { model.go(place) } icon: {
            Portrait(channel: channel, size: 22)
        }
        .contextMenu {
            Button(L("ch.whole")) { model.openWhole(channel) }
            Button(L("ch.browser")) { if let u = URL(string: channel.link) { NSWorkspace.shared.open(u) } }
            Divider()
            Button(L("ch.unfollow")) { model.unfollow(channel) }
        }
    }
}

/// A channel's round picture, or its first letter.
struct Portrait: View {
    let channel: Channel
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            Circle().fill(Theme.raised)
            Text(channel.name.prefix(1).uppercased()).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(Theme.dim)
            if channel.picture != nil { Thumbnail(url: channel.picture, cornerRadius: size / 2, maxPixel: 160, blank: true) }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// What is being downloaded, on every page.
private struct Activity: View {
    @Environment(AppModel.self) private var model
    let signs: Bool

    var body: some View {
        let running = model.downloads.tasks.filter(\.isActive)
        let part = running.isEmpty ? 0 : running.map { $0.indeterminate ? 0 : $0.progress }.reduce(0, +) / Double(running.count)
        Button { model.go(.downloads) } label: {
            VStack(alignment: .leading, spacing: 7) {
                if !signs { Text(L("side.running", "\(running.count)")).font(.caption.weight(.semibold)).lineLimit(1) }
                LoadBar(value: part, height: 6)
            }
            .padding(signs ? 6 : 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.ink.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L("side.running", "\(running.count)"))
        .accessibilityLabel(L("side.running", "\(running.count)"))
        .accessibilityValue("\(Int(part * 100))%")
    }
}
