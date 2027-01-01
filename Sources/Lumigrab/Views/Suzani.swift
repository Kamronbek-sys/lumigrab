import AppKit
import SwiftUI

/// Suzani, the Uzbek needlework: round flowers on a vine, sewn stitch by stitch on linen.
/// The app draws it itself, once for every size and light in which it is needed.
@MainActor @Observable
final class Suzani {
    static let shared = Suzani()

    struct Look: Hashable {
        /// A low strip that repeats to the side without a seam, or a picture for a whole window.
        var strip: Bool
        var night: Bool
        var size: CGSize { strip ? CGSize(width: 810, height: 220) : CGSize(width: 1320, height: 600) }
    }

    private(set) var drawn: [Look: NSImage] = [:]
    @ObservationIgnored private var asked: Set<Look> = []

    /// Drawing takes a moment, so it never holds up the window.
    func draw(_ look: Look) async {
        guard asked.insert(look).inserted else { return }
        let picture = await Task.detached(priority: .userInitiated) { Needle(look)?.sew() }.value
        guard let picture else { return }
        drawn[look] = NSImage(cgImage: picture, size: look.size)
    }

    static func linen(night: Bool) -> Color { Color(hex: night ? 0x241A2B : 0xFBF1DE) }
}

/// A surface covered with suzani; a quieter one at night.
struct SuzaniFill: View {
    /// Where it lies behind the three buttons of a window, they get a plain patch, or they are lost among the flowers.
    var underButtons = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { g in
            let look = Suzani.Look(strip: g.size.width > g.size.height * 2.2, night: scheme == .dark)
            ZStack(alignment: .topLeading) {
                Suzani.linen(night: look.night)
                if let picture = Suzani.shared.drawn[look] {
                    if look.strip { strip(picture, look.size, g.size) } else {
                        Image(nsImage: picture).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                            .frame(width: g.size.width, height: g.size.height)
                    }
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .overlay { if underButtons { patch(look.night) } }
            .clipped()
            .task(id: look) { await Suzani.shared.draw(look) }
        }
        // The flowers reach past the edge. Cutting only hides that; without this they take the clicks of what stands beside them.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A plain patch under the buttons, which the Mac puts on the right for languages written that way.
    private func patch(_ night: Bool) -> some View {
        let right = NSApp?.userInterfaceLayoutDirection == .rightToLeft
        return Capsule().fill(Suzani.linen(night: night))
            .overlay(Capsule().strokeBorder(night ? .white.opacity(0.14) : .black.opacity(0.1), lineWidth: 0.5))
            .frame(width: 66, height: 26)
            .padding(EdgeInsets(top: 1, leading: 3, bottom: 0, trailing: 3))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: right ? .topTrailing : .topLeading)
            .environment(\.layoutDirection, .leftToRight)
            .allowsHitTesting(false)   // a click goes to what stands on the cloth
    }

    /// The large flower stays in the middle; the pieces beside it lie on whole pixels, so that nothing shows where they meet.
    private func strip(_ picture: NSImage, _ size: CGSize, _ room: CGSize) -> some View {
        let wide = (size.width * room.height / size.height * 2).rounded() / 2
        let beside = max(0, Int(((room.width / wide - 1) / 2).rounded(.up)))
        return HStack(spacing: 0) {
            ForEach(0..<beside * 2 + 1, id: \.self) { _ in
                Image(nsImage: picture).resizable().interpolation(.high).frame(width: wide, height: room.height)
            }
        }
        .fixedSize()
        .offset(x: (room.width - wide * CGFloat(beside * 2 + 1)).rounded() / 2)
    }
}

/// One piece of needlework. What repeats is sewn with the same slips of the hand, or the seam would show.
private final class Needle {
    private typealias Thread = SIMD3<Double>
    private let night: Bool, width: Double, height: Double, sharp = 2.0
    private let cloth: CGContext
    private var hand = Hand(0)

    private let madder, rose, gold, teal, indigo, cream, plum, ground: SIMD3<Double>

    init?(_ look: Suzani.Look) {
        night = look.night; width = look.size.width; height = look.size.height
        let w = Int(width * sharp), h = Int(height * sharp)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cloth = c
        func dye(_ hex: Int) -> Thread { Thread(Double(hex >> 16 & 255), Double(hex >> 8 & 255), Double(hex & 255)) / 255 }
        madder = dye(night ? 0xD2235C : 0xB80F4C); rose = dye(night ? 0xF0668A : 0xE2557C); gold = dye(0xF2AE1C)
        teal = dye(night ? 0x18A298 : 0x0C8C84); indigo = dye(night ? 0x4A5AD0 : 0x24308F); cream = dye(0xFFF3DC)
        plum = dye(night ? 0x6C2350 : 0x5A1638); ground = dye(night ? 0x241A2B : 0xFBF1DE)
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: sharp, y: -sharp)
    }

