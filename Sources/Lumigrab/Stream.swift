import AVFoundation
import VideoToolbox

/// The list a streamed video begins with: in which sizes and in which languages it is there.
struct StreamList {
    struct Rung: Equatable {
        var res: Int
        var fps: Int
        var hdr: Bool
        /// Bits per second it needs.
        var needs: Double
        var line: String
        var link: String
        /// The language inside it, when every size is there once for each language.
        var language: String?
    }
    struct Voice: Equatable { let language: String; let name: String; let original: Bool }
    /// What the user chooses from.
    struct Size: Equatable, Identifiable {
        let res: Int
        var fps: Int
        var hdr: Bool
        var id: Int { res }
        var name: String { "\(res)p" + (fps > 30 ? "\(fps)" : "") }
    }

    private(set) var head: [String] = []
    private(set) var rungs: [Rung] = []
    private(set) var voices: [Voice] = []
    /// The languages aren't beside the picture but inside it. YouTube answers so when it is asked with an account.
    private(set) var isMixed = false

    /// nil when it isn't a list of sizes but the video itself.
    init?(_ text: String, base: URL, canPlay: (String) -> Bool = StreamList.canPlay) {
        guard text.hasPrefix("#EXTM3U") else { return nil }
        var waiting: String?, within: [Voice] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = String(raw).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXT-X-STREAM-INF:") { waiting = line; continue }
            if !line.hasPrefix("#") {
                guard let about = waiting else { continue }
                waiting = nil
                let a = Self.attributes(about)
                guard canPlay(a["CODECS"] ?? "") else { continue }
                let size = (a["RESOLUTION"] ?? "").split(separator: "x").compactMap { Int($0) }
                // "en-US.4": a language and what kind of sound it is.
                let inside = a["YT-EXT-AUDIO-CONTENT-ID"].map { String($0.prefix { $0 != "." }) }?.nonEmpty
                if let inside {
                    let made = Self.isOriginal(a["YT-EXT-XTAGS"] ?? "")
                    if let i = within.firstIndex(where: { $0.language == inside }) { if made { within[i] = Voice(language: inside, name: inside, original: true) } }
                    else { within.append(Voice(language: inside, name: inside, original: made)) }
                }
                rungs.append(Rung(res: size.count == 2 ? min(size[0], size[1]) : 0, fps: Int((Double(a["FRAME-RATE"] ?? "") ?? 0).rounded()),
                                  hdr: ["PQ", "HLG"].contains(a["VIDEO-RANGE"] ?? ""), needs: Double(a["BANDWIDTH"] ?? "") ?? 0,
                                  // Subtitles are drawn by the app itself.
                                  line: about.replacingOccurrences(of: ",?SUBTITLES=\"[^\"]*\"", with: "", options: .regularExpression),
                                  link: URL(string: line, relativeTo: base)?.absoluteString ?? line, language: inside))
                continue
            }
            if line.hasPrefix("#EXT-X-MEDIA:") {
                let a = Self.attributes(line)
                guard a["TYPE"] == "AUDIO" else { continue }
                if let l = a["LANGUAGE"], !voices.contains(where: { $0.language == l }) {
                    let name = a["NAME"] ?? l
                    voices.append(Voice(language: l, name: name, original: name.lowercased().contains("original")))
                }
                if let uri = a["URI"], let whole = URL(string: uri, relativeTo: base)?.absoluteString { head.append(line.replacingOccurrences(of: "URI=\"\(uri)\"", with: "URI=\"\(whole)\"")) }
                else { head.append(line) }
            } else if line.hasPrefix("#EXT-X-VERSION") || line == "#EXT-X-INDEPENDENT-SEGMENTS" || line.hasPrefix("#EXT-X-DEFINE") {
                head.append(line)
            }
        }
        // Pieces of the video itself, not of a list; or nothing this Mac can show.
        guard !rungs.isEmpty else { return nil }
        if voices.isEmpty, within.count > 1 {
            voices = within
            isMixed = true
            // The same once more, for players that know nothing about languages.
            rungs.removeAll { $0.language == nil }
        }
    }

    /// The site's own mark says it in the middle of a few packed bytes.
    static func isOriginal(_ mark: String) -> Bool {
        let whole = mark.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard let d = Data(base64Encoded: whole + String(repeating: "=", count: (4 - whole.count % 4) % 4)) else { return false }
        return d.range(of: Data("original".utf8)) != nil
    }

    /// `KEY=value,KEY="value, with a comma"`
    static func attributes(_ line: String) -> [String: String] {
        guard let colon = line.firstIndex(of: ":") else { return [:] }
        var found: [String: String] = [:], key = "", value = "", inValue = false, quoted = false
        for c in line[line.index(after: colon)...] + "," {
            if c == "\"" { quoted.toggle() }
            else if c == ",", !quoted { found[key.trimmingCharacters(in: .whitespaces)] = value; key = ""; value = ""; inValue = false }
            else if c == "=", !inValue { inValue = true }
            else if inValue { value.append(c) } else { key.append(c) }
        }
        return found
    }

    /// Not every Mac can show YouTube's own format, and only that has the large sizes.
    private static let vp9: Bool = {
        VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_VP9)
        return VTIsHardwareDecodeSupported(kCMVideoCodecType_VP9)
    }()
    static func canPlay(_ codecs: String) -> Bool {
        if codecs.contains("vp09") || codecs.contains("vp9") { return vp9 }
        if codecs.contains("av01") { return VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) }
        return true
    }

    /// The largest first.
    var sizes: [Size] {
        var all: [Int: Size] = [:]
        for r in rungs where r.res > 0 {
            let old = all[r.res]
            all[r.res] = Size(res: r.res, fps: max(old?.fps ?? 0, r.fps), hdr: old?.hdr == true || r.hdr)
        }
        return all.values.sorted { $0.res > $1.res }
    }

    /// The size to play when the user has asked for one that this video hasn't got.
    func nearest(_ res: Int) -> Int? { sizes.first { $0.res <= res }?.res ?? sizes.last?.res }

    /// The list again: only one size, or all of them with the one first that suits this connection.
    func text(only res: Int? = nil, language: String? = nil, speed: Double, height: Int = .max) -> String {
        // One language only: otherwise it would change with the size.
        var all = rungs
        if isMixed, let l = language ?? (voices.first(where: \.original) ?? voices.first)?.language { all = rungs.filter { $0.language == l } }
        if all.isEmpty { all = rungs }
        var use = res.map { r in all.filter { $0.res == r } } ?? all
        if use.isEmpty { use = all }
        if res == nil {
            let fit = use.filter { $0.needs < speed * 0.6 && $0.res <= max(height, 360) }.map(\.res).max() ?? use.map(\.res).min() ?? 0
            use = use.filter { $0.res == fit }.sorted { ($0.hdr ? 0 : 1, -$0.needs) < ($1.hdr ? 0 : 1, -$1.needs) } + use.filter { $0.res != fit }
        }
        return (["#EXTM3U"] + head + use.flatMap { [$0.line, $0.link] }).joined(separator: "\n") + "\n"
    }
}

