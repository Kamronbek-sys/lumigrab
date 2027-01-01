import AppKit
import SwiftUI

/// The first launch: what the app still needs, on needlework.
struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let t = model.tools
        ZStack {
            SuzaniFill(underButtons: true)
            VStack(spacing: 14) {
                Image(nsImage: AppIcon.shared.image).resizable().interpolation(.high).frame(width: 64, height: 64).accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text(L("setup.welcome")).font(.title.weight(.bold))
                    Text(L("setup.sub")).foregroundStyle(Theme.dim)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    part(L("c.engine"), L("c.engine.d"), t.ytdlp != nil, "yt-dlp_macos")
                    part(L("c.video"), L("c.video.d"), t.ffmpeg != nil, "ffmpeg")
                    part(L("c.probe"), L("c.probe.d"), t.ffprobe != nil, "ffprobe")
                    part(L("c.js"), L("c.js.d"), t.hasJSRuntime, "deno")
                }
                if model.installing {
                    VStack(spacing: 9) {
                        LoadBar(value: model.installProgress, height: 12)
                        Text(model.installStatus).font(.callout).monospacedDigit().foregroundStyle(Theme.dim)
                    }
                } else {
                    Button { Task { await model.installTools() } } label: {
                        model.installError == nil ? Label(L("setup.install"), systemImage: "arrow.down.to.line") : Label(L("retry"), systemImage: "arrow.clockwise")
                    }
                        .buttonStyle(PrimaryButtonStyle(wide: true, height: 44))
                        .keyboardShortcut(.defaultAction)
                }
                if let e = model.installError {
                    Label(e, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 4) {
                    Text(L("setup.foot")).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    Button(L("checkAgain")) { Task { await model.refreshTools() } }.buttonStyle(LinkButtonStyle()).disabled(model.installing)
                }
                .font(.caption)
                .foregroundStyle(Theme.dim)
            }
            .padding(26)
            .frame(width: 440)
            .background { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.background).strokeBorder(Theme.line, lineWidth: 1) }
            .shadow(color: .black.opacity(0.35), radius: 28, y: 12)
            .padding(.vertical, 20)
        }
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A line of the list tells how things stand, in words. Round marks looked like boxes to tick:
    /// people clicked them, nothing happened, and the button below was left alone.
    private func part(_ name: String, _ about: String, _ there: Bool, _ program: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).fontWeight(.medium)
                Text(about).font(.caption).foregroundStyle(Theme.dim)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            state(there ? .done : model.parts[program]).font(.callout).monospacedDigit().lineLimit(1).fixedSize()
        }
        .frame(minHeight: 40)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private func state(_ s: AppModel.PartState?) -> Text {
        switch s {
        case .done: Text(L("installed")).foregroundStyle(Theme.good)
        case .loads(let percent): Text("\(percent)%").foregroundStyle(Theme.ink)
        case .waits: Text(L("dl.waits")).foregroundStyle(Theme.dim)
        case .failed: Text(L("notif.failed")).foregroundStyle(Theme.warn)
        case nil: Text(L("notInstalled")).foregroundStyle(Theme.dim)
        }
    }
}
