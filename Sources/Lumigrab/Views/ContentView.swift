import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if !model.tools.checked {
                ProgressView(L("setup.checking"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !model.tools.ready {
                SetupView()
            } else {
                MainView()
            }
        }
        .task { await model.refreshTools() }
        .onAppear { AppIcon.shared.startObserving() }
        .environment(\.layoutDirection, Localizer.shared.isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, Localizer.shared.locale)
        .alert(model.alert?.title ?? "", isPresented: Binding(get: { model.alert != nil },
                                                              set: { if !$0 { model.alert = nil } })) {
            Button(L("ok")) { model.alert = nil }
        } message: {
            Text(model.alert?.message ?? "")
        }
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: Tab = .options

    enum Tab: Hashable { case options, formats }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                URLBar()
                Divider()
                VStack(alignment: .leading, spacing: 14) {
                    InfoArea()
                    Picker("", selection: $tab) {
                        Text(L("tab.settings")).tag(Tab.options)
                        Text(formatsTabTitle).tag(Tab.formats)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 420)
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)

                Group {
                    switch tab {
                    case .options: OptionsView()
                    case .formats: FormatsView()
                    }
                }
                .frame(maxHeight: .infinity)

                Divider()
                DownloadBar()
            }
            .frame(minWidth: 640, maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))

            QueueView()
                .frame(minWidth: 320, idealWidth: 380, maxWidth: 560, maxHeight: .infinity)
        }
        .navigationTitle("Lumigrab")
        .navigationSubtitle(L("app.subtitle"))
        .toolbar { MainToolbar() }
        .dropDestination(for: URL.self) { urls, _ in
            guard let u = urls.first else { return false }
            model.urlText = u.absoluteString
            model.analyze()
            return true
        }
        .onChange(of: model.formatsTabRequest) { _, _ in tab = .formats }
        .onChange(of: model.options.mode) { _, mode in
            if mode == .manual, model.currentInfo != nil { tab = .formats }
        }
    }

    private var formatsTabTitle: String {
        if let n = model.currentInfo?.formats.count, n > 0 { return L("tab.formatsN", "\(n)") }
        return L("tab.formats")
    }
}

struct MainToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                NSWorkspace.shared.open(model.options.outputURL)
            } label: {
                Label(L("folder"), systemImage: "folder")
            }
            .help(L("folder.help"))
        }
    }
}

struct URLBar: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "link").foregroundStyle(.secondary)
                TextField(L("url.placeholder"), text: $model.urlText)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { model.analyze() }
                if !model.urlText.isEmpty {
                    Button {
                        model.urlText = ""
                        model.clearInfo()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                    .help(L("clear"))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(focused ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: focused ? 2 : 1)
            )

            Button {
                model.pasteAndAnalyze()
            } label: {
                Label(L("paste"), systemImage: "doc.on.clipboard")
            }
            .controlSize(.large)
            .help(L("paste.help"))

            Button {
                model.analyze()
            } label: {
                if model.isAnalyzing {
                    ProgressView().controlSize(.small).frame(width: 60)
                } else {
                    Label(L("analyze"), systemImage: "sparkle.magnifyingglass")
                }
            }
            .controlSize(.large)
            .disabled(model.urlText.trimmed.isEmpty || model.isAnalyzing)
            .help(L("analyze.help"))
        }
        .padding(16)
        .onAppear { focused = true }
    }
}

struct DownloadBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let s = model.summary
        let analysed = model.currentInfo != nil && !model.isAnalyzing
        let isHDR = model.predicted?.video?.isHDR == true
        HStack(spacing: 14) {
            Image(systemName: model.options.mode == .audioOnly ? "music.note" : "film.stack")
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(isHDR ? s.title.replacingOccurrences(of: " · HDR", with: "") : s.title).font(.headline)
                    if isHDR { HDRBadge() }
                }
                if analysed {
                    Text(s.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 12)
            if analysed {
            Button {
                model.startDownload()
            } label: {
                Label(L("download"), systemImage: "arrow.down.circle.fill")
                    .font(.headline)
            }
            // Own style: the label stays readable in dark mode and when the window isn't active.
            .buttonStyle(AccentCapsuleButtonStyle())
            .disabled(!model.canDownload)
            .help(L("download.help"))
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.easeOut(duration: 0.2), value: analysed)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }
}


struct AccentCapsuleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? Color.white : Color.white.opacity(0.75))
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .background(Capsule().fill(isEnabled ? Color.accentColor : Color.gray.opacity(0.55)))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Capsule())
    }
}

/// Language menu: follow the Mac, or pick one of the translations.
struct LanguagePicker: View {
    var body: some View {
        let loc = Localizer.shared
        Picker(L("language"), selection: Binding(get: { loc.override ?? "" },
                                                 set: { loc.override = $0.isEmpty ? nil : $0 })) {
            Text(L("lang.system")).tag("")
            Divider()
            ForEach(Localizer.languages) { Text($0.name).tag($0.code) }
        }
    }
}
