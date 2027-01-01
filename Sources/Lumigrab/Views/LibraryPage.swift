import QuickLookThumbnailing
import SwiftUI

/// Everything the app has saved that is still on this Mac.
struct LibraryPage: View {
    @Environment(AppModel.self) private var model
    @State private var kind = Kind.all
    @State private var search = ""

    enum Kind { case all, video, music }

    var body: some View {
        let lib = model.library
        let shown = lib.files.filter { (kind == .all || (kind == .music) == $0.isMusic) && (search.trimmed.isEmpty || $0.title.localizedStandardContains(search.trimmed)) }
        VStack(spacing: 0) {
            PageHead(title: L("nav.library"), about: lib.files.isEmpty ? nil : L("lib.count", "\(shown.count)") + ", " + Fmt.bytes(shown.reduce(0) { $0 + $1.size })) {
                if !lib.files.isEmpty {
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim)
                            TextField(L("pl.search"), text: $search).textFieldStyle(.plain)
                        }
                        .padding(.horizontal, 9)
                        .frame(width: 170, height: 30)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        Segments(selection: $kind, choices: [(.all, L("filter.all")), (.video, L("video")), (.music, L("to.music"))], label: L("col.type"), wide: false)
                    }
                }
            }
            .padding(.top, 20)
            if lib.files.isEmpty {
                if lib.ready {
                    ContentUnavailableView {
                        Label(L("lib.emptyTitle"), systemImage: "square.grid.2x2")
                    } description: {
                        Text(L("lib.emptyText"))
                    } actions: {
                        Button(L("q.emptyGo")) { model.go(.home) }.buttonStyle(PrimaryButtonStyle(height: 34))
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    ProgressView().controlSize(.small).frame(maxHeight: .infinity)
                }
            } else if shown.isEmpty {
                if search.trimmed.isEmpty { ContentUnavailableView(L("lib.noneOfKind"), systemImage: "square.grid.2x2").frame(maxHeight: .infinity) }
                else { ContentUnavailableView.search(text: search).frame(maxHeight: .infinity) }
            } else {
                PictureGrid(items: shown) { f, size, big in FileCard(file: f, size: size, big: big, chosen: model.chosenFile == f) { model.play(f, among: shown) } }
            }
        }
    }
}

private struct FileCard: View {
    @Environment(AppModel.self) private var model
    let file: SavedFile
    let size: CGSize
    let big: Bool
    let chosen: Bool
    let play: () -> Void
    @State private var over = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                model.fileID = file.path
                model.panelOpen = true
            } label: {
                FilePicture(file: file, cornerRadius: 10, maxPixel: big ? 1100 : 560)
                    .frame(width: size.width, height: size.height)
                    .overlay(alignment: .bottomLeading) { if file.isMusic { Image(systemName: "music.note").font(.caption.bold()).foregroundStyle(.white).padding(5).background(.black.opacity(0.7), in: Circle()).padding(7) } }
                    .overlay { SeenLine(place: Watch.Item.file(file).place) }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(file.title)
            .accessibilityValue(model.seen(Watch.Item.file(file).place))
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .overlay { if chosen { RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Theme.accent, lineWidth: 3).padding(-6).allowsHitTesting(false) } }
            .overlay(alignment: .bottomTrailing) {
                if over || chosen {
                    Button(action: play) {
                        Label(L("lib.play"), systemImage: "play.fill")
                            .font((big ? Font.body : .callout).weight(.semibold)).foregroundStyle(Color(hex: 0x1B1820))
                            .padding(.horizontal, big ? 14 : 10).frame(height: big ? 36 : 28)
                            .background(.white, in: RoundedRectangle(cornerRadius: big ? 11 : 8, style: .continuous))
                            .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(big ? 12 : 7)
                }
            }
            .onHover { over = $0 }
            .modifier(DragsOut(file: file.url))
            VStack(alignment: .leading, spacing: 1) {
                Text(file.title).font(big ? .system(size: 20, weight: .bold) : .callout.weight(.semibold)).lineLimit(2).help(file.title)
                Text([file.quality, Fmt.bytes(file.size)].compactMap { $0 }.joined(separator: ", ")).font(big ? .callout : .caption).monospacedDigit().foregroundStyle(Theme.dim).lineLimit(1)
                if let link = model.link(of: file) { LinkLine(link: link) }
            }
            .padding(.top, big ? 11 : 7)
            .frame(width: size.width, height: big ? GridPlan.bigWords(beside: size) : GridPlan.words, alignment: .topLeading)
        }
        .contextMenu {
            Button(L("lib.play"), action: play)
            PlayOther(file: file)
            Forget(place: Watch.Item.file(file).place)
            Button(L("showFinder")) { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
            if let link = model.link(of: file) {
                Divider()
                LinkMenu(link: link)
            }
        }
    }
}

/// The app's own player or the Mac's: the one that “Play” doesn't mean.
struct PlayOther: View {
    @Environment(AppModel.self) private var model
    let file: SavedFile
    var body: some View { Button(L(model.playsHere || file.isMusic ? "lib.other" : "lib.here")) { model.playOther(file) } }
}

/// The video begins anew next time, and the line on its picture goes away.
struct Forget: View {
    @Environment(AppModel.self) private var model
    let place: String
    var body: some View {
        if model.watch.places.share(place) != nil { Button(L("watch.forget")) { model.watch.places.drop(place) } }
    }
}

/// The cover of the video, or a picture out of the file when it comes from another site.
struct FilePicture: View {
    let file: SavedFile
    var cornerRadius: CGFloat = 10
    var maxPixel = 560
    @State private var picture: NSImage?

    var body: some View {
        if let cover = file.cover {
            Thumbnail(url: cover, cornerRadius: cornerRadius, maxPixel: maxPixel)
        } else {
            Rectangle().fill(Theme.raised)
                .overlay {
                    if let picture { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill).allowsHitTesting(false) }
                    else { Image(systemName: file.isMusic ? "music.note" : "film").font(.title).foregroundStyle(.tertiary) }
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .task(id: file.path) {
                    let ask = QLThumbnailGenerator.Request(fileAt: file.url, size: CGSize(width: maxPixel / 2, height: maxPixel / 2), scale: 2, representationTypes: .thumbnail)
                    picture = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: ask).nsImage
                }
        }
    }
}
