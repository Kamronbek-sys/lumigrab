import SwiftUI

/// Where to begin without a word in mind: news, science, music … and, when signed in, what YouTube has chosen for the user.
struct TopicBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(signs: true)
            row(signs: false)
            row(signs: false, tight: true)
            ScrollView(.horizontal) { row(signs: false, tight: true) }.scrollIndicators(.never)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("topic.title"))
    }

    private func row(signs: Bool, tight: Bool = false) -> some View {
        HStack(spacing: tight ? 4 : 6) {
            if model.account.signedIn {
                chip(Shelf.forYou.title, signs ? Shelf.forYou.icon : nil, tight, on: model.listing?.kind == .shelf(.forYou)) { model.open(.forYou) }
            }
            ForEach(Topic.all) { t in
                chip(t.name, signs ? t.icon : nil, tight, on: isOpen(t)) { model.open(t) }
            }
        }
        .fixedSize()
    }

    private func isOpen(_ t: Topic) -> Bool { if case .topic(let open, _) = model.listing?.kind { open == t } else { false } }

    private func chip(_ name: String, _ icon: String?, _ tight: Bool, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? .white : Theme.accent) }
                Text(name).font(.callout.weight(.medium)).foregroundStyle(on ? .white : Theme.ink)
            }
            .lineLimit(1)
            .padding(.horizontal, tight ? 7 : 10)
            .frame(height: 28)
            .background(on ? Theme.brand : Theme.raised, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What belongs to a group, and the ticks for all of its videos.
struct TopicParts<Actions: View>: View {
    @Environment(AppModel.self) private var model
    let topic: Topic
    let chosen: Topic.Part
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            // All of them are in sight, in as many rows as it takes.
            Rows(gap: 16) { parts }.frame(maxWidth: .infinity, alignment: .leading)
            actions.fixedSize().frame(height: 30)
        }
        .padding(.horizontal, 28)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private var parts: some View {
            ForEach(Array(topic.parts.enumerated()), id: \.offset) { n, p in
                let on = p == chosen
                Button { model.open(topic, p) } label: {
                    Text(n == 0 ? L("filter.all") : p.name)
                        .fontWeight(on ? .semibold : .regular)
                        .foregroundStyle(on ? Theme.ink : Theme.dim)
                        .lineLimit(1)
                        .frame(height: 30)
                        .overlay(alignment: .bottom) { if on { Capsule().fill(Theme.accent).frame(height: 2.5) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
    }
}

/// One after another like words in a text, and a new row where the line is full.
struct Rows: Layout {
    var gap: CGFloat = 8
    var line: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(proposal.width ?? .infinity, subviews).size }

    func placeSubviews(in box: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, places(box.width, subviews).points) { v.place(at: CGPoint(x: box.minX + p.x, y: box.minY + p.y), proposal: .unspecified) }
    }

    private func places(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, high: CGFloat = 0, wide: CGFloat = 0
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width + 0.5 { x = 0; y += high + line; high = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + gap
            high = max(high, s.height)
            wide = max(wide, x - gap)
        }
        return (points, CGSize(width: wide, height: y + high))
    }
}
