import SwiftUI

/// What belongs to the app rather than to one download.
struct SettingsPage: View {
    @State private var width: CGFloat = 1000

    var body: some View {
        VStack(spacing: 0) {
            PageHead(title: L("tab.settings")) { EmptyView() }.padding(.top, 20)
            ScrollView {
                let gap: CGFloat = width > 900 ? 52 : 28
                HStack(alignment: .top, spacing: gap) {
                    VStack(alignment: .leading, spacing: 22) { DownloadSettings(); AccountSettings() }.frame(maxWidth: 580)
                    VStack(alignment: .leading, spacing: 22) { LookSettings(); ToolSettings() }.frame(maxWidth: 580)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

private struct Section<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.headline).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A line with its name, a word about it, and the control.
private struct Line<Control: View>: View {
    let title: String
    var about: String?
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let about { Text(about).font(.caption).foregroundStyle(Theme.dim) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            control.labelsHidden().fixedSize().layoutPriority(1)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 43)
        // As high as its words need, also where a narrow window breaks them into three lines.
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

private struct DownloadSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section(title: L("set.download")) {
            Line(title: L("tab.fast"), about: L("set.fastText")) {
                ChoiceMenu(title: L("tab.fast"), selection: $model.last, choices: model.destinations) { $0.forTitle }
            }
            Line(title: L("lib.folder"), about: Fmt.abbreviatePath(model.options.outputPath)) {
                Button(L("change")) { model.chooseOutputFolder() }.buttonStyle(SoftButtonStyle()).fixedSize()
            }
            Line(title: L("set.player"), about: L(model.playsHere ? "set.playerHere" : "set.playerText")) {
                ChoiceMenu(title: L("set.player"), selection: $model.playsHere, choices: [false, true]) { $0 ? "Lumigrab" : L("set.playerMac") }
            }
            Line(title: L("set.parts"), about: L("set.partsText")) {
                HStack(spacing: 6) {
                    Text("\(model.options.fragments)").monospacedDigit()
                    Stepper(L("set.parts"), value: $model.options.fragments, in: 1...16)
                }
                .fixedSize()
            }
            .disabled(model.options.speedLimit > 0)
            Line(title: L("set.skip"), about: L("set.skipText")) {
                Toggle(L("set.skip"), isOn: $model.options.skipDownloaded).toggleStyle(.switch).controlSize(.small).tint(Theme.brand)
            }
            Line(title: L("list.whole"), about: L("list.wholeText")) {
                Toggle(L("list.whole"), isOn: $model.options.playlist).toggleStyle(.switch).controlSize(.small).tint(Theme.brand)
            }
        }
    }
}

/// Signing in to YouTube inside the app, or a browser's cookies instead.
private struct AccountSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let browser = model.options.cookies
        Section(title: L("acc.title")) {
            Line(title: model.account.signedIn ? L("acc.in") : L("acc.not"), about: L(model.account.signedIn ? "acc.sync" : "acc.why")) {
                if model.account.signedIn {
                    Button(L("acc.out")) { model.signOut() }.buttonStyle(SoftButtonStyle()).fixedSize()
                } else {
                    Button(L("acc.short")) { model.showSignIn = true }.buttonStyle(SoftButtonStyle()).fixedSize().help(L("acc.signIn"))
                }
            }
            // Only the browsers this Mac has cookies of, and the one chosen before.
            Line(title: L("cookies"), about: browser == .none ? nil : browser.isUsable ? L("cookies.foot") : L("cookies.missing", browser.title)) {
                ChoiceMenu(title: L("cookies"), selection: $model.options.cookies, choices: CookieBrowser.allCases.filter { $0 == .none || $0 == browser || $0.isUsable }) { $0.title }
            }
        }
    }
}

private struct LookSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Look.key) private var look = Look.system

    var body: some View {
        @Bindable var suggest = model.suggest
        @Bindable var notices = Notices.shared
        let loc = Localizer.shared
        let forbidden = notices.forbidden && notices.level != .off
        Section(title: L("set.look")) {
            Line(title: L("look.title")) {
                Segments(selection: $look, choices: Look.allCases.map { ($0, $0.title) }, label: L("look.title"), wide: false).fixedSize()
            }
            Line(title: L("language")) {
                ChoiceMenu(title: L("language"), selection: Binding(get: { loc.override ?? "" }, set: { loc.override = $0.isEmpty ? nil : $0 }),
                           choices: [""] + Localizer.languages.map(\.code)) { code in code.isEmpty ? L("lang.system") : Localizer.languages.first { $0.code == code }?.name ?? code }
            }
            Line(title: L("notif.title"), about: L(forbidden ? "notif.forbidden" : "notif.text")) {
                if forbidden {
                    Button(L("notif.allow")) { notices.openSystemSettings() }.buttonStyle(SoftButtonStyle()).fixedSize()
                } else {
                    ChoiceMenu(title: L("notif.title"), selection: $notices.level, choices: NoticeLevel.allCases) { $0.title }
                }
            }
            Line(title: L("set.offers"), about: L("set.offersText")) {
                Toggle(L("set.offers"), isOn: $suggest.isOn).toggleStyle(.switch).controlSize(.small).tint(Theme.brand)
            }
        }
        .onAppear { notices.look() }
    }
}

private struct ToolSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Section(title: L("tools")) {
            Line(title: L("c.engine"), about: model.tools.ytdlpVersion) {
                Button { Task { await model.updateYtDlp() } } label: { Label(L("set.update"), systemImage: "arrow.clockwise") }.buttonStyle(SoftButtonStyle()).fixedSize()
                    .help(L("tools.update"))
            }
            Line(title: L("c.video"), about: model.tools.ffmpegVersion) {
                Button(L("checkAgain")) { Task { await model.refreshTools(); model.say(L("set.checked")) } }.buttonStyle(SoftButtonStyle()).fixedSize()
                    .help(L("tools.recheck"))
            }
            Line(title: L("set.toolsFolder")) {
                Button(L("showFinder")) {
                    try? FileManager.default.createDirectory(at: ToolLocator.binDir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(ToolLocator.binDir)
                }
                .buttonStyle(SoftButtonStyle()).fixedSize()
            }
            Line(title: L("menu.about"), about: L("about.version", AboutApp.version)) {
                Button(L("set.show")) { openWindow(id: "about") }.buttonStyle(SoftButtonStyle()).fixedSize()
            }
        }
    }
}
