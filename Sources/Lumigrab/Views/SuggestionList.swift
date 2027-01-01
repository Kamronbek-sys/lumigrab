import SwiftUI

/// The lines below the search field: what YouTube would offer, and channels. As many as fit, so it never scrolls.
struct SuggestionList: View {
    @Environment(AppModel.self) private var model
    /// The room below the field.
    let room: CGFloat

    private static let line: CGFloat = 34, tall: CGFloat = 48, head: CGFloat = 26

    var body: some View {
        let s = model.suggest
        let channels = Array(s.channels.prefix(room > 480 ? 3 : 2))
        // Room for the channels is kept free from the start: nothing moves away under the mouse when they arrive.
        let words = fitting(s.words, room - 14 - Self.head - Self.tall * CGFloat(max(channels.count, room > 480 ? 3 : 2)))
        let rows = words.map(Suggester.Row.words) + channels.map(Suggester.Row.channel)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(words) { w in
                row(.words(w)) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        if w.name == nil, w.picture == nil { typed(w.words, s.typed) } else { Text(w.title).fontWeight(.semibold) }
                        if let about = w.about { Text(about).font(.callout).foregroundStyle(Theme.dim) }
                    }
                    Spacer(minLength: 8)
                    if w.picture != nil { Thumbnail(url: w.picture, cornerRadius: 7, maxPixel: 120).frame(width: 36, height: 36).accessibilityHidden(true) }
                }
            }
            if !channels.isEmpty {
                Text(L("nav.channels")).font(.caption.weight(.semibold)).foregroundStyle(Theme.dim)
                    .padding(.horizontal, 12).frame(height: Self.head, alignment: .bottomLeading).padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
                ForEach(channels) { c in
                    row(.channel(c)) {
                        Portrait(channel: c, size: 34).padding(.leading, -8).padding(.trailing, -2)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.name).fontWeight(.semibold)
                            if let n = c.followers { Text(L("ch.followers", Fmt.count(n))).font(.callout).foregroundStyle(Theme.dim) }
                        }
                        Spacer(minLength: 8)
                        if model.channels[c.link] != nil { Text(L("ch.following")).font(.callout).foregroundStyle(Theme.good) }
                    }
                }
            }
        }
        .lineLimit(1)
        .padding(6)
        .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card).shadow(color: .black.opacity(0.24), radius: 20, y: 9) }
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .onAppear { s.shown = rows }
        .onChange(of: rows) { _, new in s.shown = new }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("find.offers"))
    }

    private func fitting(_ all: [Suggestion], _ room: CGFloat) -> [Suggestion] {
        var left = room
        return all.prefix(12).filter { left -= height($0); return left >= 0 }
    }

    private func height(_ s: Suggestion) -> CGFloat { s.about != nil || s.picture != nil ? Self.tall : Self.line }

    private func row<Content: View>(_ r: Suggester.Row, @ViewBuilder _ content: () -> Content) -> some View {
        let tall = switch r { case .words(let s): height(s) > Self.line; case .channel: true }
        return OfferRow(on: model.suggest.marked == r, height: tall ? Self.tall : Self.line) { model.take(r) } content: { content() }
    }

    /// As on YouTube: what was typed stays light, what is added is bold.
    private func typed(_ words: String, _ typed: String) -> Text {
        guard let r = words.range(of: typed, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) else { return Text(words).fontWeight(.semibold) }
        return Text(words[r]) + Text(words[r.upperBound...]).fontWeight(.semibold)
    }
}

private struct OfferRow<Content: View>: View {
    let on: Bool
    let height: CGFloat
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var over = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) { content }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
                .background(on ? Theme.ink.opacity(0.11) : over ? Theme.ink.opacity(0.055) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}
