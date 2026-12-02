import AppKit
import SwiftUI

struct InstallerView: View {
    enum Step: Equatable { case language, ready, installing, done, failed(String) }

    /// The Mac's language when the installer started.
    nonisolated(unsafe) static var systemLanguage = "en"

    @State private var step: Step
    @State private var status = ""
    private let folder = InstallerEngine.destinationFolder()

    init(step: Step = .language, status: String = "") {
        _step = State(initialValue: step)
        _status = State(initialValue: status)
    }

    var body: some View {
        let loc = Localizer.shared
        ZStack {
            InstallerBackground()
            VStack(spacing: 0) {
                switch step {
                case .language: languageStep
                case .ready: readyStep
                case .installing: progressStep(status)
                case .done: doneStep
                case .failed(let message): failedStep(message)
                }
            }
            .padding(.horizontal, 48)
            .padding(.top, 44)
            .padding(.bottom, 30)
            .animation(.easeInOut(duration: 0.25), value: step)
        }
        .frame(width: 720, height: 480)
        .environment(\.layoutDirection, loc.isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, loc.locale)
    }

    // 1. Language — the Mac's language is chosen already; the texts follow the choice at once.
    private var languageStep: some View {
        VStack(spacing: 18) {
            header(subtitle: L("ins.chooseLang"))
            LanguageGrid(selected: Binding(
                get: { Localizer.shared.code },
                set: { Localizer.shared.override = $0 }))
            Text(L("ins.langNote"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack {
                footnote
                Spacer()
                PrimaryButton(title: L("ins.continue")) { step = .ready }
            }
        }
    }

    // 2. Where it goes.
    private var readyStep: some View {
        VStack(spacing: 18) {
            header(subtitle: L("ins.readyTitle"))
            Text(L("ins.readyText"))
                .font(.title3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            HStack(spacing: 18) {
                Label((folder.path as NSString).abbreviatingWithTildeInPath, systemImage: "folder")
                Label(currentLanguageName, systemImage: "globe")
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack {
                Button(L("ins.back")) { step = .language }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                Spacer()
                PrimaryButton(title: L("ins.install")) { Task { await install() } }
            }
        }
    }

    private func progressStep(_ text: String) -> some View {
        VStack(spacing: 22) {
            Spacer()
            AppIconView(size: 96)
            ProgressView().controlSize(.large)
            Text(text).font(.title3).foregroundStyle(.secondary)
            Spacer()
        }
    }

    private var doneStep: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack(alignment: .bottomTrailing) {
                AppIconView(size: 110)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 34))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .green)
                    .offset(x: 8, y: 6)
            }
            Text(L("ins.done")).font(.title2.weight(.semibold))
            Spacer()
        }
    }

    private func failedStep(_ message: String) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 44)).foregroundStyle(.orange)
            Text(message)
                .font(.title3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            PrimaryButton(title: L("ins.tryAgain")) { step = .ready }
            Spacer()
        }
    }

    private func header(subtitle: String) -> some View {
        VStack(spacing: 10) {
            AppIconView(size: 84)
            Text("Lumigrab").font(.system(size: 30, weight: .bold, design: .rounded))
            Text(subtitle).font(.title3).foregroundStyle(.secondary)
        }
    }

    private var footnote: some View {
        Text("© 2026 Lumigrab").font(.caption).foregroundStyle(.tertiary)
    }

    private var currentLanguageName: String {
        Localizer.languages.first { $0.code == Localizer.shared.code }?.name ?? Localizer.shared.code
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

/// All 37 languages, each in its own name, as a grid of chips.
struct LanguageGrid: View {
    @Binding var selected: String
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(Localizer.languages) { lang in
                        let isOn = lang.code == selected
                        Button { selected = lang.code } label: {
                            Text(lang.name)
                                .font(.callout.weight(isOn ? .semibold : .regular))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .padding(.horizontal, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(isOn ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(.background.opacity(0.55)))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(.primary.opacity(isOn ? 0 : 0.08))
                                )
                                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        }
                        .buttonStyle(.plain)
                        .id(lang.code)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 10)
            }
            .frame(height: 168)
            // Rows fade out at the edges instead of being cut: there are more languages to scroll to.
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.07),
                                         .init(color: .black, location: 0.84), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
        }
    }
}

struct PrimaryButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 26)
                .padding(.vertical, 11)
                .background(Capsule().fill(Brand.gradient))
                .shadow(color: Brand.violet.opacity(0.35), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.defaultAction)
    }
}

struct AppIconView: View {
    let size: CGFloat
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
    }
}

// MARK: - Background

enum Brand {
    static let coral = Color(red: 1.0, green: 0.45, blue: 0.30)
    static let violet = Color(red: 0.52, green: 0.23, blue: 0.96)
    static let spark = Color(red: 1.0, green: 0.89, blue: 0.48)
    static let gradient = LinearGradient(colors: [coral, violet], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// The generated background (scripts/make_background.swift): a calm base with soft glows in the icon's
/// colours — coral, violet and the spark's yellow. One image for light and one for dark appearance.
struct InstallerBackground: View {
    @Environment(\.colorScheme) private var scheme
    private static let light = load("installer-light")
    private static let dark = load("installer-dark")

    var body: some View {
        let image = scheme == .dark ? Self.dark : Self.light
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                scheme == .dark ? Color(red: 0.07, green: 0.06, blue: 0.11) : Color(red: 0.985, green: 0.975, blue: 1.0)
            }
        }
        .ignoresSafeArea()
    }

    private static func load(_ name: String) -> NSImage? {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("Background/\(name).png"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("build/background/\(name).png"),
        ].compactMap { $0 }
        guard let image = candidates.lazy.compactMap({ NSImage(contentsOf: $0) }).first else { return nil }
        image.size = NSSize(width: 720, height: 480)   // @2x pixels
        return image
    }
}
