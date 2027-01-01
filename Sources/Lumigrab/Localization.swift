import Foundation
import Observation

/// A language the interface is translated into.
struct AppLanguage: Identifiable, Hashable {
    let code: String      // file name in Resources/Localization (<code>.json)
    let name: String      // the language's own name
    var id: String { code }
}

/// Loads interface texts from Resources/Localization/<code>.json and follows
/// the Mac's language unless the user picks one in the app.
@Observable
final class Localizer: @unchecked Sendable {
    static let shared = Localizer()

    static let languages: [AppLanguage] = [
        .init(code: "en", name: "English"),
        .init(code: "uz", name: "Özbekça"),
        .init(code: "ar", name: "العربية"),
        .init(code: "ca", name: "Català"),
        .init(code: "cs", name: "Čeština"),
        .init(code: "da", name: "Dansk"),
        .init(code: "de", name: "Deutsch"),
        .init(code: "el", name: "Ελληνικά"),
        .init(code: "es", name: "Español (España)"),
        .init(code: "es-419", name: "Español (Latinoamérica)"),
        .init(code: "fi", name: "Suomi"),
        .init(code: "fr", name: "Français"),
        .init(code: "he", name: "עברית"),
        .init(code: "hi", name: "हिन्दी"),
        .init(code: "hr", name: "Hrvatski"),
        .init(code: "hu", name: "Magyar"),
        .init(code: "id", name: "Bahasa Indonesia"),
        .init(code: "it", name: "Italiano"),
        .init(code: "ja", name: "日本語"),
        .init(code: "ko", name: "한국어"),
        .init(code: "ms", name: "Bahasa Melayu"),
        .init(code: "nl", name: "Nederlands"),
        .init(code: "no", name: "Norsk"),
        .init(code: "pl", name: "Polski"),
        .init(code: "pt-BR", name: "Português (Brasil)"),
        .init(code: "pt-PT", name: "Português (Portugal)"),
        .init(code: "ro", name: "Română"),
        .init(code: "ru", name: "Русский"),
        .init(code: "sk", name: "Slovenčina"),
        .init(code: "sl", name: "Slovenščina"),
        .init(code: "sv", name: "Svenska"),
        .init(code: "th", name: "ไทย"),
        .init(code: "tr", name: "Türkçe"),
        .init(code: "uk", name: "Українська"),
        .init(code: "vi", name: "Tiếng Việt"),
        .init(code: "zh-Hans", name: "简体中文"),
        .init(code: "zh-Hant", name: "繁體中文"),
    ]

    private static let overrideKey = "appLanguage"

    /// The installer switches languages live without saving them (it saves the choice for the app instead).
    nonisolated(unsafe) static var savesChoice = true

    /// nil = follow the Mac's language.
    var override: String? {
        didSet {
            guard Self.savesChoice else { load(); return }
            let d = UserDefaults.standard
            if let override {
                d.set(override, forKey: Self.overrideKey)
                d.set([override], forKey: "AppleLanguages")   // system menus follow on next launch
            } else {
                d.removeObject(forKey: Self.overrideKey)
                d.removeObject(forKey: "AppleLanguages")
            }
            load()
        }
    }

    private(set) var code = "en"
    @ObservationIgnored private var table: [String: String] = [:]
    @ObservationIgnored private var fallback: [String: String] = [:]

    init() {
        // Set the storage directly: going through the setter would save the value, and a
        // one-off "-appLanguage xx" launch argument must not replace the saved choice.
        _override = UserDefaults.standard.string(forKey: Self.overrideKey)
        load()
    }

    var locale: Locale { Locale(identifier: code) }
    var isRTL: Bool { code == "ar" || code == "he" }

    func string(_ key: String) -> String {
        _ = code   // lets SwiftUI views refresh when the language changes
        return table[key] ?? fallback[key] ?? key
    }

    /// Only if the language itself has it, not the English one in its place.
    func own(_ key: String) -> String? { _ = code; return table[key] }

    private func load() {
        code = override ?? Self.systemLanguage()
        table = Self.read(code)
        fallback = code == "en" ? [:] : Self.read("en")
    }

    static func systemLanguage() -> String {
        for pref in Locale.preferredLanguages {
            if let c = match(pref) { return c }
        }
        return "en"
    }

    /// Maps a system language id (e.g. "pt-PT", "zh-Hant-TW", "es-MX", "uz-Latn-UZ") to a supported code.
    static func match(_ pref: String) -> String? {
        let p = pref.replacingOccurrences(of: "_", with: "-")
        let parts = p.split(separator: "-").map(String.init)
        guard let lang = parts.first?.lowercased() else { return nil }
        switch lang {
        case "zh":
            return (p.contains("Hant") || p.hasSuffix("TW") || p.hasSuffix("HK") || p.hasSuffix("MO")) ? "zh-Hant" : "zh-Hans"
        case "pt":
            return p.hasSuffix("PT") ? "pt-PT" : "pt-BR"
        case "es":
            return (parts.count == 1 || parts.last == "ES") ? "es" : "es-419"
        case "nb", "nn", "no":
            return "no"
        default:
            return languages.contains { $0.code == lang } ? lang : nil
        }
    }

    static func read(_ code: String) -> [String: String] {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("Localization/\(code).json"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/Localization/\(code).json"),
        ].compactMap { $0 }
        for url in candidates {
            if let data = try? Data(contentsOf: url),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                return dict
            }
        }
        return [:]
    }
}

/// Interface text for `key` in the current language.
func L(_ key: String) -> String { Localizer.shared.string(key) }

/// Interface text with values filled in for %@ (or %1$@, %2$@ … when the order changes).
func L(_ key: String, _ args: String...) -> String {
    String(format: Localizer.shared.string(key), arguments: args.map { $0 as NSString })
}
