import SwiftUI

/// Everything that can be set about a video while it is on.
struct PlayerMenu: View {
    enum Page: Hashable { case all, voice, words, translations, sleep, speed, quality }
    @Environment(AppModel.self) private var model
    let page: Page
    let go: (Page?) -> Void
    let room: CGFloat

    var body: some View {
        let w = model.watch
        VStack(alignment: .leading, spacing: 0) {
            switch page {
            case .all: all(w)
            case .voice: list(L("ml.lang")) {
                Choice(name: L("watch.autoQuality"), note: w.usualVoice?.name, on: w.habits.voice == nil) { w.setUsualVoice(); go(nil) }
                    .help(L("watch.usualHelp"))
                ForEach(w.voices) { v in Choice(name: v.name, note: v.original ? L("ml.original") : nil, on: w.habits.voice != nil && v.id == w.voice) { w.setVoice(v); go(nil) } }
            }
            case .words: list(L("subtitles")) {
                Stepper(name: L("watch.letters"), value: "\(Int(w.habits.letters * 100))%", less: w.habits.letters > Watch.letters[0], more: w.habits.letters < Watch.letters.last!) { w.setLetters($0) }
                Choice(name: L("watch.autoQuality"), note: w.usualWords?.name, on: w.habits.words == nil) { w.setUsualWords(); go(nil) }
                    .help(L("watch.usualHelp"))
                Choice(name: L("off"), on: w.habits.words != nil && w.words == nil) { w.setWords(nil); go(nil) }
                ForEach(w.tracks) { t in Choice(name: t.name, on: w.habits.words != nil && t == w.words) { w.setWords(t); go(nil) } }
                if w.source?.translations.isEmpty == false {
                    Entry(icon: nil, name: L("watch.translate"), value: w.words.flatMap { $0.translated ? $0.name : nil }) { go(.translations) }
                }
            }
            case .translations: list(L("watch.translate"), back: .words) {
                ForEach(w.source?.translations ?? []) { t in Choice(name: t.name, on: t == w.words) { w.setWords(t); go(nil) } }
            }
            case .sleep: list(L("watch.sleep")) {
                Choice(name: L("off"), on: w.sleep == .off) { w.nap(nil); go(nil) }
                ForEach(Watch.naps, id: \.self) { n in
                    Choice(name: L("watch.min", "\(n)"), on: { if case .at(_, n) = w.sleep { true } else { false } }()) { w.nap(n); go(nil) }
                }
                if !w.live { Choice(name: L("watch.end"), on: w.sleep == .end) { w.napAtEnd(); go(nil) } }
            }
            case .speed: list(L("watch.speed")) {
                ForEach(Watch.speeds, id: \.self) { s in Choice(name: s == 1 ? L("watch.normal") : Watch.speedName(s), on: s == w.speed) { w.setSpeed(s); go(nil) } }
            }
            case .quality: list(L("quality")) {
                Choice(name: L("watch.autoQuality"), note: w.quality == nil ? w.shownSize : nil, on: w.quality == nil) { w.setQuality(nil); go(nil) }
                ForEach(w.sizes) { s in
                    Choice(name: s.name, note: s.res >= 2160 ? "4K" : nil, hdr: s.hdr, on: w.quality.flatMap { w.streams?.nearest($0) } == s.res) { w.setQuality(s.res); go(nil) }
                }
            }
            }
        }
        .padding(6)
        .frame(width: page == .all ? 306 : 264)
        .background(Night.sheet.opacity(0.95), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.13), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
        // A click between the lines isn't meant for the picture behind.
        .background { Button {} label: { Color.clear.contentShape(Rectangle()) }.buttonStyle(StillStyle()).accessibilityHidden(true) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("watch.settings"))
    }

