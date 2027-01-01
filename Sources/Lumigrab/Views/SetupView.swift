import AppKit
import SwiftUI

/// The first launch: what the app still needs, on needlework.
struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let t = model.tools
        ZStack {
            SuzaniFill(underButtons: true)
            VStack(spacing: 18) {
                Image(nsImage: AppIcon.shared.image).resizable().interpolation(.high).frame(width: 84, height: 84).accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text(L("setup.welcome")).font(.title.weight(.bold))
                    Text(L("setup.sub")).foregroundStyle(Theme.dim)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    part(L("c.engine"), L("c.engine.d"), t.ytdlp != nil)
                    part(L("c.video"), L("c.video.d"), t.ffmpeg != nil)
                    part(L("c.probe"), L("c.probe.d"), t.ffprobe != nil)
                    part(L("c.js"), L("c.js.d"), t.hasJSRuntime)
                }
                if model.installing {
                    VStack(spacing: 9) {
                        LoadBar(value: model.installProgress, height: 12)
                        Text(model.installStatus).font(.callout).monospacedDigit().foregroundStyle(Theme.dim)
                    }
                } else {
                    Button { Task { await model.installTools() } } label: { Label(L("setup.install"), systemImage: "arrow.down.to.line") }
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

    private func part(_ name: String, _ about: String, _ ok: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed").foregroundStyle(ok ? Theme.good : Theme.dim)
            Text(name).fontWeight(.medium)
            Spacer(minLength: 8)
            Text(about).font(.callout).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(minHeight: 32)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityValue(ok ? L("installed") : L("notInstalled"))
    }
}
