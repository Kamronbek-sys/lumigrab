import SwiftUI

/// The table of every stream the site has, for those who want one of them exactly.
struct FormatsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(model.currentInfo?.title ?? L("exact.title")).font(.title3.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Button(L("close")) { dismiss() }.buttonStyle(SoftButtonStyle()).keyboardShortcut(.cancelAction)
            }
            FormatsView().frame(maxHeight: .infinity)
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) { ManualCode() }.frame(maxWidth: 420)
                Spacer(minLength: 0)
                Button { model.fetch(nil); dismiss() } label: { Label(L("download"), systemImage: "arrow.down.to.line") }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.options.mode != .manual || model.manualSpec.trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 880, height: 600)
        .background(Theme.background)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .environment(\.layoutDirection, Localizer.shared.isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, Localizer.shared.locale)
    }
}

/// Finds a channel by its name or its link. The channels come while the name is being typed.
struct AddChannelSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        let picker = model.picker
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L("ch.add")).font(.title3.weight(.semibold))
                Spacer()
                Button(L("close")) { dismiss() }.buttonStyle(SoftButtonStyle()).keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 10) {
                ZStack {
                    if picker.isAsking { ProgressView().controlSize(.small) } else { Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim).accessibilityHidden(true) }
                }
                .frame(width: 18)
                TextField(L("ch.prompt"), text: $text, prompt: Text(L("ch.prompt")).foregroundStyle(Theme.dim))
                    .textFieldStyle(.plain).focused($typing)
                    .onSubmit { if let c = picker.marked { model.follow(c) } else { picker.now(text) } }
                    .onChange(of: text) { old, new in picker.type(new, before: old, live: model.suggest.isOn) }
                    .onKeyPress(.downArrow) { picker.move(1) ? .handled : .ignored }
                    .onKeyPress(.upArrow) { picker.move(-1) ? .handled : .ignored }
                Button(L("find.go")) { picker.now(text) }.buttonStyle(PrimaryButtonStyle(height: 30)).disabled(text.trimmed.isEmpty).padding(.trailing, -5)
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Group {
                if let problem = picker.problem {
                    ProblemBox(text: problem) { picker.now(text) }
                } else if let found = picker.found, !found.isEmpty {
                    list(found)
                } else if picker.isAsking {
                    ProgressView().controlSize(.small)
                } else if picker.found != nil {
                    ContentUnavailableView.search(text: picker.answered)
                } else {
                    Text(L("ch.addText")).foregroundStyle(Theme.dim).multilineTextAlignment(.center).frame(maxWidth: 340)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(20)
        .frame(width: 500, height: 470)
        .background(Theme.background)
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .environment(\.layoutDirection, Localizer.shared.isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, Localizer.shared.locale)
        .onAppear { typing = true }
        .onDisappear { picker.stop() }
    }

    private func list(_ channels: [Channel]) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(channels) { c in
                        ChannelRow(channel: c, on: model.picker.marked == c, followed: model.channels[c.link] != nil) { model.follow(c) }
                    }
                    if channels.count >= 8 { ListEnd(tail: model.picker.tail?.tail, count: channels.count) { model.picker.more(again: $0) } }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: model.picker.marked) { _, c in if let c { scroll.scrollTo(c.id) } }
        }
        .padding(.horizontal, -8)
    }
}

/// A channel that was found; a click anywhere on the line follows it.
private struct ChannelRow: View {
    let channel: Channel
    let on: Bool
    let followed: Bool
    let follow: () -> Void
    @State private var over = false

    var body: some View {
        Button { if !followed { follow() } } label: {
            HStack(spacing: 12) {
                Portrait(channel: channel, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(channel.name).fontWeight(.semibold)
                    if let n = channel.followers { Text(L("ch.followers", Fmt.count(n))).font(.callout).foregroundStyle(Theme.dim) }
                }
                Spacer(minLength: 0)
                if followed {
                    Label(L("ch.following"), systemImage: "checkmark").font(.callout.weight(.medium)).foregroundStyle(Theme.good).fixedSize()
                } else {
                    Text(L("ch.follow")).font(.callout.weight(.semibold)).foregroundStyle(on || over ? Color.white : Theme.accent).fixedSize()
                        .padding(.horizontal, 12).frame(height: 28)
                        .background(on || over ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Theme.raised), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 52)
            .background(on ? Theme.ink.opacity(0.09) : over ? Theme.ink.opacity(0.045) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}
