import AppKit
import SwiftUI

struct AboutView: View {
    @State private var showCredits: Bool

    init(showCredits: Bool = false) {
        _showCredits = State(initialValue: showCredits)
    }

    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
    }
    private var copyright: String {
        (Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String) ?? "© 2026 Lumigrab"
    }

    var body: some View {
        VStack(spacing: 0) {
            BouncingIcon()

            Text("Lumigrab")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .padding(.top, 6)

            HStack(spacing: 5) {
                Text(L("about.author")).foregroundStyle(.secondary)
                Button {
                    Author.openTelegram()
                } label: {
                    Label("kdsaidov", systemImage: "paperplane.fill")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.link)
                .help("t.me/kdsaidov")
            }
            .font(.title3)
            .padding(.top, 6)

            Text(L("about.version", version))
                .foregroundStyle(.secondary)
                .padding(.top, 14)
            Text(copyright)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 3)

            Divider().padding(.vertical, 18)

            DisclosureGroup(isExpanded: $showCredits) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("about.ackText"))
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("• yt-dlp — The Unlicense")
                        Text("• FFmpeg — GNU GPL v3 / LGPL (ffmpeg.org)")
                        Text("• Deno — MIT License")
                    }
                    .font(.callout.monospaced())
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                .padding(.top, 8)
            } label: {
                Text(L("about.ack")).font(.callout.weight(.medium))
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 20)
        .padding(.bottom, 28)
        .frame(width: 500)
        // The window always takes exactly the height the content needs, so it grows when the licences open.
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.layoutDirection, Localizer.shared.isRTL ? .rightToLeft : .leftToRight)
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
    private let maxRise = 760.0       // pt/s → about 110 pt high
    private let wall = 150.0          // how far it may roll sideways

    var scaleX: Double { (1 + squash * 0.7) * (1 - stretch / 2) }
    var scaleY: Double { (1 - squash * 0.6) * (1 + stretch) }
    private var stretch: Double { y > 0 ? min(abs(vy) / 6000, 0.08) : 0 }

    /// `dx`: where the click landed, -1 (left edge) … 1 (right edge).
    func kick(dx: Double) {
        // Each extra click while in the air throws it higher, up to a limit.
        vy = y > 0.5 || vy > 0 ? min(max(vy, 0) + 380, maxRise) : 600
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

struct BouncingIcon: View {
    @State private var ball = BounceModel()
    private let size = 128.0
    private let room = 112.0

    var body: some View {
        let lift = min(ball.y / room, 1)
        ZStack(alignment: .bottom) {
            // Soft spotlight behind, so the empty space above reads as a stage.
            RadialGradient(colors: [Color.accentColor.opacity(0.16), .clear], center: .bottom,
                           startRadius: 10, endRadius: 210)
                .frame(height: size + room)
            Ellipse()
                .fill(.black.opacity(0.28 * (1 - lift * 0.7)))
                .frame(width: size * (0.72 - lift * 0.3), height: 14)
                .blur(radius: 5)
                .offset(x: ball.x, y: 6)
            Image(nsImage: AppIcon.shared.image)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { p in
                    ball.kick(dx: (p.x - size / 2) / (size / 2))
                }
                .rotationEffect(.degrees(ball.angle))
                .scaleEffect(x: ball.scaleX, y: ball.scaleY, anchor: .bottom)
                .offset(x: ball.x, y: -ball.y)
                .help(L("about.tap"))
        }
        .frame(maxWidth: .infinity)
        .frame(height: size + room, alignment: .bottom)
    }
}
