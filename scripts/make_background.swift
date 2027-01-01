// Draws the picture behind the disk image's window in Finder: needlework above, and a shelf on which the installer stands.
// Usage: scripts/make_background.sh <output-dir>
//
//   dmg-background.png / dmg-background@2x.png   660×400 pt, drawn 760×500 so that a larger window has no empty edge
import AppKit
import SwiftUI

@main
struct MakeBackground {
    /// The middle of the icon (128 pt) in points from the top left, as in make_dmg.sh; Finder writes the name below it.
    static let icon = CGPoint(x: 330, y: 234), label = CGRect(x: 262, y: 306, width: 136, height: 20)
    static let hem = 284.0
    /// Finder writes the name in black, or in white when the Mac is dark; on this red both can be read.
    static let shelf = 0xDE2961

    @MainActor
    static func main() async {
        _ = NSApplication.shared
        let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".", isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let look = Suzani.Look(strip: true, night: false)
        await Suzani.shared.draw(look)
        guard let cloth = Suzani.shared.drawn[look] else { print("The needlework couldn't be drawn"); exit(1) }
        let wide = look.size.width * hem / look.size.height
        let view = ZStack(alignment: .topLeading) {
            Color(hex: shelf)
            Image(nsImage: cloth).resizable().interpolation(.high).frame(width: wide, height: hem).offset(x: icon.x - wide / 2)
            LinearGradient(colors: [.black.opacity(0.2), .clear], startPoint: .top, endPoint: .bottom).frame(height: 7).offset(y: hem)
        }
        .frame(width: 760, height: 500, alignment: .topLeading)
        .clipped()
        for (scale, name) in [(1.0, "dmg-background.png"), (2.0, "dmg-background@2x.png")] {
            let renderer = ImageRenderer(content: view)
            renderer.scale = scale
            guard let picture = renderer.cgImage, let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) else { print("No picture"); exit(1) }
            try! png.write(to: out.appendingPathComponent(name))
        }
        let light = luminance(shelf), white = 1.05 / (light + 0.05), black = (light + 0.05) / 0.05
        print(String(format: "the installer's name on the shelf: white %.1f:1, black %.1f:1", white, black))
        guard label.minY > hem + 7, white >= 4.5, black >= 4.5 else { print("The name can't be read well enough"); exit(1) }
    }

    /// Relative luminance (WCAG).
    static func luminance(_ hex: Int) -> Double {
        func part(_ shift: Int) -> Double { let c = Double(hex >> shift & 255) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * part(16) + 0.7152 * part(8) + 0.0722 * part(0)
    }
}
