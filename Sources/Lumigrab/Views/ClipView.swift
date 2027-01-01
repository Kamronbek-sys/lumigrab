import SwiftUI

/// Which part of the video to save: two handles on a strip of its pictures, or the times typed in.
struct ClipSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.panelHeight) private var room
    @State private var strip: FilmStrip?

    var body: some View {
        if let total = model.clipLimit {
            let range = model.options.clip ?? ClipRange(start: 0, end: total)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(L("clip.title"))
                    Spacer(minLength: 0)
                    if let chapters = model.currentInfo?.chapters, chapters.count > 1 { chapterMenu(chapters, total) }
                    if model.options.clip != nil { Button(L("clip.whole")) { model.options.clip = nil }.buttonStyle(LinkButtonStyle()).fixedSize() }
                }
                .frame(minHeight: 28)
                ClipSlider(range: range, total: total, strip: strip, cover: model.currentInfo?.thumbnail, height: room < 710 ? 34 : 44, set: set)
                    .help(L("clip.foot"))
                HStack(spacing: 8) {
                    ClipTimeField(title: L("clip.from"), seconds: range.start, isRight: { $0 < total }) {
                        set(ClipRange(start: $0, end: range.end))
                    }
                    if model.marksParts { Mark(end: false) }
                    Text(ClipTime.text(range.length)).font(.callout).monospacedDigit().foregroundStyle(Theme.dim).frame(maxWidth: .infinity)
                        .accessibilityLabel(L("clip.length", ClipTime.text(range.length)))
                    if model.marksParts { Mark(end: true) }
                    ClipTimeField(title: L("clip.to"), seconds: range.end, isRight: { $0 > range.start && $0 <= total }) {
                        set(ClipRange(start: range.start, end: $0))
                    }
                }
            }
            .task(id: model.analyzedURL) { strip = model.filmStrip(8) }
        }
    }

    /// The part begins or ends at what the player shows now.
    private struct Mark: View {
        @Environment(AppModel.self) private var model
        let end: Bool
        var body: some View {
            Button { model.markPart(end: end) } label: {
                Image(systemName: end ? "arrow.right.to.line" : "arrow.left.to.line").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.accent)
                    .frame(width: 26, height: 28).background(Theme.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L(end ? "watch.partTo" : "watch.partFrom") + (end ? " (])" : " ([)")).accessibilityLabel(L(end ? "watch.partTo" : "watch.partFrom"))
        }
    }

    private func chapterMenu(_ chapters: [Chapter], _ total: Double) -> some View {
        Menu {
            ForEach(chapters) { c in
                Button(ClipTime.text(c.start) + "  " + c.title) { model.options.clip = part(of: c, total) }
            }
        } label: { ValueLabel(text: L("clip.chapter")) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    private func set(_ range: ClipRange) {
        guard let total = model.clipLimit else { return }
        model.options.clip = range.inside(total)
    }

    private func part(of c: Chapter, _ total: Double) -> ClipRange? {
        ClipRange(start: c.start.rounded(.down), end: c.end.rounded(.up)).inside(total)
    }
}

struct ClipSlider: View {
    let range: ClipRange
    let total: Double
    var strip: FilmStrip?
    /// Where a site has no little pictures of the video, its cover stands in for them.
    var cover: URL?
    var height: CGFloat = 44
    let set: (ClipRange) -> Void
    @State private var width: CGFloat = 304
    @Environment(\.layoutDirection) private var direction

    private static let handle: CGFloat = 20

    var body: some View {
        let track = max(width - Self.handle, 1)
        let from = range.start / total * track, to = range.end / total * track
        let all = range.start <= 0 && range.end >= total
        ZStack(alignment: .leading) {
            film(track)
                .overlay(alignment: .leading) {
                    // What is left out fades.
                    Theme.panel.opacity(0.68).frame(width: max(from, 0))
                }
                .overlay(alignment: .trailing) { Theme.panel.opacity(0.68).frame(width: max(track - to, 0)) }
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .padding(.horizontal, Self.handle / 2)
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(all ? Theme.dim : Theme.brand, lineWidth: 3)
                .frame(width: max(to - from, 0) + 12, height: height + 4)
                .offset(x: from + Self.handle / 2 - 6)
                .allowsHitTesting(false)
            handle(L("clip.from"), range.start, at: from, all) { ClipRange(start: min($0, range.end - 1), end: range.end) }
            handle(L("clip.to"), range.end, at: to, all) { ClipRange(start: range.start, end: max($0, range.start + 1)) }
        }
        .frame(width: width, height: height + 4, alignment: .leading)
        .coordinateSpace(name: "clip")
        // It takes the width there is and never asks for more.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func film(_ track: CGFloat) -> some View {
        HStack(spacing: 1) {
            ForEach(0..<8, id: \.self) { i in
                if let strip, i < strip.frames.count { StripFrame(strip: strip, frame: strip.frames[i]) }
                else { Thumbnail(url: cover, cornerRadius: 0, maxPixel: 160) }
            }
        }
        .frame(width: track, height: height)
        .accessibilityHidden(true)
    }

    /// The second under a point of the line; the middle of a handle stops half its size before the edge.
    static func time(at x: CGFloat, width: CGFloat, total: Double) -> Double {
        (min(max((x - handle / 2) / max(width - handle, 1), 0), 1) * total).rounded()
    }

    private func handle(_ name: String, _ value: Double, at x: CGFloat, _ all: Bool, change: @escaping (Double) -> ClipRange) -> some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(all ? Theme.dim : Theme.brand)
            .overlay(Capsule().fill(.white).frame(width: 2, height: 16))
            .frame(width: 12, height: height + 4)
            .frame(width: Self.handle)
            .contentShape(Rectangle().inset(by: -2))
            .offset(x: x)
            .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("clip")).onChanged { d in
                let new = change(Self.time(at: direction == .rightToLeft ? width - d.location.x : d.location.x, width: width, total: total))
                if new != range { set(new) }
            })
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(ClipTime.text(value))
            .accessibilityAdjustableAction { step in
                let by = max((total / 100).rounded(), 1)
                set(change(min(max(value + (step == .increment ? by : -by), 0), total)))
            }
    }
}

