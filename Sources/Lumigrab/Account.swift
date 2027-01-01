import Foundation
import Observation

/// The YouTube account the user signed in to inside the app. Only YouTube's own cookies are kept, in one file
/// that nobody else on this Mac can read; no browser and no system permission is needed for them.
@MainActor @Observable
final class YouTubeAccount {
    private(set) var signedIn = false
    @ObservationIgnored private let file: URL
    /// Changes with every sign-in and sign-out, so a download that began before can't bring old cookies back.
    @ObservationIgnored private var visit = UUID()
    @ObservationIgnored private var lent: [URL: UUID] = [:]

    init(file: URL = ToolLocator.supportDir.appendingPathComponent("youtube-session.txt")) {
        self.file = file
        signedIn = (try? String(contentsOf: file, encoding: .utf8)).map(Self.isSession) ?? false
        Self.removeForgottenCopies()
    }

    nonisolated static func isYouTube(_ url: String) -> Bool {
        guard let host = URLComponents(string: url)?.host?.lowercased() else { return false }
        return ["youtube.com", "youtu.be", "youtube-nocookie.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Keeps the sign-in if these cookies are a finished one.
    @discardableResult
    func signIn(_ cookies: [HTTPCookie]) -> Bool {
        let text = Self.text(cookies.filter { $0.domain.hasSuffix("youtube.com") })
        guard Self.isSession(text), Self.write(text, to: file) else { return false }
        visit = UUID()
        signedIn = true
        return true
    }

    func signOut() {
        try? FileManager.default.removeItem(at: file)
        visit = UUID()
        signedIn = false
    }

    /// A copy for one run of the engine, which writes the cookies YouTube renewed back into it.
    func lend(for url: String) -> URL? {
        guard signedIn, Self.isYouTube(url), let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(Self.copyPrefix + "\(ProcessInfo.processInfo.processIdentifier)-" + UUID().uuidString + ".txt")
        guard Self.write(text, to: copy) else { return nil }
        lent[copy] = visit
        return copy
    }

    /// Ends a run: its renewed cookies are kept if it went well, and the copy is deleted.
    func takeBack(_ copy: URL, worked: Bool) {
        defer { try? FileManager.default.removeItem(at: copy) }
        guard lent.removeValue(forKey: copy) == visit, worked, signedIn,
              let text = try? String(contentsOf: copy, encoding: .utf8), Self.isSession(text) else { return }
        _ = Self.write(text, to: file)
    }

    /// The app is quitting: what is still running gets nothing back, and no copy is left lying about.
    func takeBackAll() {
        for copy in lent.keys { try? FileManager.default.removeItem(at: copy) }
        lent = [:]
    }

    // MARK: The file

    private static let copyPrefix = "lumigrab-session-"

    /// The cookies.txt format, one cookie per line.
    private static func text(_ cookies: [HTTPCookie]) -> String {
        "# Netscape HTTP Cookie File\n\n" + cookies.map { c in
            [c.domain, c.domain.hasPrefix(".") ? "TRUE" : "FALSE", c.path, c.isSecure ? "TRUE" : "FALSE",
             String(Int(c.expiresDate?.timeIntervalSince1970 ?? 0)), c.name, c.value].joined(separator: "\t")
        }.joined(separator: "\n") + "\n"
    }

    /// YouTube counts as signed in with these two.
    private static func isSession(_ text: String) -> Bool {
        let names = Set(text.split(separator: "\n").compactMap { line -> String? in
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count == 7, parts[0].hasSuffix("youtube.com"), !parts[6].isEmpty else { return nil }
            return String(parts[5])
        })
        return names.contains("LOGIN_INFO") && !names.isDisjoint(with: ["SAPISID", "__Secure-1PAPISID", "__Secure-3PAPISID"])
    }

    /// Never readable by others, not even for a moment, and never half written.
    private static func write(_ text: String, to url: URL) -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let new = url.appendingPathExtension(UUID().uuidString)
        guard fm.createFile(atPath: new.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else { return false }
        guard rename(new.path, url.path) == 0 else {
            try? fm.removeItem(at: new)
            return false
        }
        return true
    }

    /// Copies left behind when the app was killed in the middle of a download.
    private static func removeForgottenCopies() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where name.hasPrefix(copyPrefix) {
            let f = dir.appendingPathComponent(name)
            // The name tells whose it is. Earlier versions wrote names without an owner.
            if let owner = name.dropFirst(copyPrefix.count).split(separator: "-").first.flatMap({ Int32($0) }), kill(owner, 0) == 0 || errno != ESRCH { continue }
            try? fm.removeItem(at: f)
        }
    }
}

extension CookieBrowser {
    /// The home of the browsers' files; the tests use a folder of their own.
    static var library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")

    /// Whether this Mac has cookies of the browser. The engine stops with an error when there are none.
    /// Safari always has them, and looking for its file would need a permission.
    var isUsable: Bool {
        let place: String
        switch self {
        case .none: return false
        case .safari: return true
        case .chrome: place = "Google/Chrome"
        case .firefox: place = "Firefox/Profiles"
        case .brave: place = "BraveSoftware/Brave-Browser"
        case .edge: place = "Microsoft Edge"
        case .chromium: place = "Chromium"
        case .opera: place = "com.operasoftware.Opera"
        case .vivaldi: place = "Vivaldi"
        }
        let fm = FileManager.default
        let root = Self.library.appendingPathComponent("Application Support/" + place)
        let profiles = [root] + ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
        let names = self == .firefox ? ["cookies.sqlite"] : ["Cookies", "Network/Cookies"]
        return profiles.contains { p in names.contains { fm.fileExists(atPath: p.appendingPathComponent($0).path) } }
    }
}