    @ViewBuilder private func all(_ w: Watch) -> some View {
        let height = min(max((room - 12) / 7, 18), 38)
        let can = w.canShape
        Switch(icon: "waveform", name: L("watch.steady"), on: w.habits.work.steady && can, height: height) { w.setWork(.init(steady: !w.habits.work.steady, voice: w.habits.work.voice)) }
            .disabled(!can).help(L(can ? "watch.steadyHelp" : "watch.noShape"))
        Switch(icon: "person.wave.2", name: L("watch.boost"), on: w.habits.work.voice && can, height: height) { w.setWork(.init(steady: w.habits.work.steady, voice: !w.habits.work.voice)) }
            .disabled(!can).help(L(can ? "watch.boostHelp" : "watch.noShape"))
        if w.voices.count > 1 {
            Entry(icon: "globe", name: L("ml.lang"), value: w.voices.first { $0.id == w.voice }?.name, height: height) { go(.voice) }
        }
        let read = !w.tracks.isEmpty || w.source?.translations.isEmpty == false
        Entry(icon: "captions.bubble", name: L("subtitles"), value: w.words?.name ?? L("off"), height: height) { go(.words) }
            .disabled(!read).help(read ? "" : L("subs.none"))
        Entry(icon: "moon.zzz", name: L("watch.sleep"), value: nap(w), height: height) { go(.sleep) }
        Entry(icon: "gauge.with.needle", name: L("watch.speed"), value: w.speed == 1 ? L("watch.normal") : Watch.speedName(w.speed), height: height) { go(.speed) }
        Entry(icon: "slider.horizontal.3", name: L("quality"), value: quality(w), hdr: w.hdr, height: height) { go(.quality) }
            .disabled(w.sizes.isEmpty)
    }

    private func quality(_ w: Watch) -> String {
        let now = w.shownSize
        if w.sizes.isEmpty { return now ?? "" }
        if let q = w.quality { return w.sizes.first { $0.res == w.streams?.nearest(q) }?.name ?? "\(q)p" }
        return now.map { "\(L("watch.autoQuality")) (\($0))" } ?? L("watch.autoQuality")
    }

    private func nap(_ w: Watch) -> String {
        switch w.sleep {
        case .off: L("off")
        case .end: L("watch.end")
        case .at(let when, _): L("watch.min", "\(max(1, Int((when.timeIntervalSinceNow / 60).rounded(.up))))")
        }
    }

    private func list(_ title: String, back: Page = .all, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Button { go(back) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.backward").font(.system(size: 11, weight: .bold))
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).frame(height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Rectangle().fill(.white.opacity(0.14)).frame(height: 0.5)
            ScrollView { VStack(alignment: .leading, spacing: 0, content: rows) }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: max(room - 48, 80))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct RowBack: ViewModifier {
    var height: CGFloat
    @State private var over = false
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background(.white.opacity(over && isEnabled ? 0.11 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Rectangle())
            .onHover { over = $0 }
    }
}

/// Leads to a list of its own.
private struct Entry: View {
    let icon: String?
    let name: String
    var value: String?
    var hdr = false
    var height: CGFloat = 32
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon { Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 20) }
                Text(name).font(.system(size: 13, weight: .medium)).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 6)
                if let value { Text(value).font(.system(size: 12)).foregroundStyle(.white.opacity(0.72)).lineLimit(1) }
                if hdr { HDRBadge(size: 7) }
                Image(systemName: "chevron.forward").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white.opacity(0.6))
            }
            .modifier(RowBack(height: height))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value ?? "")
        .accessibilityAddTraits(.isButton)
    }
}

private struct Switch: View {
    let icon: String
    let name: String
    let on: Bool
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 20)
                Text(name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 6)
                Capsule().fill(on ? Night.brand : .white.opacity(0.26)).frame(width: 32, height: 18)
                    .overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).padding(2) }
                    .animation(.easeOut(duration: 0.15), value: on)
            }
            .modifier(RowBack(height: height))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// Smaller and larger.
private struct Stepper: View {
    let name: String
    let value: String
    let less: Bool
    let more: Bool
    let step: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "textformat.size").font(.system(size: 12, weight: .medium)).frame(width: 16).padding(.trailing, 6)
            Text(name).font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 4)
            Glyph(icon: "minus", name: name + " −", size: 26) { step(-1) }.disabled(!less)
            Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 40)
            Glyph(icon: "plus", name: name + " +", size: 26) { step(1) }.disabled(!more)
        }
        .padding(.leading, 10).padding(.trailing, 4).frame(height: 32)
    }
}

/// One of several.
private struct Choice: View {
    let name: String
    var note: String?
    var hdr = false
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Night.accent).frame(width: 16).opacity(on ? 1 : 0)
                Text(name).font(.system(size: 13, weight: on ? .semibold : .regular)).monospacedDigit().lineLimit(1)
                if hdr { HDRBadge(size: 7) }
                Spacer(minLength: 4)
                if let note { Text(note).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.62)).lineLimit(1) }
            }
            .modifier(RowBack(height: 30))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name, note].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}
