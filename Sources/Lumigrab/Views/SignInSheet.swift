import SwiftUI
import WebKit

/// Google's own sign-in page. When it's done the window closes and what waited for it goes on by itself.
struct SignInSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var page: SignInPage?

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("acc.signIn")).font(.title3.weight(.semibold))
                    // Whoever types a password should see where it goes.
                    Label(page?.host ?? SignInPage.start.host() ?? "", systemImage: "lock.fill")
                        .environment(\.layoutDirection, .leftToRight)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button(L("close")) { dismiss() }
                    .buttonStyle(SoftButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
            .padding(EdgeInsets(top: 20, leading: 24, bottom: 14, trailing: 24))

            ZStack {
                Theme.raised
                if let page {
                    WebPage(view: page.view).opacity(page.failed ? 0 : 1)
                    if page.failed {
                        VStack(spacing: 12) {
                            Text(L("acc.noPage")).multilineTextAlignment(.center)
                            Button { page.load() } label: { Label(L("retry"), systemImage: "arrow.clockwise") }
                                .buttonStyle(SoftButtonStyle(lit: true))
                        }
                        .padding(28)
                    } else if page.loading {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .frame(maxHeight: .infinity)

            Text(L("acc.safe")).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 12, leading: 24, bottom: 18, trailing: 24))
        }
        .frame(width: 520, height: 700)
        .background(Theme.background)
        .tint(Theme.accent)
        .environment(\.layoutDirection, Localizer.shared.isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, Localizer.shared.locale)
        .onAppear { if page == nil { page = SignInPage(account: model.account) } }
        .onChange(of: page?.done) { _, done in
            guard done == true else { return }
            dismiss()
            model.signInFinished()
        }
    }
}

private struct WebPage: NSViewRepresentable {
    let view: WKWebView
    func makeNSView(context: Context) -> WKWebView { view }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

/// Shows the page and waits for YouTube's cookies. The page keeps nothing itself: what it stored goes away with it.
@MainActor @Observable
final class SignInPage: NSObject, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
    static let start = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue="
        + "https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Ddesktop%26next%3D%252F")!

    private(set) var host: String?
    private(set) var loading = true
    private(set) var failed = false
    private(set) var done = false
    @ObservationIgnored let view: WKWebView
    @ObservationIgnored private let account: YouTubeAccount
    @ObservationIgnored private var finishing = false

    init(account: YouTubeAccount) {
        self.account = account
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        // The same engine as Safari's: without its name Google and YouTube show pages for unknown old browsers.
        let safari = Bundle(path: "/Applications/Safari.app")?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        setup.applicationNameForUserAgent = "Version/\(safari ?? "17.0") Safari/605.1.15"
        view = WKWebView(frame: .zero, configuration: setup)
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
        setup.websiteDataStore.httpCookieStore.add(self)
        load()
    }

    func load() {
        failed = false
        loading = true
        view.load(URLRequest(url: Self.start))
    }

    // MARK: Is it done?

    func cookiesDidChange(in store: WKHTTPCookieStore) {
        store.getAllCookies { [weak self] cookies in
            guard let self, !self.finishing, cookies.contains(where: { $0.name == "LOGIN_INFO" && $0.domain.hasSuffix("youtube.com") }) else { return }
            self.finishing = true
            // The last of them come within a moment.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                let all = await store.allCookies()
                if self.account.signIn(all) { self.done = true } else { self.finishing = false }
            }
        }
    }

    // MARK: The page

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        host = webView.url?.host()
        loading = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let e = error as NSError
        // Going on to the next page before this one arrived isn't a failure.
        guard e.domain == NSURLErrorDomain, e.code != NSURLErrorCancelled else { return }
        loading = false
        failed = true
    }

    /// Links that want a window of their own ("Help", "Privacy") open in this one.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.request.url?.scheme == "https" { webView.load(action.request) }
        return nil
    }
}
