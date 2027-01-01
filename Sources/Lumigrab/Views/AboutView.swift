import AppKit
import SwiftUI

/// The app's card: its icon on the hem of the needlework, the name, the version, and whose work is in it.
struct AboutView: View {
    @State private var showCredits: Bool

    init(showCredits: Bool = false) {
        _showCredits = State(initialValue: showCredits)
    }

    private static let parts = [("yt-dlp", "The Unlicense"), ("FFmpeg", "GNU GPL v3 / LGPL"), ("Deno", "MIT License")]

    var body: some View {
        VStack(spacing: 0) {
            BouncingIcon()
            VStack(spacing: 0) {
                Text("Lumigrab").font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.ink)
                Text(L("about.version", AboutApp.version)).font(.title3).foregroundStyle(Theme.dim).textSelection(.enabled).padding(.top, 3)
                HStack(spacing: 6) {
                    Text(L("about.author")).foregroundStyle(Theme.dim)
                    Button { Author.openTelegram() } label: { Label(Author.username, systemImage: "paperplane.fill").labelStyle(.titleAndIcon) }
                        .buttonStyle(LinkButtonStyle())
                        .help("t.me/" + Author.username)
                }
                .padding(.top, 12)
                credits.padding(.top, 20)
                Text(AboutApp.copyright).font(.caption).foregroundStyle(Theme.dim).padding(.top, 16)
            }
            .padding(EdgeInsets(top: 12, leading: 32, bottom: 22, trailing: 32))
        }
        .frame(width: 440)
        // The window always takes exactly the height the content needs, so it grows when the licences open.
        .fixedSize(horizontal: false, vertical: true)
        .background { Theme.background.ignoresSafeArea() }
        .environment(\.layoutDirection, Localizer.shared.isRTL ? .rightToLeft : .leftToRight)
    }

    private var credits: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { showCredits.toggle() } label: {
                HStack {
                    Text(L("about.ack")).fontWeight(.medium).foregroundStyle(Theme.ink)
                    Spacer()
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Theme.dim).rotationEffect(.degrees(showCredits ? 180 : 0))
                }
                .padding(.horizontal, 14)
                .frame(height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showCredits {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("about.ackText")).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    ForEach(Self.parts, id: \.0) { part in
                        HStack { Text(part.0).fontWeight(.medium).foregroundStyle(Theme.ink); Spacer(); Text(part.1).foregroundStyle(Theme.dim) }
                    }
                }
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 2, leading: 14, bottom: 14, trailing: 14))
            }
        }
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.5))
    }
}

/// Opens the author's Telegram: in the Telegram app when it's installed, otherwise in the browser.
enum Author {
    static let username = "kdsaidov"

    static func openTelegram() {
        let app = URL(string: "tg://resolve?domain=\(username)")!
        if NSWorkspace.shared.urlForApplication(toOpen: app) != nil {
            NSWorkspace.shared.open(app)
        } else {
            NSWorkspace.shared.open(URL(string: "https://t.me/\(username)")!)
        }
    }
}

// MARK: - The app icon as a bouncing ball

/// A tiny physics simulation: gravity, bounces that lose energy, squash on landing,
/// and a sideways push and spin depending on where the icon is clicked.
@MainActor @Observable
final class BounceModel {
    private(set) var x = 0.0          // sideways offset (pt)
    private(set) var y = 0.0          // height above the floor (pt)
    private(set) var angle = 0.0      // degrees
    private(set) var squash = 0.0     // > 0 flattened, < 0 stretched

    @ObservationIgnored private var vx = 0.0
    @ObservationIgnored private var vy = 0.0
    @ObservationIgnored private var spin = 0.0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var last = Date()

    private let gravity = 2600.0      // pt/s²
    private let bounce = 0.62         // share of speed kept after hitting the floor
    private let top = 88.0            // pt: no higher, or it would leave the window
    private let wall = 150.0          // how far it may roll sideways