    func sew() -> CGImage? {
        linen()
        cloth.setLineCap(.round)
        // From flower to flower; after four of them the pattern comes round, and the vine with it.
        let h = height, middle = width / 2, step = (h * 0.92 * 8 / 3).rounded() * 3 / 8
        // The vine goes up and down between the flowers.
        let turns = Int((width / 2 + step) / 1.5)
        func onVine(_ i: Int) -> CGPoint { CGPoint(x: middle + Double(i) * 1.5, y: h * 0.5 - h * 0.36 * cos(Double(i) * 1.5 / step * .pi)) }
        let round = Int((step * 4 / 1.5).rounded())
        for i in -turns..<turns {
            hand = Hand(1000 + (i % round + round) % round)
            let a = onVine(i), b = onVine(i + 1), dx = (b.x - a.x) * 0.22, dy = (b.y - a.y) * 0.22
            stitch(CGPoint(x: a.x - dy, y: a.y + dx), CGPoint(x: b.x + dy, y: b.y - dx), teal, 2.1)
        }
        let reach = Int(width / step / 2) + 2
        for i in -reach...reach {
            let place = (i % 4 + 4) % 4, up = place % 2 == 0
            hand = Hand(place)
            let x = middle + Double(i) * step, half = x + step / 2
            for turn in [0, Double.pi] { leaf(half, h * 0.5, (up ? -0.9 : 0.9) + turn, h * 0.24, h * 0.085, teal, mix(teal, gold, 0.25)) }
            flower(x, up ? h * 0.98 : h * 0.03, h * 0.115, place == 0 ? gold : rose, indigo)
            flower(half + h * 0.20, h * (up ? 0.13 : 0.88), h * 0.062, gold, madder)
            flower(half - h * 0.20, h * (up ? 0.90 : 0.10), h * 0.062, rose, gold)
            rosette(x, up ? h * 0.33 : h * 0.70, h * 0.262, [0, 1, 2, 1][place])
        }
        shade()
        return cloth.makeImage()
    }

    // MARK: Stitches

    private func stitch(_ a: CGPoint, _ b: CGPoint, _ thread: Thread, _ thick: Double) {
        let k = hand.next(-0.11, 0.11), c = k > 0 ? mix(thread, cream, k * 1.3) : thread * (1 + k * 1.5)
        cloth.setStrokeColor(red: c.x, green: c.y, blue: c.z, alpha: 1)
        cloth.setLineWidth(thick)
        cloth.move(to: a); cloth.addLine(to: b)
        cloth.strokePath()
    }

    /// A ring of stitches that point to the middle; `petals` give its edge their shape.
    private func ring(_ x: Double, _ y: Double, _ inner: Double, _ outer: Double, _ thread: Thread, petals: Int = 0, deep: Double = 0, turn: Double = 0, slant: Double = 0) {
        let thick = 1.25, n = Int(2 * .pi * outer / (thick * 0.78))
        for i in 0..<n {
            let a = Double(i) / Double(n) * 2 * .pi
            let edge = petals > 0 ? 1 - deep * pow(1 - abs(cos((a - turn) * Double(petals) / 2)), 1.6) : 1
            let far = inner + (outer - inner) * edge, slip = hand.next(-0.5, 0.5)
            // Long ways are sewn in several stitches.
            let parts = max(1, Int((far - inner) / 9)), one = (far - inner) / Double(parts)
            for q in 0..<parts {
                let u = inner + one * Double(q) + (q > 0 ? slip : 0), v = inner + one * Double(q + 1) + slip
                stitch(CGPoint(x: x + u * cos(a), y: y + u * sin(a)), CGPoint(x: x + v * cos(a + slant), y: y + v * sin(a + slant)), thread, thick)
            }
        }
    }

    /// Two halves in two greens, sewn from the vein outwards.
    private func leaf(_ x: Double, _ y: Double, _ angle: Double, _ long: Double, _ wide: Double, _ a: Thread, _ b: Thread, bend: Double = 0.25) {
        let n = Int(long / 0.95), ca = cos(angle), sa = sin(angle)
        func at(_ t: Double, _ side: Double) -> CGPoint {
            let u = t * long, v = bend * long * sin(t * .pi) + side * wide * pow(max(sin(.pi * pow(t, 0.8)), 0), 0.85)
            return CGPoint(x: x + u * ca - v * sa, y: y + u * sa + v * ca)
        }
        for i in 0..<n {
            let t = Double(i) / Double(n), far = min(t + 0.10, 1)
            stitch(at(t, 0), at(far, 0.5), a, 1.2); stitch(at(t, 0), at(far, -0.5), b, 1.2)
        }
    }

    private func flower(_ x: Double, _ y: Double, _ r: Double, _ petals: Thread, _ heart: Thread) {
        ring(x, y, r * 0.35, r, petals, petals: 6, deep: 0.55, turn: hand.next(0, 1))
        ring(x, y, 0, r * 0.4, heart)
    }

