// Generates the installer backgrounds in the icon's colours.
// Usage: swift scripts/make_background.swift <output-dir>
//
//   installer-light.png / installer-dark.png   720×480 pt @2x — the installer window (light / dark appearance)
//   dmg-background.png / dmg-background@2x.png 660×400 pt     — the disk image window in Finder
//                                              (drawn 760×500 so a larger window has no empty edge)
//
// Minimal on purpose: a calm base, a few very soft glows (coral, violet, the spark's yellow) and a
// trace of grain so the gradients don't band.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct RGB { var r, g, b: CGFloat }

// Icon colours (Resources/AppIcon.icon/icon.json).
let coral = RGB(r: 1.00, g: 0.451, b: 0.302)
let violet = RGB(r: 0.522, g: 0.231, b: 0.961)
let lilac = RGB(r: 0.663, g: 0.451, b: 1.00)
let spark = RGB(r: 1.00, g: 0.89, b: 0.48)
let night1 = RGB(r: 0.137, g: 0.102, b: 0.231)
let night2 = RGB(r: 0.031, g: 0.027, b: 0.071)

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ c: RGB, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: space, components: [c.r, c.g, c.b, a])! }

func makeContext(_ w: Int, _ h: Int) -> CGContext {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    return ctx
}

/// Top-left → bottom-right linear base (y is flipped: CoreGraphics starts at the bottom).
func base(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat, _ a: RGB, _ b: RGB) {
    let g = CGGradient(colorsSpace: space, colors: [color(a), color(b)] as CFArray, locations: [0, 1])!
    let top = CGFloat(ctx.height)
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: top), end: CGPoint(x: w, y: top - h),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

/// A soft, gaussian-like glow. Positions and sizes are fractions of the canvas; y counts from the top.
func glow(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat, _ c: RGB, x: CGFloat, y: CGFloat,
          rx: CGFloat, ry: CGFloat, alpha: CGFloat) {
    let stops: [CGFloat] = [0, 0.18, 0.36, 0.54, 0.72, 0.88, 1]
    let colors = stops.map { t -> CGColor in color(c, alpha * exp(-4.2 * t * t) * (1 - t)) }
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)!
    ctx.saveGState()
    ctx.translateBy(x: x * w, y: CGFloat(ctx.height) - y * h)   // the canvas may be taller than w×h
    ctx.scaleBy(x: rx * w, y: ry * w)
    ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
    ctx.restoreGState()
}

/// ±amount/255 of fixed-seed noise on every pixel: hides 8-bit banding in wide gradients.
func grain(_ ctx: CGContext, amount: Double) {
    guard let data = ctx.data else { return }
    let p = data.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * ctx.height)
    var seed: UInt64 = 0x9E3779B97F4A7C15
    for i in stride(from: 0, to: ctx.bytesPerRow * ctx.height, by: 4) {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        let n = (Double(seed >> 40) / Double(1 << 24) - 0.5) * 2 * amount
        for k in 0..<3 { p[i + k] = UInt8(max(0, min(255, (Double(p[i + k]) + n).rounded()))) }
    }
}

func save(_ ctx: CGContext, _ url: URL) {
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
}

/// Relative luminance (WCAG) of the average colour in a rectangle given in points from the top-left.
func luminance(_ ctx: CGContext, scale: CGFloat, rect: CGRect) -> Double {
    let p = ctx.data!.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * ctx.height)
    var sum = [0.0, 0.0, 0.0], n = 0.0
    for y in Int(rect.minY * scale)..<Int(rect.maxY * scale) {
        for x in Int(rect.minX * scale)..<Int(rect.maxX * scale) {
            let i = y * ctx.bytesPerRow + x * 4   // bitmap memory starts at the top row
            for k in 0..<3 { sum[k] += Double(p[i + k]) / 255 }
            n += 1
        }
    }
    let lin = sum.map { v -> Double in let c = v / n; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]
}

// MARK: - Installer window (720×480 @2x)

func installer(dark: Bool) -> CGContext {
    let w: CGFloat = 1440, h: CGFloat = 960
    let ctx = makeContext(Int(w), Int(h))
    if dark {
        base(ctx, w, h, night1, night2)
        glow(ctx, w, h, coral, x: 0.02, y: 0.02, rx: 0.55, ry: 0.55, alpha: 0.42)
        glow(ctx, w, h, violet, x: 1.0, y: 1.02, rx: 0.62, ry: 0.62, alpha: 0.55)
    } else {
        base(ctx, w, h, RGB(r: 1.0, g: 0.985, b: 0.975), RGB(r: 0.975, g: 0.965, b: 1.0))
        glow(ctx, w, h, coral, x: 0.0, y: 0.0, rx: 0.55, ry: 0.55, alpha: 0.30)
        glow(ctx, w, h, violet, x: 1.0, y: 1.02, rx: 0.62, ry: 0.62, alpha: 0.24)
        glow(ctx, w, h, spark, x: 0.86, y: 0.08, rx: 0.22, ry: 0.22, alpha: 0.28)
    }
    grain(ctx, amount: dark ? 1.6 : 1.2)
    return ctx
}

// MARK: - Disk image window (660×400)

// The installer icon sits in the middle; Finder writes its name under it in black (light mode) or
// white (dark mode). The light it stands in is a mid-tone, so the name reads in both.
let dmgIcon = CGPoint(x: 330, y: 180)       // icon centre, points from the top-left
let dmgLabel = CGRect(x: 262, y: 252, width: 136, height: 20)

func dmg(scale: CGFloat) -> CGContext {
    // Laid out for a 660×400 window; the picture runs on past it so a window that ends up a little
    // larger (title bar heights differ between macOS versions) never shows an empty edge.
    let w = 660 * scale, h = 400 * scale
    let ctx = makeContext(Int(760 * scale), Int(500 * scale))
    base(ctx, w, h, night1, night2)
    // A pool of light the icon stands in — Lumi-grab — brightest where Finder writes the name.
    let cx = dmgIcon.x / 660, cy = dmgLabel.midY / 400
    glow(ctx, w, h, violet, x: cx, y: cy - 0.05, rx: 0.56, ry: 0.36, alpha: 1.0)
    glow(ctx, w, h, lilac, x: cx, y: cy, rx: 0.34, ry: 0.16, alpha: 0.85)
    glow(ctx, w, h, coral, x: cx, y: cy + 0.02, rx: 0.26, ry: 0.07, alpha: 0.22)
    // Faint corner glows, the same as the installer window.
    glow(ctx, w, h, coral, x: 0.0, y: 0.0, rx: 0.40, ry: 0.40, alpha: 0.22)
    glow(ctx, w, h, violet, x: 1.0, y: 1.0, rx: 0.40, ry: 0.40, alpha: 0.25)
    grain(ctx, amount: 1.4)
    return ctx
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".", isDirectory: true)
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

save(installer(dark: false), out.appendingPathComponent("installer-light.png"))
save(installer(dark: true), out.appendingPathComponent("installer-dark.png"))
let one = dmg(scale: 1), two = dmg(scale: 2)
save(one, out.appendingPathComponent("dmg-background.png"))
save(two, out.appendingPathComponent("dmg-background@2x.png"))

let L = luminance(two, scale: 2, rect: dmgLabel)
let onWhite = 1.05 / (L + 0.05), onBlack = (L + 0.05) / 0.05
print(String(format: "dmg label area: luminance %.3f — white text %.1f:1, black text %.1f:1", L, onWhite, onBlack))
