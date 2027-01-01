import ImageIO
import SwiftUI

struct HDRBadge: View {
    var text = "HDR"
    var size: CGFloat = 10
    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, size * 0.6)
            .padding(.vertical, size * 0.2)
            .background(LinearGradient(colors: [Color(red: 1, green: 0.62, blue: 0.1), Color(red: 0.98, green: 0.2, blue: 0.45), Color(red: 0.55, green: 0.25, blue: 0.95)],
                                       startPoint: .leading, endPoint: .trailing),
                        in: Capsule())
            .fixedSize()
    }
}

struct Pill: View {
    let text: String
    var systemImage: String? = nil
    var color: Color = .secondary
    var body: some View {
        HStack(spacing: 5) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small).foregroundStyle(color) }
            Text(text).foregroundStyle(color == .secondary ? .primary : color)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(color == .secondary ? Theme.raised : color.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .fixedSize()
    }
}

/// Tiles of one size in even rows: seven that don't fit into one line become four and three, not six and one.
struct EvenGrid: Layout {
    var minimum: CGFloat = 100
    var maximum: CGFloat = 240
    var spacing: CGFloat = 8

    private func grid(_ width: CGFloat, _ subviews: Subviews) -> (columns: Int, tile: CGSize) {
        guard !subviews.isEmpty else { return (1, .zero) }
        let fit = max(1, Int((width + spacing) / (minimum + spacing)))
        let rows = (subviews.count + fit - 1) / fit
        let columns = (subviews.count + rows - 1) / rows
        let w = min(maximum, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let h = subviews.map { $0.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }.max() ?? 0
        return (columns, CGSize(width: w, height: h))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 600, height: 0)).width
        let g = grid(width, subviews)
        let rows = CGFloat((subviews.count + g.columns - 1) / g.columns)
        return CGSize(width: width, height: max(0, rows * (g.tile.height + spacing) - spacing))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let g = grid(bounds.width, subviews)
        for (i, v) in subviews.enumerated() {
            v.place(at: CGPoint(x: bounds.minX + CGFloat(i % g.columns) * (g.tile.width + spacing),
                                y: bounds.minY + CGFloat(i / g.columns) * (g.tile.height + spacing)),
                    proposal: ProposedViewSize(g.tile))
        }
    }
}

extension String {
    /// The words before a dash or a bracket: "Auto" of "Auto — HDR when available".
    var brief: String {
        [" — ", " – ", " (", "（", "("].compactMap { range(of: $0)?.lowerBound }.min().map { String(self[..<$0]) } ?? self
    }

    /// What comes after them: "lossless" of "FLAC (lossless)".
    var afterBrief: String { dropFirst(brief.count).trimmingCharacters(in: CharacterSet(charactersIn: " ()（）—–")) }
}

/// Wraps children onto new lines when they don't fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, width: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > maxWidth, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}
