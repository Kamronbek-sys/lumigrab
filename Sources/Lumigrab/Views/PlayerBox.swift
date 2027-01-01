import AppKit
import SwiftUI

/// There is one picture, and two windows it can be in: the one that shows it last has it.
private struct ScreenView: NSViewRepresentable {
    let screen: Screen
    let isHome: Bool

    final class Holder: NSView {
        var screen: Screen?
        var isHome = false
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); take() }
        func take() {
            guard let window, let screen else { return }
            if isHome { screen.home = window }
            guard screen.superview !== self else { return }
            screen.frame = bounds
            screen.autoresizingMask = [.width, .height]
            addSubview(screen)
        }
    }
    func makeNSView(context: Context) -> Holder {
        let h = Holder()
        h.screen = screen
        h.isHome = isHome
        return h
    }
    func updateNSView(_ h: Holder, context: Context) {}
    static func dismantleNSView(_ h: Holder, coordinator: ()) {
        if let s = h.screen, s.superview === h { s.removeFromSuperview() }
        h.screen = nil
    }
}

/// The colours over a picture: the same in the light and in the dark.
enum Night {
    static let sheet = Color(hex: 0x1B1820)
    static let accent = Color(hex: 0xFF7BA3)
    static let brand = Color(hex: 0xD31A59)
}

/// The player itself: the picture and everything that lies over it. There is only one; it moves between its page, the corner, the whole screen and a small window.
struct PlayerBox: View {
    enum Mode { case page, corner, full, small }
    let mode: Mode
    /// Open from the beginning, for the pictures in the tests.
    static var opened: PlayerMenu.Page?
    static var keysOpened = false

    var body: some View {
        // Asked for while it is laid out, not told afterwards: macOS leaves such news out when a size changes several times in one frame,
        // and then the menu would be made for a picture of the size before.
        GeometryReader { Player(mode: mode, size: $0.size) }
    }
}