    private func rosette(_ x: Double, _ y: Double, _ r: Double, _ kind: Int) {
        for i in 0..<13 {
            let a = Double(i) / 13 * 2 * .pi + Double(kind) * 0.2
            leaf(x + r * 1.10 * cos(a), y + r * 1.10 * sin(a), a + 1.15, r * 0.52, r * 0.17, teal, mix(teal, indigo, 0.45), bend: -0.22)
        }
        let (edge, band, star, inner, field) = [(madder, cream, indigo, gold, plum), (rose, plum, gold, teal, madder), (gold, madder, cream, indigo, teal)][kind]
        ring(x, y, r * 0.72, r, edge, petals: 16, deep: 0.62, turn: 0.1)
        ring(x, y, r * 0.62, r * 0.735, band)
        ring(x, y, r * 0.40, r * 0.63, field, slant: 0.05)
        ring(x, y, r * 0.18, r * 0.545, inner, petals: 8, deep: 0.74)
        ring(x, y, r * 0.14, r * 0.36, star, petals: 8, deep: 0.6, turn: .pi / 8)
        ring(x, y, 0, r * 0.16, band)
    }

    // MARK: Cloth

    /// Threads over and under each other. A small piece is enough: it repeats, five of them in one strip.
    private func linen() {
        let w = 162, h = 110, pw = w * 2, ph = h * 2
        guard let c = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let to = c.data?.assumingMemoryBound(to: UInt8.self) else { return }
        let across = (0..<pw).map { sin((Double($0) + 0.5) / Double(pw) * 89 * 2 * .pi) * 0.5 + 0.5 }
        let along = (0..<ph).map { sin((Double($0) + 0.5) / Double(ph) * 60 * 2 * .pi) * 0.5 + 0.5 }
        for y in 0..<ph {
            for x in 0..<pw {
                let u = Double(x) / Double(pw), v = Double(y) / Double(ph), a = across[x], b = along[y]
                let uneven = (noise(u, v, 146, 9, 3) + noise(u, v, 13, 99, 4)) / 2
                let c = ground * (0.93 + 0.05 * (a * (1 - b) + b * (1 - a)) + 0.07 * uneven) * 255, i = (y * pw + x) * 4
                to[i] = UInt8(min(c.x, 255)); to[i + 1] = UInt8(min(c.y, 255)); to[i + 2] = UInt8(min(c.z, 255)); to[i + 3] = 255
            }
        }
        guard let piece = c.makeImage() else { return }
        for x in stride(from: 0, to: width, by: Double(w)) {
            for y in stride(from: 0, to: height, by: Double(h)) { cloth.draw(piece, in: CGRect(x: x, y: y, width: Double(w), height: Double(h))) }
        }
    }

    /// Smooth noise that comes round again: `m` steps to the side and `n` down.
    private func noise(_ u: Double, _ v: Double, _ m: Int, _ n: Int, _ seed: Int) -> Double {
        let x = u * Double(m), y = v * Double(n), i = Int(x), j = Int(y)
        func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
        func value(_ a: Int, _ b: Int) -> Double {
            var k = UInt64(truncatingIfNeeded: (a % m) &* 374_761_393 &+ (b % n) &* 668_265_263 &+ seed &* 2_246_822_519)
            k = (k ^ (k >> 13)) &* 1_274_126_177
            return Double((k ^ (k >> 16)) & 0xFFFF) / 65535
        }
        let s = ease(x - Double(i)), t = ease(y - Double(j))
        return (value(i, j) * (1 - s) + value(i + 1, j) * s) * (1 - t) + (value(i, j + 1) * (1 - s) + value(i + 1, j + 1) * s) * t
    }

    /// A little darker towards the lower edge, more so at night.
    private func shade() {
        let steps = 24, most = night ? 0.22 : 0.05, all = night ? 0.93 : 1.0
        let colors = (0...steps).map { i -> CGColor in
            let t = min(max((abs(Double(i) / Double(steps) - 0.42) * 1.6 - 0.55) / 0.75, 0), 1)
            return CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1 - (1 - most * t * t * (3 - 2 * t)) * all)
        }
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: nil) else { return }
        cloth.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: height), options: [])
    }

    private func mix(_ a: Thread, _ b: Thread, _ t: Double) -> Thread { a + (b - a) * t }

    /// The small slips of a hand, the same ones every time.
    private struct Hand {
        private var state: UInt64
        init(_ seed: Int) { state = UInt64(seed + 77) &* 0x9E37_79B9_7F4A_7C15 | 1; for _ in 0..<4 { _ = next(0, 1) } }
        mutating func next(_ a: Double, _ b: Double) -> Double {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return a + (b - a) * Double(state >> 11) / Double(1 << 53)
        }
    }
}