/// Hands the player the app's own list instead of the site's; everything behind it comes from the site.
final class StreamGuide: NSObject, AVAssetResourceLoaderDelegate {
    static let queue = DispatchQueue(label: "lumigrab.list")
    let address = URL(string: "lumigrab-list://\(UUID().uuidString)/list.m3u8")!
    private let list: Data
    init(_ text: String) { list = Data(text.utf8) }

    func resourceLoader(_ loader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource ask: AVAssetResourceLoadingRequest) -> Bool {
        guard ask.request.url == address else { return false }
        ask.contentInformationRequest?.contentType = "public.m3u-playlist"
        ask.contentInformationRequest?.contentLength = Int64(list.count)
        ask.contentInformationRequest?.isByteRangeAccessSupported = false
        ask.dataRequest?.respond(with: list)
        ask.finishLoading()
        return true
    }
}

/// Subtitles of one language.
struct CaptionTrack: Identifiable, Equatable {
    let id: String
    let language: String
    var auto = false
    /// Translated by a machine out of another language.
    var translated = false
    var link: URL?
    var ext = ""
    /// Inside the file: which of them.
    var place: Int?

    var name: String {
        let l = MediaNames.language(language) ?? (language.isEmpty ? L("subtitles") : language)
        return auto ? L("subs.autoLang", l) : l
    }
}

