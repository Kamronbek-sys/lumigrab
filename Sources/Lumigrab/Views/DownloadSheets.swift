import SwiftUI

/// A finished file can be dragged from the list into Finder, a message or an editor.
struct DragsOut: ViewModifier {
    let file: URL?

    func body(content: Content) -> some View {
        if let file {
            content.onDrag { Self.provider(file) } preview: {
                Label(file.lastPathComponent, systemImage: "film").lineLimit(1).padding(10).frame(maxWidth: 260)
            }
        } else {
            content
        }
    }

    static func provider(_ file: URL) -> NSItemProvider { NSItemProvider(object: file as NSURL) }
}

/// What each finished file really contains: quality, codecs, HDR metadata and every audio track.
struct MediaSheet: View {
    let task: DownloadTask
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("mi.title")).font(.headline)
            Text(task.title).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(task.media, id: \.path) { m in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: m.video == nil ? "waveform" : "film")
                                Text(m.fileName).font(.callout.weight(.semibold)).lineLimit(2).textSelection(.enabled)
                                if let h = m.video?.hdr { HDRBadge(text: h, size: 9) }
                            }
                            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                                ForEach(Array(m.detailLines.enumerated()), id: \.offset) { _, row in
                                    GridRow {
                                        Text(row.0).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                                        Text(row.1).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .font(.callout)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.raised.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            HStack {
                Spacer()
                Button(L("close")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620, height: 520)
    }
}

struct LogSheet: View {
    let task: DownloadTask
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("log.title", task.title)).font(.headline).lineLimit(1)
            ScrollView {
                Text(task.log.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Button(L("copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(task.log.joined(separator: "\n"), forType: .string)
                }
                Spacer()
                Button(L("close")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 720, height: 480)
    }
}
