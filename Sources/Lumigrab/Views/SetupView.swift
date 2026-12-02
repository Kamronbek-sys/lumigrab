import AppKit
import SwiftUI

struct SetupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let t = model.tools
        ScrollView {
            VStack(spacing: 22) {
                Image(nsImage: AppIcon.shared.image)
                    .resizable()
                    .frame(width: 112, height: 112)
                    .shadow(color: .black.opacity(0.15), radius: 10, y: 4)

                VStack(spacing: 8) {
                    Text(L("setup.welcome")).font(.largeTitle.weight(.bold))
                    Text(L("setup.sub"))
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 0) {
                    ComponentRow(name: L("c.engine"), detail: L("c.engine.d"), ok: t.ytdlp != nil)
                    Divider()
                    ComponentRow(name: L("c.video"), detail: L("c.video.d"), ok: t.ffmpeg != nil)
                    Divider()
                    ComponentRow(name: L("c.probe"), detail: L("c.probe.d"), ok: t.ffprobe != nil)
                    Divider()
                    ComponentRow(name: L("c.js"), detail: L("c.js.d"), ok: t.hasJSRuntime)
                }
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
                .frame(maxWidth: 600)

                if model.installing {
                    VStack(spacing: 8) {
                        ProgressView(value: model.installProgress)
                        Text(model.installStatus).font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 420)
                } else {
                    Button {
                        Task { await model.installTools() }
                    } label: {
                        Label(L("setup.install"), systemImage: "arrow.down.app.fill")
                            .font(.headline)
                            .padding(.horizontal, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.extraLarge)
                }

                if let e = model.installError {
                    Label(e, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .frame(maxWidth: 600)
                }

                VStack(spacing: 10) {
                    Text(L("setup.foot")).multilineTextAlignment(.center)
                    Button(L("checkAgain")) { Task { await model.refreshTools() } }
                        .disabled(model.installing)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 600)
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct ComponentRow: View {
    let name: String
    let detail: String
    let ok: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title2)
                .foregroundStyle(ok ? .green : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Text(ok ? L("installed") : L("notInstalled"))
                .font(.caption)
                .foregroundStyle(ok ? .secondary : .tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