private struct Player: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken
    let mode: PlayerBox.Mode
    let size: CGSize
    @State private var awake = true
    @State private var over = false
    @State private var rest: Task<Void, Never>?
    @State private var page = PlayerBox.opened
    @State private var holds = false
    /// The list of keys lies over the picture.
    @State private var keys = PlayerBox.keysOpened
    /// The picture is held down.
    @State private var press: Task<Void, Never>?
    @State private var letGo = Date.distantPast
    @State private var flash: Watch.Flash?
    @State private var monitor: Any?

    private var w: Watch { model.watch }
    private var failure: String? { if case .failed(let t) = w.phase { t } else { nil } }
    private var shown: Bool { awake || spoken || !w.wants || w.ended || page != nil || holds || keys }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: mode == .full || (mode == .page && w.habits.wide) ? 0 : 12, style: .continuous)
        ZStack {
            Color.black
            if w.item?.file?.isMusic == true || !w.hasPicture { Music(item: w.item) }
            ScreenView(screen: w.screen, isHome: mode != .small).allowsHitTesting(false).accessibilityHidden(true)
            if w.phase == .asking, w.time == 0, let cover = w.item?.cover {
                Thumbnail(url: cover, cornerRadius: 0, maxPixel: 1100, blank: true).aspectRatio(16 / 9, contentMode: .fit).opacity(0.45)
            }
            switch mode {
            case .corner: corner
            case .small: small
            case .page, .full: large
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .clipShape(shape)
        .overlay { if mode == .corner || mode == .small { shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.5).allowsHitTesting(false) } }
        .shadow(color: .black.opacity(mode == .corner ? 0.35 : 0), radius: 14, y: 5)
        .onContinuousHover { phase in
            if case .active = phase { over = true; wake() } else { over = false; sleepSoon(0.4) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("watch.player"))
        .onAppear { listen(); wake() }
        .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; rest?.cancel() }
        .onChange(of: mode) { _, _ in page = nil; wake() }
        .onChange(of: w.item?.key) { _, _ in page = nil; wake() }
        .task(id: w.flash?.id) {
            guard let f = w.flash else { return }
            flash = f
            wake()
            try? await Task.sleep(for: .milliseconds(650))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.25)) { flash = nil } }
        }
    }

    // MARK: On its page and on the whole screen

    @ViewBuilder private var large: some View {
        // One click stops and goes on, two fill the screen.
        Button {
            // Nobody types into the search field any more: the keys are for the player again.
            w.screen.home?.makeFirstResponder(nil)
            // Let go after it was held: that was no click.
            if w.hurries || Date().timeIntervalSince(letGo) < 0.3 { return }
            if page != nil || keys { page = nil; keys = false; return }
            w.toggle()
            if NSApp.currentEvent?.clickCount == 2 { w.full.toggle() }
        } label: { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(HoldStyle(held: held))
            .contextMenu { PictureMenu { page = nil; keys = true } }
            .accessibilityHidden(true)
        words(bar: 76)
        if let failure { Broken(text: failure) }
        else if w.nextIn != nil, let next = w.next { NextCard(next: next, small: size.height < 300) }
        else if w.phase == .asking || w.waits { ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false) }
        if let flash { Sign(flash: flash).transition(.opacity) }
        if w.hurries { Hurry() }
        if failure == nil {
            ControlBar(page: $page, holds: $holds, full: mode == .full, width: size.width)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .opacity(shown && !keys ? 1 : 0)
                .allowsHitTesting(shown && !keys)
                .animation(.easeOut(duration: 0.18), value: shown)
        }
        if mode == .full, let title = w.item?.title {
            Text(title).font(.title2.weight(.semibold)).lineLimit(1)
                .padding(EdgeInsets(top: 26, leading: 30, bottom: 60, trailing: 30))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom))
                .frame(maxHeight: .infinity, alignment: .top)
                .opacity(shown ? 1 : 0)
                .animation(.easeOut(duration: 0.18), value: shown)
                .allowsHitTesting(false)
        }
        if keys { KeyList { keys = false } }
        if let open = page {
            PlayerMenu(page: open, go: { page = $0 }, room: size.height - 84)
                .padding(EdgeInsets(top: 12, leading: 12, bottom: 62, trailing: 12))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .transition(.opacity)
        }
    }

    /// What is said now. `bar`: how much room the buttons need while they are there.
    @ViewBuilder private func words(bar: CGFloat) -> some View {
        if let line = w.line {
            Text(line)
                .font(.system(size: min(max(size.height * 0.044, 13), 40) * w.habits.letters, weight: .medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .padding(.horizontal, size.width * 0.06)
                .padding(.bottom, shown ? bar : max(size.height * 0.05, 10))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .animation(still ? nil : .easeOut(duration: 0.18), value: shown)
                .allowsHitTesting(false)
        }
    }

    private func held(_ down: Bool) {
        press?.cancel()
        if down {
            press = Task {
                try? await Task.sleep(for: .milliseconds(450))
                if !Task.isCancelled, page == nil, !keys { w.hurry(true) }
            }
        } else if w.hurries {
            letGo = Date()
            w.hurry(false)
        }
    }

    // MARK: In a window of its own

    @ViewBuilder private var small: some View {
        MoveArea { model.showWatch() }.accessibilityHidden(true)
        if w.nextIn != nil, let next = w.next { NextCard(next: next, small: true) }
        else if let failure {
            VStack(spacing: 10) {
                Text(failure.components(separatedBy: "\n\n")[0]).font(.callout.weight(.medium)).multilineTextAlignment(.center).lineLimit(3).help(failure)
                Button(L("watch.show")) { model.showWatch() }.buttonStyle(PrimaryButtonStyle(height: 30))
            }
            .padding(.horizontal, 24)
        } else if w.phase == .asking || w.waits { ProgressView().tint(.white).allowsHitTesting(false) }
        if let flash, !shown { Sign(flash: flash).transition(.opacity) }
        ZStack {
            LinearGradient(colors: [.black.opacity(0.5), .black.opacity(0.12), .black.opacity(0.62)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            HStack {
                Glyph(icon: "xmark", name: L("watch.close"), size: 28, back: true) { w.close() }
                Spacer()
                Glyph(icon: "pip.exit", name: L("watch.show") + " (I)", size: 28, back: true) { model.showWatch() }
            }
            .padding(8)
            .frame(maxHeight: .infinity, alignment: .top)
            if failure == nil, w.nextIn == nil {
                HStack(spacing: size.width < 280 ? 8 : 16) {
                    if !w.live { Glyph(icon: "gobackward.10", name: L("watch.back10") + " (J)", size: 34, back: true) { w.skip(-10) } }
                    Glyph(icon: w.ended ? "arrow.counterclockwise" : w.wants ? "pause.fill" : "play.fill", name: L(w.wants && !w.ended ? "pause" : "lib.play") + " (K)", size: 44, back: true) { w.toggle() }
                    if !w.live { Glyph(icon: "goforward.10", name: L("watch.on10") + " (L)", size: 34, back: true) { w.skip(10) } }
                }
                if !w.live, w.length > 0 {
                    TimeLine(holds: $holds, plain: true).padding(.horizontal, 12).padding(.bottom, 5)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(shown)
        .animation(.easeOut(duration: 0.18), value: shown)
        words(bar: 27)
    }

    // MARK: In the corner

    private var corner: some View {
        ZStack {
            Button { model.showWatch() } label: { Color.black.opacity(over ? 0.42 : 0.001).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel(L("watch.show"))
            if over || !w.wants || w.ended || failure != nil {
                HStack(spacing: 10) {
                    Glyph(icon: w.ended ? "arrow.counterclockwise" : w.wants ? "pause.fill" : "play.fill", name: L(w.wants && !w.ended ? "pause" : "lib.play"), size: 40, back: true) { w.toggle() }
                    if over, w.next != nil { Glyph(icon: "forward.end.fill", name: L("watch.next"), size: 32, back: true) { w.playNext() } }
                }
            } else if w.waits || w.phase == .asking {
                ProgressView().controlSize(.small).tint(.white).allowsHitTesting(false)
            }
            Glyph(icon: "xmark", name: L("close"), size: 26, back: true) { w.close() }
                .opacity(over ? 1 : 0)
                .padding(7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            if !w.live, w.length > 0 {
                Rectangle().fill(Night.brand).frame(width: size.width * min(w.time / w.length, 1), height: 3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: The mouse and the keys

    private func wake() {
        if !awake { awake = true }
        sleepSoon(2.6)
    }

    private func sleepSoon(_ seconds: Double) {
        rest?.cancel()
        rest = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            awake = false
            if mode == .full, w.wants, page == nil { NSCursor.setHiddenUntilMouseMoves(true) }
        }
    }

    private func listen() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // The box is asked for its mode at the moment of the key, not at the moment of listening.
            MainActor.assumeIsolated { PlayerKeys.take(event, model) { code, shift in
                if code == 53, page != nil || keys { page = nil; keys = false; return true }
                // The question mark: what else there is.
                if code == 44, shift, mode != .small { page = nil; keys.toggle(); wake(); return true }
                return false
            } } ? nil : event
        }
    }
}

/// Which key presses are meant for the player.
@MainActor enum PlayerKeys {
    /// A key that is held repeats itself: only these mean more by that.
    private static let repeats: Set<UInt16> = [38, 37, 123, 124, 125, 126, 43, 47]

    static func take(_ event: NSEvent, _ model: AppModel, first: (UInt16, Bool) -> Bool) -> Bool {
        let w = model.watch
        guard let window = event.window, window.attachedSheet == nil, event.modifierFlags.intersection([.command, .control, .option]).isEmpty, !(window.firstResponder is NSText) else { return false }
        // In the small window all keys are for the player; in the app's own only while its page is there.
        guard (w.out && window === w.screen.window) || ((model.place == .watch || w.full) && window === w.screen.home) else { return false }
        let shift = event.modifierFlags.contains(.shift)
        if event.isARepeat, !repeats.contains(event.keyCode) { return true }
        if first(event.keyCode, shift) { return true }
        // [ and ]: the part to download.
        if [33, 30].contains(event.keyCode), !shift, model.marksParts { model.markPart(end: event.keyCode == 30); return true }
        return w.key(event.keyCode, shift: shift)
    }
}

/// Under the right mouse button.
private struct PictureMenu: View {
    @Environment(AppModel.self) private var model
    let keys: () -> Void

    var body: some View {
        let w = model.watch
        Toggle(L("watch.loop"), isOn: Binding(get: { w.loops }, set: { w.loops = $0 })).disabled(w.live)
        Button(L("watch.small")) { w.out = true }
        Divider()
        Button(L("watch.still")) { Task { await model.savePicture() } }.disabled(!w.hasPicture || w.phase != .ready)
        if w.item?.video != nil { Button(L("watch.copyAt")) { model.copyMoment() } }
        if model.marksParts {
            Divider()
            Button(L("watch.partFrom")) { model.markPart(end: false) }
            Button(L("watch.partTo")) { model.markPart(end: true) }
        }
        Divider()
        Button(L("watch.keys")) { keys() }
    }
}

/// The keys, all at once.
private struct KeyList: View {
    let close: () -> Void

    var body: some View {
        let left: [(String, String)] = [("K", L("watch.k.play")), ("←  →", L("watch.k.sec", "5")), ("J  L", L("watch.k.sec", "10")), ("0 … 9", L("watch.k.part")), (",  .", L("watch.k.frame")), ("⇧N  ⇧P", L("watch.k.next")),
                                       ("⇧<  ⇧>", L("watch.speed")), ("[  ]", L("watch.k.clip"))]
        let right: [(String, String)] = [("↑  ↓", L("watch.volume")), ("M", L("watch.mute")), ("C", L("subtitles")), ("−  =", L("watch.letters")), ("I", L("watch.small")), ("T", L("watch.wide")), ("F", L("watch.full")), ("?", L("watch.keys"))]
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L("watch.keys")).font(.system(size: 14, weight: .bold))
                Spacer()
                Glyph(icon: "xmark", name: L("close"), size: 26, action: close)
            }
            HStack(alignment: .top, spacing: 18) { column(left); column(right) }
            Text(L("watch.k.hold")).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
        }
        .padding(EdgeInsets(top: 10, leading: 16, bottom: 13, trailing: 12))
        .frame(maxWidth: 540)
        .background(Night.sheet.opacity(0.96), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.13), lineWidth: 0.5))
        .padding(12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("watch.keys"))
    }

    private func column(_ all: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(all, id: \.0) { key, what in
                HStack(spacing: 9) {
                    Text(key).font(.system(size: 11, weight: .bold, design: .rounded)).lineLimit(1).fixedSize()
                        .frame(width: 58, height: 20)
                        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    Text(what).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Twice as fast, as long as the picture is held.
private struct Hurry: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Label(Watch.speedName(max(model.watch.speed, 2)), systemImage: "forward.fill")
            .font(.callout.weight(.bold)).padding(.horizontal, 13).padding(.vertical, 6)
            .background(.black.opacity(0.66), in: Capsule())
            .frame(maxHeight: .infinity, alignment: .top).padding(.top, 16)
            .allowsHitTesting(false)
    }
}

/// Looks the same when it is pressed, and tells for how long it is.
private struct HoldStyle: ButtonStyle {
    let held: (Bool) -> Void
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onChange(of: configuration.isPressed) { _, down in held(down) }
    }
}

/// Pressed or not, it looks the same.
struct StillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// A sign that can be pressed, over the picture.
struct Glyph: View {
    let icon: String
    let name: String
    var size: CGFloat = 34
    var back = false
    var on = false
    let action: () -> Void
    @State private var over = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.44, weight: .semibold))
                .frame(width: size, height: size)
                .background(back ? .black.opacity(over ? 0.78 : 0.55) : .white.opacity(over ? 0.18 : 0), in: Circle())
                .overlay(alignment: .bottom) { if on { Capsule().fill(Night.brand).frame(width: size * 0.5, height: 3).offset(y: -1) } }
                .opacity(isEnabled ? 1 : 0.35)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .help(name).accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What a key has just done.
private struct Sign: View {
    let flash: Watch.Flash
    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: flash.icon).font(.system(size: 25, weight: .semibold))
            if let t = flash.text { Text(t).font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1) }
        }
        .padding(16)
        .frame(minWidth: 74, minHeight: 74)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The cover of a video, or the picture of a file.
struct ItemPicture: View {
    let item: Watch.Item
    let cornerRadius: CGFloat
    let maxPixel: Int
    var body: some View {
        if let file = item.file { FilePicture(file: file, cornerRadius: cornerRadius, maxPixel: maxPixel) }
        else { Thumbnail(url: item.cover, cornerRadius: cornerRadius, maxPixel: maxPixel) }
    }
}

/// How much of a video has been seen: a line along the lower edge of its picture.
struct SeenLine: View {
    @Environment(AppModel.self) private var model
    let place: String
    var body: some View {
        if let share = model.watch.places.share(place), share > 0 {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.black.opacity(0.55))
                    Rectangle().fill(Night.brand).frame(width: max(g.size.width * min(share, 1), 4))
                }
                .frame(height: 4).frame(maxHeight: .infinity, alignment: .bottom)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

extension AppModel {
    /// The same for VoiceOver.
    func seen(_ place: String) -> String {
        watch.places.share(place).map { $0 >= 1 ? L("watch.seen") : $0 > 0 ? L("watch.seenPart", "\(Int($0 * 100))%") : "" } ?? ""
    }
}

/// Only sound: the cover on the app's needlework.
private struct Music: View {
    let item: Watch.Item?
    var body: some View {
        ZStack {
            SuzaniFill()
            Group {
                if let item { ItemPicture(item: item, cornerRadius: 12, maxPixel: 560) }
            }
            .aspectRatio(1, contentMode: .fit)
            .padding(.vertical, 40)
            .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
        }
    }
}

/// It couldn't be played: why, and what to do.
private struct Broken: View {
    @Environment(AppModel.self) private var model
    let text: String

    var body: some View {
        let parts = text.components(separatedBy: "\n\n"), account = YTDLP.wantsCookies(text), saved = model.watch.item?.video.flatMap(model.saved)
        VStack(spacing: 14) {
            Text(parts[0]).font(.body.weight(.medium)).multilineTextAlignment(.center).lineLimit(5).textSelection(.enabled)
                .help(text)
            // What is on this Mac already needs neither the site nor a sign-in.
            if let saved { Button { model.play(saved, here: true) } label: { Label(L("watch.playSaved"), systemImage: "play.fill") }.buttonStyle(PrimaryButtonStyle(height: 34)) }
            HStack(spacing: 10) {
                if account { Button(L("acc.signIn")) { model.showSignIn = true }.buttonStyle(PrimaryButtonStyle(height: 34)) }
                if let f = model.watch.item?.file {
                    Button(L("lib.other")) { NSWorkspace.shared.open(f.url) }.buttonStyle(PrimaryButtonStyle(height: 34))
                } else {
                    if account { Button { model.watch.retry() } label: { Label(L("retry"), systemImage: "arrow.clockwise") }.buttonStyle(SoftButtonStyle()) }
                    else { Button { model.watch.retry() } label: { Label(L("retry"), systemImage: "arrow.clockwise") }.buttonStyle(PrimaryButtonStyle(height: 34)) }
                    if !account, let link = model.watch.item?.video?.link, let u = URL(string: link) {
                        Button(L("ch.browser")) { NSWorkspace.shared.open(u) }.buttonStyle(SoftButtonStyle())
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: 430)
        .background(Night.sheet.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(16)
    }
}

/// The next video begins in some seconds, unless the user says no.
private struct NextCard: View {
    @Environment(AppModel.self) private var model
    let next: Watch.Item
    let small: Bool

    var body: some View {
        let n = model.watch.nextIn ?? 0
        VStack(spacing: 12) {
            Text(L("watch.nextIn", "\(n)")).font(.callout.weight(.medium)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
            if !small { ItemPicture(item: next, cornerRadius: 9, maxPixel: 480).frame(width: 208, height: 117) }
            Text(next.title).font(.body.weight(.semibold)).lineLimit(small ? 1 : 2).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button(L("cancel")) { model.watch.cancelNext() }.buttonStyle(SoftButtonStyle())
                Button(L("watch.now")) { model.watch.playNext() }.buttonStyle(PrimaryButtonStyle(height: 32))
            }
        }
        .padding(18)
        .frame(width: 270)
        .background(Night.sheet.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Below the picture: how far it is, and what can be pressed.
private struct ControlBar: View {
    @Environment(AppModel.self) private var model
    @Binding var page: PlayerMenu.Page?
    @Binding var holds: Bool
    let full: Bool
    let width: CGFloat
    @State private var overSound = false

    var body: some View {
        let w = model.watch, narrow = width < 520
        VStack(spacing: 3) {
            if !w.live { TimeLine(holds: $holds).padding(.horizontal, 2) }
            HStack(spacing: narrow ? 0 : 2) {
                Glyph(icon: w.ended ? "arrow.counterclockwise" : w.wants ? "pause.fill" : "play.fill", name: L(w.wants && !w.ended ? "pause" : "lib.play") + " (K)", size: 38) { w.toggle() }
                if w.next != nil { Glyph(icon: "forward.end.fill", name: L("watch.next") + " (⇧N)") { w.playNext() } }
                sound(w)
                Clock().padding(.leading, 6)
                Spacer(minLength: 6)
                if !w.list.isEmpty { AutoNext() }
                Glyph(icon: w.words == nil ? "captions.bubble" : "captions.bubble.fill", name: L("subtitles") + " (C)", on: w.words != nil) { w.toggleWords() }
                    .disabled(w.tracks.isEmpty && w.source?.translations.isEmpty != false)
                Glyph(icon: "gearshape.fill", name: L("watch.settings"), on: page != nil) { page = page == nil ? .all : nil }
                    .overlay(alignment: .topTrailing) { badge(w).offset(x: 5, y: 2).allowsHitTesting(false).accessibilityHidden(true) }
                    .padding(.trailing, w.res >= 720 ? 5 : 0)
                Glyph(icon: "pip.enter", name: L("watch.small") + " (I)") { w.out = true }
                if !full { Glyph(icon: w.habits.wide ? "rectangle.inset.filled" : "rectangle", name: L("watch.wide") + " (T)", on: false) { w.habits.wide.toggle() } }
                Glyph(icon: full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", name: L("watch.full") + " (F)") { w.full.toggle() }
            }
            .disabled(w.phase == .asking && w.time == 0)
        }
        .padding(EdgeInsets(top: 44, leading: full ? 24 : 10, bottom: full ? 16 : 6, trailing: full ? 24 : 10))
        .background { LinearGradient(colors: [.clear, .black.opacity(0.42), .black.opacity(0.78)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false) }
    }

    @ViewBuilder private func badge(_ w: Watch) -> some View {
        if w.hdr { HDRBadge(size: 6.5) }
        else if w.res >= 720 {
            Text(w.res >= 2160 ? "4K" : "HD").font(.system(size: 7, weight: .heavy, design: .rounded))
                .padding(.horizontal, 3.5).padding(.vertical, 1.5).background(Night.brand, in: Capsule())
        }
    }

    private func sound(_ w: Watch) -> some View {
        let v = w.habits.muted ? 0 : w.habits.volume
        return HStack(spacing: 2) {
            Glyph(icon: v == 0 ? "speaker.slash.fill" : v < 0.4 ? "speaker.wave.1.fill" : "speaker.wave.2.fill", name: L("watch.mute") + " (M)") { w.mute() }
            if overSound {
                VolumeLine(value: v) { w.setVolume($0) }.frame(width: 62, height: 34).padding(.trailing, 6).transition(.opacity)
            }
        }
        .onHover { over in withAnimation(.easeOut(duration: 0.15)) { overSound = over } }
    }
}

private struct VolumeLine: View {
    let value: Double
    let set: (Double) -> Void

    var body: some View {
        GeometryReader { g in
            let x = g.size.width * value
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.3)).frame(height: 4)
                Capsule().fill(.white).frame(width: max(x, 0), height: 4)
                Circle().fill(.white).frame(width: 12, height: 12).offset(x: min(max(x - 6, 0), g.size.width - 12))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { set($0.location.x / g.size.width) })
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(L("watch.volume"))
        .accessibilityValue("\(Int(value * 100))%")
        .accessibilityAdjustableAction { set(value + ($0 == .increment ? 0.1 : -0.1)) }
    }
}

/// "3:12 / 25:41", and the chapter it is in.
private struct Clock: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let w = model.watch
        if w.live {
            Text(L("watch.live")).font(.caption.weight(.heavy)).padding(.horizontal, 7).padding(.vertical, 3)
                .background(Night.brand, in: RoundedRectangle(cornerRadius: 5, style: .continuous)).fixedSize()
        } else if w.length > 0 {
            HStack(spacing: 8) {
                let now = w.habits.left ? "−" + ClipTime.text(max(w.length - w.time, 0).rounded(.up)) : ClipTime.text(w.time.rounded(.down))
                Button { w.habits.left.toggle() } label: { Text("\(now) / \(ClipTime.text(w.length.rounded(.down)))").monospacedDigit().fixedSize().contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(L("watch.left"))
                if let c = w.chapter { Text(c.title).foregroundStyle(.white.opacity(0.75)).lineLimit(1).truncationMode(.tail).help(c.title) }
            }
            .font(.system(size: 12.5, weight: .medium))
        }
    }
}

/// Goes on with the next video by itself, or not.
private struct AutoNext: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let on = model.watch.habits.next
        Button { model.watch.habits.next.toggle() } label: {
            Capsule().fill(.white.opacity(on ? 0.42 : 0.24)).frame(width: 34, height: 13)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(on ? .white : Color(white: 0.72)).frame(width: 19, height: 19)
                        .overlay { Image(systemName: on ? "play.fill" : "pause.fill").font(.system(size: 8, weight: .black)).foregroundStyle(on ? Night.brand : .black.opacity(0.75)) }
                }
                .frame(width: 44, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: on)
        .help(L("watch.auto")).accessibilityLabel(L("watch.auto"))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The time line: what has been seen is in the app's colour, what is loaded is lighter, chapters are gaps. Over a point it shows the picture from there.
struct TimeLine: View {
    @Environment(AppModel.self) private var model
    @Binding var holds: Bool
    /// In the small window: no pictures over it, only the time.
    var plain = false
    /// For the pictures in the tests: where the mouse is.
    static var pointed: CGFloat?
    @State private var at = TimeLine.pointed
    @State private var pulled: Double?

    var body: some View {
        GeometryReader { g in
            let w = model.watch, all = max(w.length, 0.1), width = g.size.width
            let now = pulled ?? w.time, thick: CGFloat = at == nil && pulled == nil ? 4 : 7
            let x = width * min(now / all, 1)
            ZStack(alignment: .leading) {
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.26))
                    Rectangle().fill(.white.opacity(0.34)).frame(width: width * min(max(w.loaded, 0) / all, 1))
                    Rectangle().fill(Night.brand).frame(width: max(x, 0))
                }
                .frame(height: thick)
                .mask(alignment: .leading) { Parts(chapters: w.source?.chapters ?? [], length: all) }
                // The part that will be downloaded.
                if !plain, model.marksParts, let part = model.options.clip {
                    let from = width * min(part.start / all, 1), to = width * min(part.end / all, 1)
                    RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(.white, lineWidth: 1.5)
                        .frame(width: max(to - from, 4), height: thick + 7).offset(x: from)
                }
                Circle().fill(.white).overlay(Circle().strokeBorder(Night.brand, lineWidth: 3.5))
                    .frame(width: 15, height: 15)
                    .scaleEffect(at == nil && pulled == nil ? 0.001 : 1)
                    .offset(x: x - 7.5)
            }
            .frame(width: width, height: g.size.height)
            .animation(.easeOut(duration: 0.12), value: thick)
            .contentShape(Rectangle())
            .onContinuousHover { if case .active(let p) = $0 { at = min(max(p.x, 0), width) } else { at = nil } }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { d in
                    guard w.length > 0 else { return }
                    holds = true
                    at = min(max(d.location.x, 0), width)
                    pulled = Double(at! / width) * all
                    // A file on the Mac follows the hand at once.
                    if w.item?.file != nil, abs(w.time - pulled!) > 0.4 { w.jump(to: pulled!) }
                }
                .onEnded { _ in
                    if let pulled { w.jump(to: pulled) }
                    pulled = nil
                    at = nil
                    holds = false
                })
            .overlay(alignment: .bottomLeading) {
                ZStack(alignment: .bottomLeading) {
                    if !plain, let heat = w.source?.heat, !heat.isEmpty, at != nil || pulled != nil {
                        Heat(values: heat).fill(.white.opacity(0.45)).frame(width: width, height: 30).offset(y: -g.size.height / 2 - 3.5).transition(.opacity)
                    }
                    if let at, w.length > 0 { Preview(second: Double(at / width) * all, x: at, width: width, plain: plain).offset(y: -g.size.height - 2) }
                }
                .animation(.easeOut(duration: 0.15), value: at == nil)
                .allowsHitTesting(false)
            }
        }
        .frame(height: 16)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(L("watch.line"))
        .accessibilityValue(ClipTime.text(model.watch.time.rounded(.down)))
        .accessibilityAdjustableAction { model.watch.jump(to: model.watch.time + ($0 == .increment ? 10 : -10)) }
    }

    /// Which parts are watched again and again: a soft hill over the line.
    private struct Heat: Shape {
        let values: [Double]
        func path(in r: CGRect) -> Path {
            let step = r.width / CGFloat(values.count)
            let tops = values.enumerated().map { CGPoint(x: (CGFloat($0) + 0.5) * step, y: r.maxY - r.height * CGFloat(0.06 + $1 * 0.94)) }
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: tops[0].y))
            for (a, b) in zip(tops, tops.dropFirst()) { p.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a) }
            p.addLine(to: CGPoint(x: r.maxX, y: tops.last!.y))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.closeSubpath()
            return p
        }
    }

    /// The line cut at the chapters.
    private struct Parts: View {
        let chapters: [Chapter]
        let length: Double

        var body: some View {
            Canvas { c, size in
                let cuts = chapters.count > 1 ? chapters.map(\.start).filter { $0 > 0 && $0 < length } : []
                var from: CGFloat = 0
                for (i, end) in (cuts + [length]).enumerated() {
                    let to = size.width * end / length - (i < cuts.count ? 1.5 : 0)
                    if to > from { c.fill(Path(roundedRect: CGRect(x: from, y: 0, width: to - from, height: size.height), cornerRadius: min(2, (to - from) / 2)), with: .color(.white)) }
                    from = size.width * end / length + 1.5
                }
            }
        }
    }

    private struct Preview: View {
        @Environment(AppModel.self) private var model
        let second: Double
        let x: CGFloat
        let width: CGFloat
        let plain: Bool

        var body: some View {
            let strip = plain ? nil : model.watch.source?.strip, peeks = plain ? nil : model.watch.peeks, wide: CGFloat = strip == nil && peeks == nil ? 96 : 168
            let chapter = model.watch.source?.chapters.last { $0.start <= second }
            VStack(spacing: 4) {
                if let strip, !strip.frames.isEmpty {
                    StripFrame(strip: strip, frame: strip.frames[min(Int(second / max(model.watch.length, 0.1) * Double(strip.frames.count)), strip.frames.count - 1)])
                        .frame(width: 160, height: 90)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
                } else if let peeks {
                    Group {
                        if let p = peeks.picture { Image(decorative: p, scale: 2).resizable().aspectRatio(contentMode: .fit) }
                        else { Rectangle().fill(.black.opacity(0.6)).aspectRatio(model.watch.shape ?? 16 / 9, contentMode: .fit) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
                    .frame(maxWidth: 160, maxHeight: 90)
                    .onChange(of: second, initial: true) { _, s in peeks.look(at: s) }
                }
                VStack(spacing: 0) {
                    if let chapter { Text(chapter.title).lineLimit(1) }
                    Text(ClipTime.text(second.rounded(.down))).monospacedDigit()
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 7).padding(.vertical, 2.5)
                .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .frame(width: wide)
            .fixedSize()
            .offset(x: min(max(x - wide / 2, 0), max(width - wide, 0)))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
