import AppKit
import ImageIO
import Observation
import UserNotifications

/// One message for the Mac's Notification Center.
struct Notice: Equatable {
    enum Kind: String {
        case done, remark, failed, signIn, offline, online, allDone, leaving, news
        /// Something the user may have to look after.
        var isProblem: Bool { [.remark, .failed, .signIn, .offline, .online, .leaving].contains(self) }
    }

    var kind: Kind
    var title: String
    var subtitle = ""
    var body = ""
    var picture: URL?
    /// Messages with the same one lie in one pile.
    var pile = "downloads"
    /// A later message with the same name takes the place of the earlier one.
    var name: String?
    /// What the buttons need: "task", "file", "channel".
    var info: [String: String] = [:]
}

/// Which messages the user wants.
enum NoticeLevel: String, CaseIterable {
    case all, problems, off

    var title: String {
        switch self {
        case .all: L("notif.all")
        case .problems: L("notif.problems")
        case .off: L("off")
        }
    }

    func lets(_ kind: Notice.Kind) -> Bool {
        switch self {
        case .all: true
        case .problems: kind.isProblem
        case .off: false
        }
    }
}

/// Hands messages to the Mac and takes back what the user presses on them.
@MainActor @Observable
final class Notices: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notices()
    static let key = "notifications"
    /// Only a real app may talk to the Notification Center, not the command-line test tools.
    static var available: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") }

    var level = UserDefaults.standard.string(forKey: key).flatMap(NoticeLevel.init) ?? .all {
        didSet {
            UserDefaults.standard.set(level.rawValue, forKey: Self.key)
            if level != .off { ask() }
        }
    }
    /// The Mac's own settings don't let the app say anything.
    private(set) var forbidden = false
    @ObservationIgnored var onAnswer: ((_ button: String, _ info: [String: String]) -> Void)?
    /// The tests read here what would have been said.
    @ObservationIgnored var listener: ((Notice) -> Void)?
    @ObservationIgnored private var lastSound = Date.distantPast

    /// Before the app has finished starting, or a click that started it would be lost.
    func start() {
        guard Self.available else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        func button(_ id: String, _ title: String, _ options: UNNotificationActionOptions = []) -> UNNotificationAction { .init(identifier: id, title: title, options: options) }
        func set(_ id: Notice.Kind, _ buttons: [UNNotificationAction]) -> UNNotificationCategory { .init(identifier: id.rawValue, actions: buttons, intentIdentifiers: []) }
        let play = button("play", L("lib.play"), .foreground), finder = button("finder", L("showFinder")), again = button("retry", L("retry"))
        center.setNotificationCategories([
            set(.done, [play, finder]), set(.remark, [play, finder]), set(.failed, [again]),
            set(.signIn, [button("signIn", L("acc.signIn"), .foreground)]),
            set(.leaving, [button("stay", L("bye.stay"))]), set(.news, []),
        ])
        look()
    }

    /// The question of the Mac itself; it is asked once, the first time there will be something to say.
    func ask() {
        guard Self.available, level != .off else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { Notices.shared.look() } }
        }
    }

    func look() {
        guard Self.available else { return }
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let no = s.authorizationStatus == .denied || (s.authorizationStatus == .authorized && s.alertStyle == .none && s.notificationCenterSetting != .enabled)
            DispatchQueue.main.async { MainActor.assumeIsolated { if Notices.shared.forbidden != no { Notices.shared.forbidden = no } } }
        }
    }

    /// The page of the Mac's settings where the user can let the app speak again.
    func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let u = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") { NSWorkspace.shared.open(u) }
    }

    func post(_ n: Notice) {
        guard level.lets(n.kind) else { return }
        listener?(n)
        guard Self.available else { return }
        let c = UNMutableNotificationContent()
        c.title = n.title
        c.subtitle = n.subtitle
        c.body = n.body
        c.threadIdentifier = n.pile
        c.categoryIdentifier = n.kind.rawValue
        c.userInfo = n.info
        // Ten finished videos at once are one sound, not ten.
        if Date().timeIntervalSince(lastSound) > 4 {
            c.sound = .default
            lastSound = Date()
        }
        let id = n.name ?? UUID().uuidString
        Task {
            if let picture = n.picture, let file = await Self.save(picture), let a = try? UNNotificationAttachment(identifier: "picture", url: file) { c.attachments = [a] }
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
        }
    }

    func withdraw(_ name: String) {
        guard Self.available else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [name])
    }

    /// The Mac takes pictures only from files, and not every kind of them.
    nonisolated static func save(_ picture: URL) async -> URL? {
        var data: Data?
        if picture.isFileURL { data = try? Data(contentsOf: picture) } else {
            var r = URLRequest(url: picture)
            r.timeoutInterval = 4
            if let (d, answer) = try? await Pictures.session.data(for: r), (answer as? HTTPURLResponse)?.statusCode == 200 { data = d }
        }
        let small: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 640]
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, small as CFDictionary) else { return nil }
        let file = Traces.file("notice-\(UUID().uuidString).jpg")
        guard let out = CGImageDestinationCreateWithURL(file as CFURL, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, nil)
        return CGImageDestinationFinalize(out) ? file : nil
    }

    // MARK: From the Mac

    /// Also while the app is in front: the user may be on another page of it.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let button = switch response.actionIdentifier {
        case UNNotificationDefaultActionIdentifier: "open"
        case UNNotificationDismissActionIdentifier: ""
        default: response.actionIdentifier
        }
        let info = response.notification.request.content.userInfo as? [String: String] ?? [:]
        guard !button.isEmpty else { return }
        await MainActor.run { Notices.shared.onAnswer?(button, info) }
    }
}

/// What is said about a download, apart from how it is delivered.
extension Notice {
    @MainActor static func ended(_ t: DownloadTask) -> Notice? {
        var n: Notice
        switch t.status {
        case .done:
            let what = [t.outputFiles.count == 1 ? t.media.first?.summary.nonEmpty : nil, t.sizeText.nonEmpty].compactMap { $0 }.joined(separator: " · ")
            if let warning = t.warning {
                n = Notice(kind: .remark, title: L("notif.remark"), subtitle: t.title, body: short(warning))
            } else {
                n = Notice(kind: .done, title: L(t.source == nil ? "notif.done" : "notif.converted"), subtitle: t.title, body: t.outputFiles.isEmpty ? t.note ?? "" : what)
            }
            if let f = t.outputFiles.first { n.info["file"] = f.path }
        case .failed:
            let why = t.errorMessage ?? ""
            n = Notice(kind: YTDLP.wantsCookies(why) ? .signIn : .failed, title: L(t.source == nil ? "notif.failed" : "notif.notConverted"), subtitle: t.title, body: short(why))
        default: return nil
        }
        n.picture = t.thumbnail
        n.info["task"] = t.id.uuidString
        return n
    }

    /// The first thing that is said, without the engine's own words below it.
    static func short(_ text: String) -> String {
        let first = text.components(separatedBy: "\n\n")[0].replacingOccurrences(of: "\n", with: " ").trimmed
        return first.count > 180 ? first.prefix(179) + "…" : first
    }
}

/// What the Dock icon has to tell: how many videos have come since the user last looked, and how far the queue is.
struct DockSign: Equatable {
    var count = 0
    /// nil = nothing is running.
    var progress: Double?
    var isEmpty: Bool { count == 0 && progress == nil }
}