    var scaleX: Double { (1 + squash * 0.7) * (1 - stretch / 2) }
    var scaleY: Double { (1 - squash * 0.6) * (1 + stretch) }
    private var stretch: Double { y > 0 ? min(abs(vy) / 6000, 0.08) : 0 }

    /// `dx`: where the click landed, -1 (left edge) … 1 (right edge).
    func kick(dx: Double) {
        // Each extra click while in the air throws it higher, but never past the top.
        vy = min(y > 0.5 || vy > 0 ? max(vy, 0) + 380 : 600, (2 * gravity * max(top - y, 0)).squareRoot())
        vx += -dx * 260
        spin += -dx * 520
        squash = -0.12
        start()
    }

    private func start() {
        guard timer == nil else { return }
        last = Date()
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func step() {
        let now = Date()
        let dt = min(now.timeIntervalSince(last), 1.0 / 30)
        last = now

        vy -= gravity * dt
        y += vy * dt
        x += vx * dt
        angle += spin * dt

        if abs(x) > wall {
            x = x > 0 ? wall : -wall
            vx = -vx * 0.7
            spin = -spin * 0.6
        }
        if y <= 0 {
            y = 0
            if vy < 0 {
                let impact = -vy
                vy = impact * bounce
                squash = min(impact / 2600, 0.32)
                vx *= 0.8
                spin *= 0.7
                if vy < 90 { vy = 0 }
            }
        }
        let upright = (angle / 360).rounded() * 360
        if y == 0 && vy == 0 {
            // On the floor: friction, roll back to the middle, stand upright.
            vx *= pow(0.02, dt)
            spin *= pow(0.005, dt)
            x += -x * min(dt * 4, 1)
            angle += (upright - angle) * min(dt * 7, 1)
        }
        squash += -squash * min(dt * 14, 1)

        if y == 0 && vy == 0 && abs(x) < 0.3 && abs(vx) < 2 && abs(angle - upright) < 0.3 && abs(squash) < 0.003 {
            x = 0; vx = 0; spin = 0; angle = 0; squash = 0
            timer?.invalidate()
            timer = nil
        }
    }
}

/// The icon stands on the hem of the needlework; a click throws it up in front of the flowers.
struct BouncingIcon: View {
    @State private var ball = BounceModel()
    private let size = 112.0
    private let cloth = 142.0, below = 34.0

    /// Where on the icon the mouse is: -1 (left edge) … 1 (right edge). The keyboard and VoiceOver press the middle.
    private var side: Double {
        guard let e = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(e.type), let window = e.window else { return 0 }
        return max(-1, min(1, (e.locationInWindow.x - window.frame.width / 2 - ball.x) / (size / 2)))
    }

    var body: some View {
        let lift = min(ball.y / 88, 1)
        ZStack(alignment: .bottom) {
            Ellipse()
                .fill(.black.opacity(0.28 * (1 - lift * 0.7)))
                .frame(width: size * (0.72 - lift * 0.3), height: 12)
                .blur(radius: 5)
                .offset(x: ball.x, y: 2)
            Button { ball.kick(dx: side) } label: {
                Image(nsImage: AppIcon.shared.image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
                    .contentShape(Rectangle())
            }
                .buttonStyle(.plain)
                .rotationEffect(.degrees(ball.angle))
                .scaleEffect(x: ball.scaleX, y: ball.scaleY, anchor: .bottom)
                .offset(x: ball.x, y: -ball.y)
                .help(L("about.tap"))
                .accessibilityLabel(L("about.tap"))
        }
        .frame(maxWidth: .infinity)
        .frame(height: cloth + below, alignment: .bottom)
        // Up to the top of the window, behind its three buttons.
        .background(alignment: .top) { SuzaniFill(underButtons: true).padding(.bottom, below).ignoresSafeArea(edges: .top) }
    }
}
