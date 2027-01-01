import AppKit
import SwiftUI

/// Progress in the app's own colour, and a paler one while nothing moves.
struct LoadBar: View {
    var value: Double
    var running = true
    var height: CGFloat = 8
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let part = min(max(value, 0), 1), shape = RoundedRectangle(cornerRadius: height * 0.35, style: .continuous)
        shape.fill(Theme.raised)
            .overlay { Gliding(part: part, color: NSColor(Theme.brand).withAlphaComponent(running ? 1 : 0.5), backwards: direction == .rightToLeft, glides: !still) }
            .frame(height: height)
            .clipShape(shape)
            .accessibilityElement()
            .accessibilityValue("\(Int(part * 100))%")
    }
}

/// The part that is done. The system moves it from one step to the next by itself. Drawn by the window instead, it kept the app busy
/// for every single frame as long as anything was being downloaded: 40 to 70 % of the time.
private struct Gliding: NSViewRepresentable {
    let part: Double, color: NSColor, backwards: Bool, glides: Bool

    func makeNSView(context: Context) -> Strip { Strip() }
    func updateNSView(_ v: Strip, context: Context) { v.show(part, color, backwards: backwards, glides: glides) }

    final class Strip: NSView {
        private let bar = CALayer()
        private var part = 0.0, color = NSColor.clear, backwards = false

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.addSublayer(bar)
        }
        required init?(coder: NSCoder) { fatalError() }

        private var place: CGRect {
            let w = part > 0 ? max(bounds.width * part, 4) : 0
            return CGRect(x: backwards ? bounds.width - w : 0, y: 0, width: w, height: bounds.height)
        }

        func show(_ new: Double, _ c: NSColor, backwards b: Bool, glides: Bool) {
            // Back to the beginning it goes at once.
            let moves = glides && new > part && part > 0 && bounds.width > 0
            part = new; color = c; backwards = b
            move(moves ? 0.4 : 0)
        }

        private func move(_ time: Double) {
            CATransaction.begin()
            CATransaction.setDisableActions(time == 0)
            CATransaction.setAnimationDuration(time)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
            effectiveAppearance.performAsCurrentDrawingAppearance { bar.backgroundColor = color.cgColor }
            bar.frame = place
            CATransaction.commit()
        }

        override func layout() { super.layout(); move(0) }
        override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); move(0) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// Only for pictures of the window: on the screen the layer shows it.
        override func draw(_ dirtyRect: NSRect) {
            guard !NSGraphicsContext.currentContextDrawingToScreen() else { return }
            color.setFill()
            place.fill()
        }
    }
}