/// The languages of the Mac itself. The app may speak another one, and then macOS tells it only about that one.
enum MacLanguages {
    /// Instead of the real ones, for the tests.
    static var told: [String]?

    /// What the user would like to hear and read, the best first: the Mac's language, the app's, then the others of the Mac.
    static var near: [String] {
        if let told { return told }
        let mac = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? Locale.preferredLanguages
        return mac.prefix(1) + [Localizer.shared.locale.identifier.replacingOccurrences(of: "_", with: "-")] + mac.dropFirst()
    }

    /// The language of the system: a video is heard in it if it can be.
    static var main: String? { near.first }

    /// The engine's words for that language, the closest first.
    static var filters: [String] {
        guard let main, main.range(of: "^[A-Za-z0-9-]+$", options: .regularExpression) != nil else { return [] }
        let all = names(main)
        return all.map { $0.contains("-") ? "[language=\($0)]" : "[language~='^\($0)(-|$)']" } + (all.contains { $0.hasPrefix("zh-") } ? ["[language=zh]"] : [])
    }

    /// The one in a language, however it is written there.
    static func first<T>(_ language: String, in all: [T], _ of: (T) -> String?) -> T? {
        for n in names(language) {
            if let t = all.first(where: { of($0) == n }) ?? all.first(where: { of($0).map { WatchSource.same($0, n) } == true }) { return t }
        }
        return nil
    }

    /// How sites may write a language of the Mac, the closest first: "ru-UZ" is also "ru", and so "ru-RU" is found too.
    static func names(_ language: String) -> [String] {
        let l = Locale.Language(identifier: language)
        guard let code = l.languageCode?.identifier else { return [language] }
        var names = [language]
        if code == "zh" {
            // Two scripts are two languages to read.
            names += l.script?.identifier == "Hant" ? ["zh-Hant", "zh-TW", "zh-HK"] : ["zh-Hans", "zh-CN"]
        } else {
            if let s = l.script?.identifier, language.contains(s) { names.append("\(code)-\(s)") }
            names.append(code)
            // Older names that sites still use.
            if let old = ["he": "iw", "nb": "no", "fil": "tl"][code] { names.append(old) }
        }
        return names.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}

/// What is said, and when.
struct Cues: Equatable {
    struct Cue: Equatable { let from: Double; let to: Double; let text: String }
    var all: [Cue] = []

    init(_ cues: [Cue] = []) { all = cues }

    init(_ data: Data, ext: String) {
        all = (ext == "json3" ? Self.json(data) : Self.lines(String(decoding: data, as: UTF8.self))).sorted { $0.from < $1.from }
    }

    private static func json(_ data: Data) -> [Cue] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let events = root["events"] as? [[String: Any]] else { return [] }
        var out: [Cue] = []
        for e in events where e["aAppend"] == nil {
            guard let from = (e["tStartMs"] as? NSNumber)?.doubleValue, let long = (e["dDurationMs"] as? NSNumber)?.doubleValue,
                  let text = clean((e["segs"] as? [[String: Any]] ?? []).compactMap { $0["utf8"] as? String }.joined()) else { continue }
            let cue = Cue(from: from / 1000, to: (from + long) / 1000, text: text)
            // The same words twice, as light and shadow.
            if out.suffix(3).contains(where: { $0.text == text && abs($0.from - cue.from) < 0.05 }) { continue }
            out.append(cue)
        }
        return out
    }

