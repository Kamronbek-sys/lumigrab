import AppKit
import SwiftUI

struct InstallerView: View {
    enum Step: Equatable { case language, installing, done, failed(String) }

    /// The Mac's language when the installer started.
    nonisolated(unsafe) static var systemLanguage = "en"

    @State private var step: Step
    @State private var status = ""
    @Environment(\.accessibilityReduceMotion) private var calm
    private let folder = InstallerEngine.destinationFolder()

    init(step: Step = .language, status: String = "") {
        _step = State(initialValue: step)
        _status = State(initialValue: status)
    }

    var body: some View {
        let loc = Localizer.shared
        VStack(spacing: 0) {
            Cloth(height: cloth, installed: step == .done)
            Text("Lumigrab \(AboutApp.version)").font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.ink).padding(.top, 10)
            Group {
                switch step {
                case .language: languageStep
                case .installing: progressStep(status)
                case .done: doneStep
                case .failed(let message): failedStep(message)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(EdgeInsets(top: 3, leading: 28, bottom: 24, trailing: 28))
        }
        .frame(width: 720, height: 560)
        .background { Theme.background.ignoresSafeArea() }
        .animation(calm ? nil : .easeInOut(duration: 0.35), value: step)
        .environment(\.layoutDirection, loc.isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, loc.locale)
    }

    /// The needlework unrolls once nothing is left to ask.
    private var cloth: Double {
        switch step {
        case .language: 84
        case .installing, .done, .failed: 262
        }
    }

    // 1. Language — the Mac's language is chosen already; the texts follow the choice at once. The only question there is.
    private var languageStep: some View {
        VStack(spacing: 0) {
            subtitle(L("ins.chooseLang"))
            LanguageGrid(selected: Binding(
                get: { Localizer.shared.code },
                set: { Localizer.shared.override = $0 }))
                .padding(.top, 16)
            Spacer(minLength: 0)
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("ins.readyText"))
                    Text(L("ins.langNote"))
                }
                .font(.callout).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                main(L("ins.install")) { Task { await install() } }
            }
        }
    }

    // 2. Nothing more is asked.
    private func progressStep(_ text: String) -> some View {
        VStack(spacing: 18) {
            subtitle(text)
            ProgressView().controlSize(.large).tint(Theme.brand)
        }
    }

    private var doneStep: some View { subtitle(L("ins.done")) }

    private func failedStep(_ message: String) -> some View {
        VStack(spacing: 22) {
            Label {
                Text(message).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
            }
            .font(.title3)
            .frame(maxWidth: 520)
            main(L("ins.tryAgain")) { Task { await install() } }
        }
        .padding(.top, 28)
    }

    private func subtitle(_ text: String) -> some View {
        Text(text).font(.title3).foregroundStyle(Theme.dim)
    }

    /// The one button a step is about; Return presses it.
    private func main(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(minWidth: 84) }
            .buttonStyle(PrimaryButtonStyle(height: 36))
            .keyboardShortcut(.defaultAction)
    }

    // MARK: Installing

    private func install() async {
        guard let source = InstallerEngine.payload else {
            step = .failed(L("ins.failed", InstallerEngine.Failure.missingPayload.localizedDescription))
            return
        }
        step = .installing
        if !NSRunningApplication.runningApplications(withBundleIdentifier: InstallerEngine.appBundleID).isEmpty {
            status = L("ins.closingApp")
            guard await InstallerEngine.quitRunningApp() else {
                step = .failed(L("ins.stillRunning"))
                return
            }
        }
        status = L("ins.installing")
        do {
            let installed = try await Task.detached(priority: .userInitiated) {
                try InstallerEngine.install(from: source, into: folder)
            }.value
            // The Mac's own language: let the app keep following the system. Another language: pin it.
            let chosen = Localizer.shared.code
            InstallerEngine.setLanguage(chosen == Self.systemLanguage ? nil : chosen)
            step = .done
            try? await Task.sleep(nanoseconds: 900_000_000)
            await InstallerEngine.open(installed)
            try? await Task.sleep(nanoseconds: 400_000_000)
            NSApp.terminate(nil)
        } catch {
            step = .failed(L("ins.failed", error.localizedDescription))
        }
    }
}

/// The needlework on top of every step, up to the edge of the window, with the icon on its hem.
private struct Cloth: View {
    let height: Double, installed: Bool
    private let below = 30.0, size = 92.0

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.22), radius: 6, y: 4)
            .overlay(alignment: .bottomTrailing) {
                if installed {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 30)).symbolRenderingMode(.palette).foregroundStyle(.white, Theme.good).offset(x: 6, y: 4)
                }
            }
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity)
            .frame(height: height + below, alignment: .bottom)
            .background { SuzaniFill(underButtons: true).padding(.bottom, below).ignoresSafeArea(edges: .top) }
    }
}

/// All the languages at once, each in its own name.
struct LanguageGrid: View {
    @Binding var selected: String

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
            ForEach(Localizer.languages) { lang in
                let on = lang.code == selected
                Button { selected = lang.code } label: {
                    Text(lang.name)
                        .font(.callout.weight(on ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(on ? .white : Theme.ink)
                        .padding(.horizontal, 5)
                        .frame(maxWidth: .infinity, minHeight: 29)
                        .background(on ? Theme.brand : Theme.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