/// One little picture out of a sheet of many.
struct StripFrame: View {
    let strip: FilmStrip
    let frame: FilmStrip.Frame
    @State private var image: NSImage?

    var body: some View {
        Rectangle().fill(Theme.raised)
            .overlay { if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).allowsHitTesting(false) } }
            .clipped()
            .task(id: frame.id) { image = await ThumbnailStore.shared.piece(frame, of: strip) }
    }
}

/// A time like 12:30. Whatever is typed counts at once; a time that can't be is shown in red and left out.
private struct ClipTimeField: View {
    let title: String
    let seconds: Double
    let isRight: (Double) -> Bool
    let change: (Double) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let typed = ClipTime.parse(text)
        HStack(spacing: 8) {
            TextField(title, text: $text)
                .textFieldStyle(.plain)
                .font(.callout.weight(.semibold).monospacedDigit())
                .multilineTextAlignment(.center)
                .foregroundStyle(typed.map(isRight) == true ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.bad))
                .frame(width: 74, height: 28)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(focused ? Theme.accent : Theme.line, lineWidth: focused ? 2 : 1))
                .labelsHidden()
                .help(title)
                .focused($focused)
                .onSubmit { text = ClipTime.text(seconds) }
        }
        .onAppear { text = ClipTime.text(seconds) }
        .onChange(of: text) { _, new in
            if focused, let t = ClipTime.parse(new), isRight(t), t != seconds { change(t) }
        }
        .onChange(of: seconds) { _, new in if !focused { text = ClipTime.text(new) } }
        .onChange(of: focused) { _, now in if !now { text = ClipTime.text(seconds) } }
    }
}