    /// WebVTT and SRT: a line with two times, then the words up to an empty line.
    private static func lines(_ text: String) -> [Cue] {
        var out: [Cue] = [], times: (Double, Double)?, words: [String] = []
        func close() {
            if let t = times, let s = clean(words.joined(separator: "\n")) { out.append(Cue(from: t.0, to: t.1, text: s)) }
            times = nil
            words = []
        }
        for line in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if line.contains("-->") {
                close()
                let two = line.components(separatedBy: "-->")
                if let a = second(two[0]), let b = second(two[1].trimmingCharacters(in: .whitespaces).components(separatedBy: " ")[0]) { times = (a, b) }
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty { close() }
            else if times != nil { words.append(line) }
        }
        close()
        return out
    }

    private static func second(_ s: String) -> Double? {
        let parts = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").components(separatedBy: ":").map(Double.init)
        guard !parts.isEmpty, !parts.contains(where: { $0 == nil }) else { return nil }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }

    private static func clean(_ s: String) -> String? {
        let bare = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[\u{200B}\u{200C}\u{FEFF}\u{2060}]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&amp;", with: "&")
        let rows = bare.components(separatedBy: "\n").map { $0.replacingOccurrences(of: "[ \\t\u{00A0}]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        let text = rows.filter { !$0.isEmpty }.joined(separator: "\n")
        return text.isEmpty ? nil : text
    }

    /// The words at a second; of what a machine has heard, the line before stays for a while, as on YouTube.
    func text(at t: Double) -> String? {
        var low = 0, high = all.count
        while low < high { let mid = (low + high) / 2; if all[mid].from <= t { low = mid + 1 } else { high = mid } }
        let now = all[max(0, low - 6)..<low].filter { $0.to > t }.suffix(2)
        return now.isEmpty ? nil : now.map(\.text).joined(separator: "\n")
    }
}

/// How a video can be watched: where its stream is, its sound by languages, its subtitles, chapters and little pictures.
struct WatchSource {
    enum Way: Equatable { case list(URL), file(URL) }
    struct Sound: Equatable { let language: String?; let original: Bool; let link: URL }
    let way: Way
    var headers: [String: String] = [:]
    var length: Double?
    var live = false
    /// Sound alone, for working on it.
    var sounds: [Sound] = []
    var captions: [CaptionTrack] = []
    var translations: [CaptionTrack] = []
    var chapters: [Chapter] = []
    var strip: FilmStrip?
    /// How often each part is watched again, from 0 to 1, in equal steps.
    var heat: [Double] = []
    /// The language the video was made in.
    var language: String?

    init(file: URL) { way = .file(file) }

    /// From what the engine has found out; nil when the site has nothing that can be watched before it is downloaded.
    init?(analysis: Data) {
        guard let d = try? JSONSerialization.jsonObject(with: analysis) as? [String: Any], (d["_type"] as? String) != "playlist" else { return nil }
        // Some sites have no list of formats, only the one address.
        let formats = (d["formats"] as? [[String: Any]]) ?? [d]
        func text(_ f: [String: Any], _ key: String) -> String { (f[key] as? String) ?? "" }
        func link(_ f: [String: Any], _ key: String) -> URL? { (f[key] as? String).flatMap(URL.init(string:)) }
        func number(_ f: [String: Any], _ key: String) -> Double { (f[key] as? NSNumber)?.doubleValue ?? 0 }
        let lists = formats.filter { text($0, "protocol").hasPrefix("m3u8") && text($0, "vcodec") != "none" }
        let whole = formats.filter {
            ["http", "https"].contains(text($0, "protocol")) && ["mp4", "mov", "m4v", "mp3", "m4a"].contains(text($0, "ext")) && text($0, "acodec") != "none"
                && (text($0, "vcodec") != "none" || !formats.contains { text($0, "vcodec") != "none" }) && StreamList.canPlay(text($0, "vcodec")) && text($0, "container") != "mp4_dash"
        }.max { (number($0, "height"), number($0, "tbr")) < (number($1, "height"), number($1, "tbr")) }
        let from: [String: Any]
        if let f = lists.last(where: { link($0, "manifest_url") != nil }) { from = f; way = .list(link(f, "manifest_url")!) }
        else if let f = lists.last, let u = link(f, "url") { from = f; way = .list(u) }
        else if let f = whole, let u = link(f, "url") { from = f; way = .file(u) }
        else { return nil }
        let youtube = (d["extractor_key"] as? String) == "Youtube"
        headers = youtube ? [:] : (from["http_headers"] as? [String: String]) ?? [:]
        length = (d["duration"] as? NSNumber)?.doubleValue
        live = (d["live_status"] as? String) == "is_live" || (d["is_live"] as? Bool) == true
        language = d["language"] as? String
        chapters = Chapter.list(d["chapters"])
        strip = FilmStrip(analysis: analysis, count: min(max(Int((length ?? 0) / 5), 20), 240), width: 150)
        heat = ((d["heatmap"] as? [[String: Any]]) ?? []).map { min(max(number($0, "value"), 0), 1) }
        if heat.count < 10 || !heat.contains(where: { $0 > 0 }) { heat = [] }
        // Only the plain kind: it can be read without the player's help.
        sounds = formats.filter { text($0, "protocol") == "https" && text($0, "ext") == "m4a" && text($0, "vcodec") == "none" && text($0, "acodec") == "mp4a.40.2"
            && !text($0, "format_id").contains("drc") && number($0, "audio_channels") <= 2 }
            .compactMap { f in link(f, "url").map { Sound(language: f["language"] as? String, original: number(f, "language_preference") > 5, link: $0) } }
        let good = ["json3", "vtt", "srt"]
        func track(_ code: String, _ value: Any, auto: Bool, translated: Bool) -> CaptionTrack? {
            guard let all = value as? [[String: Any]], let best = good.lazy.compactMap({ e in all.first { text($0, "ext") == e && !text($0, "protocol").hasPrefix("m3u8") } }).first,
                  let u = link(best, "url") else { return nil }
            return CaptionTrack(id: (auto ? "auto " : translated ? "to " : "") + code, language: code, auto: auto, translated: translated, link: u, ext: text(best, "ext"))
        }
        captions = ((d["subtitles"] as? [String: Any]) ?? [:]).filter { $0.key != "live_chat" && $0.key != "rechat" }
            .compactMap { track($0.key, $0.value, auto: false, translated: false) }
        let heard = (d["automatic_captions"] as? [String: Any]) ?? [:]
        let spoken = heard.keys.first { $0.hasSuffix("-orig") } ?? language.flatMap { heard[$0] == nil ? nil : $0 }
        if let spoken, let value = heard[spoken] {
            let code = spoken.hasSuffix("-orig") ? String(spoken.dropLast(5)) : spoken
            if let t = track(code, value, auto: true, translated: false) { captions.append(t) }
            translations = heard.filter { $0.key != spoken && $0.key != code }.compactMap { track($0.key, $0.value, auto: false, translated: true) }
        }
        let order: (CaptionTrack, CaptionTrack) -> Bool = { ($0.auto ? 1 : 0, $0.name) < ($1.auto ? 1 : 0, $1.name) }
        captions = Self.nearFirst(captions.sorted(by: order)) { $0.auto ? nil : $0.language }
        translations = Self.nearFirst(translations.sorted(by: order)) { $0.language }
    }

    /// The sound in a language; the video's own when there is only one.
    func sound(_ language: String?) -> URL? {
        guard let language, sounds.contains(where: { $0.language != nil }) else { return (sounds.first(where: \.original) ?? sounds.first)?.link }
        return (sounds.first { $0.language == language } ?? sounds.first { $0.language.map { Self.same($0, language) } == true })?.link
    }

    /// The languages of this Mac and of the app before all the others.
    static func nearFirst<T: Equatable>(_ all: [T], _ language: (T) -> String?) -> [T] {
        var first: [T] = []
        for l in MacLanguages.near where first.count < 6 { if let t = MacLanguages.first(l, in: all.filter { !first.contains($0) }, language) { first.append(t) } }
        return first + all.filter { !first.contains($0) }
    }

    /// "en-US" and "en" are one language here.
    static func same(_ a: String, _ b: String) -> Bool {
        let x = a.lowercased(), y = b.lowercased()
        return x == y || (x.prefix { $0 != "-" } == y.prefix { $0 != "-" } && (!x.contains("-") || !y.contains("-")))
    }
}
