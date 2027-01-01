import Foundation

/// Paths and capabilities of the external tools the app relies on.
struct Tools {
    var ytdlp: URL?
    var ffmpeg: URL?
    var ffprobe: URL?
    var deno: URL?
    var node: URL?
    var bun: URL?
    var ytdlpVersion: String?
    var ffmpegVersion: String?
    /// Chapters beside subtitles get lost in an MP4 or MOV, unless ffmpeg is told to count in thousandths of a second as it used to.
    /// Before version 5 it did so by itself and doesn't know the word.
    var chapterClock: [String] {
        if let n = ffmpegVersion.flatMap({ Int($0.prefix { $0.isASCII && $0.isNumber }) }), n < 5 { return [] }
        return ["-movie_timescale", "1000"]
    }
    var hasZscale = false
    var hasHEVCVideoToolbox = false
    var hasH264VideoToolbox = false
    var checked = false

    var hasJSRuntime: Bool { deno != nil || node != nil || bun != nil }
    /// The old single-file engine unpacks itself on every start (~10 s); the folder build starts at once.
    var engineIsSlowBuild: Bool { ytdlp?.path == ToolLocator.binDir.appendingPathComponent("yt-dlp").path }
    var ready: Bool { ytdlp != nil && ffmpeg != nil && ffprobe != nil && hasJSRuntime }
}

enum ToolLocator {
    static var supportDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lumigrab", isDirectory: true)
    }
    #if FIRST_LAUNCH_EVERY_TIME
    /// Only in the copy for trying out the first launch (scripts/build.sh --first-launch), never in one that is given to people:
    /// it looks for components nowhere but in a folder of its own, and the folder goes when the app quits.
    /// The components of the real app are not touched.
    static var binDir: URL { supportDir.appendingPathComponent("bin-first-launch", isDirectory: true) }
    static func forget() { try? FileManager.default.removeItem(at: binDir) }
    #else
    static var binDir: URL { supportDir.appendingPathComponent("bin", isDirectory: true) }
    #endif
    /// The download engine as an unpacked folder: starts in a fraction of a second.
    static var engineDir: URL { binDir.appendingPathComponent("yt-dlp-engine", isDirectory: true) }
    static var engineExe: URL { engineDir.appendingPathComponent("yt-dlp_macos") }
    /// What the app adds to its own engine: see lumigrab_keep.py.
    static let plugins: URL? = Bundle.main.resourceURL.map { $0.appendingPathComponent("engine-plugins") }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }


    static var searchDirs: [String] {
        #if FIRST_LAUNCH_EVERY_TIME
        return [binDir.path]
        #else
        let home = NSHomeDirectory()
        return [binDir.path, "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.deno/bin",
                "\(home)/.local/bin", "\(home)/.bun/bin", "/opt/local/bin", "/usr/bin", "/bin"]
        #endif
    }

    static func find(_ name: String) -> URL? {
        for dir in searchDirs {
            let path = (dir as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        return nil
    }

    private static let systemCertificates = "/etc/ssl/cert.pem"
    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let existing = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (searchDirs + [existing]).joined(separator: ":")
        env["PYTHONIOENCODING"] = "utf-8"
        env["PYTHONUNBUFFERED"] = "1"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        // What the engine and its helper remember of a site goes when the app quits.
        env["XDG_CACHE_HOME"] = Traces.file("engine-cache").path
        env["DENO_DIR"] = Traces.file("Deno").path
        // ffmpeg brings no list of trusted certificates, so without this it refuses every https link:
        // parts of videos are read by ffmpeg itself. This is the list that comes with macOS.
        if env["SSL_CERT_FILE"] == nil, FileManager.default.fileExists(atPath: systemCertificates) { env["SSL_CERT_FILE"] = systemCertificates }
        return env
    }

    // MARK: Remembered facts, so launching doesn't have to start every tool

    private struct Facts: Codable {
        var signature: String
        var ytdlpVersion: String?
        var ffmpegVersion: String?
        var hasZscale: Bool
        var hasHEVCVideoToolbox: Bool
        var hasH264VideoToolbox: Bool
    }
    private static let factsKey = "toolFacts.v1"

    /// Paths, sizes and modification dates of the tools: changes when any tool is replaced or updated.
    private static func signature(_ t: Tools) -> String {
        [t.ytdlp, t.ffmpeg, t.ffprobe, t.deno, t.node, t.bun].map { url -> String in
            guard let url, let a = try? FileManager.default.attributesOfItem(atPath: url.path) else { return "-" }
            let size = (a[.size] as? NSNumber)?.int64Value ?? 0
            let date = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return "\(url.path)|\(size)|\(Int(date))"
        }.joined(separator: ";")
    }

    static func locate() async -> Tools {
        var t = Tools()
        let engine = engineExe
        t.ytdlp = FileManager.default.isExecutableFile(atPath: engine.path) ? engine : find("yt-dlp")
        t.ffmpeg = find("ffmpeg")
        t.ffprobe = find("ffprobe")
        t.deno = find("deno")
        t.node = find("node")
        t.bun = find("bun")

        // Same tools as last time: reuse what was learned then instead of starting each one.
        let sig = signature(t)
        if let data = UserDefaults.standard.data(forKey: factsKey),
           let f = try? JSONDecoder().decode(Facts.self, from: data), f.signature == sig {
            t.ytdlpVersion = f.ytdlpVersion
            t.ffmpegVersion = f.ffmpegVersion
            t.hasZscale = f.hasZscale
            t.hasHEVCVideoToolbox = f.hasHEVCVideoToolbox
            t.hasH264VideoToolbox = f.hasH264VideoToolbox
            t.checked = true
            return t
        }

        let env = environment
        if let y = t.ytdlp, let r = try? await ProcessRunner.run(y, ["--version"], environment: env), r.status == 0 {
            t.ytdlpVersion = r.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let f = t.ffmpeg {
            if let r = try? await ProcessRunner.run(f, ["-hide_banner", "-version"], environment: env) {
                let first = r.stdoutString.split(separator: "\n").first.map(String.init) ?? ""
                t.ffmpegVersion = first.replacingOccurrences(of: "ffmpeg version ", with: "")
                    .components(separatedBy: " ").first?.components(separatedBy: "-http").first
            }
            if let r = try? await ProcessRunner.run(f, ["-hide_banner", "-filters"], environment: env) {
                t.hasZscale = r.stdoutString.contains(" zscale ")
            }
            if let r = try? await ProcessRunner.run(f, ["-hide_banner", "-encoders"], environment: env) {
                t.hasHEVCVideoToolbox = r.stdoutString.contains("hevc_videotoolbox")
                t.hasH264VideoToolbox = r.stdoutString.contains("h264_videotoolbox")
            }
        }
        t.checked = true
        if t.ready {
            let f = Facts(signature: sig, ytdlpVersion: t.ytdlpVersion, ffmpegVersion: t.ffmpegVersion,
                          hasZscale: t.hasZscale, hasHEVCVideoToolbox: t.hasHEVCVideoToolbox,
                          hasH264VideoToolbox: t.hasH264VideoToolbox)
            if let data = try? JSONEncoder().encode(f) { UserDefaults.standard.set(data, forKey: factsKey) }
        }
        return t
    }
}

/// Downloads and installs yt-dlp, ffmpeg, ffprobe and deno into Application Support.
final class ToolInstaller: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    struct Item {
        let name: String
        let urls: [URL]
        let isZip: Bool
        let binaryName: String
        /// Keep the whole unpacked folder under this name (the engine needs its libraries next to it).
        var folderName: String? = nil
    }

    /// The fast-starting folder build of the download engine.
    static let engineItem = Item(name: L("c.engine"),
                                 urls: [URL(string: "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos.zip")!],
                                 isZip: true, binaryName: "yt-dlp_macos", folderName: "yt-dlp-engine")

    enum InstallError: LocalizedError {
        case http(Int), notFound(String), unzip(String)
        var errorDescription: String? {
            switch self {
            case .http(let c): L("e.http", "\(c)")
            case .notFound(let n): L("e.notInArchive", n)
            case .unzip(let m): L("e.unzip", m)
            }
        }
    }

    var onProgress: (@Sendable (Double) -> Void)?
    private var continuation: CheckedContinuation<URL, Error>?
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30   // with nothing coming; what has come is not lost
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()
    /// What has come of a download that broke off: the next try goes on from there.
    private var begun: [URL: Data] = [:]

    /// What went wrong, in words that help. The address and the number are for whoever is asked about it.
    static func words(_ error: Error) -> String {
        guard let e = error as? URLError, (-2000 ... -1000).contains(e.errorCode) else { return error.localizedDescription }
        return L("yt.net") + " (" + [e.failingURL?.host(), "\(e.errorCode)"].compactMap { $0 }.joined(separator: ", ") + ")"
    }

    static func items(for tools: Tools) -> [Item] {
        #if arch(arm64)
        let ff = "arm64", deno = "aarch64"
        #else
        let ff = "amd64", deno = "x86_64"
        #endif
        func riedl(_ prog: String) -> [URL] {
            ["release", "snapshot"].compactMap {
                URL(string: "https://ffmpeg.martin-riedl.de/redirect/latest/macos/\(ff)/\($0)/\(prog).zip")
            }
        }
        var list: [Item] = []
        if tools.ytdlp == nil { list.append(engineItem) }
        if tools.ffmpeg == nil { list.append(Item(name: L("c.video"), urls: riedl("ffmpeg"), isZip: true, binaryName: "ffmpeg")) }
        if tools.ffprobe == nil { list.append(Item(name: L("c.probe"), urls: riedl("ffprobe"), isZip: true, binaryName: "ffprobe")) }
        if !tools.hasJSRuntime {
            list.append(Item(name: L("c.js"),
                             urls: [URL(string: "https://github.com/denoland/deno/releases/latest/download/deno-\(deno)-apple-darwin.zip")!],
                             isZip: true, binaryName: "deno"))
        }
        return list
    }

    func install(_ item: Item) async throws {
        var lastError: Error = InstallError.http(404)
        var file: URL?
        outer: for url in item.urls {
            // A begun download may have become too old to go on with: that costs a try of its own.
            for attempt in 0..<(begun[url] == nil ? 3 : 4) {
                do {
                    file = try await download(url)
                    begun[url] = nil
                    break outer
                } catch {
                    lastError = error
                    begun[url] = (error as? URLError)?.downloadTaskResumeData
                    if (error as? URLError)?.code == .notConnectedToInternet { break outer }
                    try? await Task.sleep(nanoseconds: UInt64(attempt + 1) * 700_000_000)
                }
            }
        }
        guard let file else { throw lastError }
        defer { try? FileManager.default.removeItem(at: file) }

        let fm = FileManager.default
        try fm.createDirectory(at: ToolLocator.binDir, withIntermediateDirectories: true)

        if let folder = item.folderName {
            try await installFolder(item, zip: file, folder: folder)
            return
        }
        let dest = ToolLocator.binDir.appendingPathComponent(item.binaryName)
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }

        if item.isZip {
            let unzipDir = Traces.file("unzip-\(UUID().uuidString)")
            try fm.createDirectory(at: unzipDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: unzipDir) }
            let r = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", file.path, unzipDir.path])
            guard r.status == 0 else { throw InstallError.unzip(r.stderr) }
            let found = (fm.enumerator(at: unzipDir, includingPropertiesForKeys: nil)?.allObjects as? [URL])?
                .first { $0.lastPathComponent == item.binaryName }
            guard let found else { throw InstallError.notFound(item.binaryName) }
            try fm.moveItem(at: found, to: dest)
        } else {
            try fm.moveItem(at: file, to: dest)
        }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
        removexattr(dest.path, "com.apple.quarantine", 0)
    }

    /// Unpacks a folder build and swaps it in place of the old one only once it's complete.
    private func installFolder(_ item: Item, zip: URL, folder: String) async throws {
        let fm = FileManager.default
        let unzipDir = ToolLocator.binDir.appendingPathComponent(".\(folder)-new-\(UUID().uuidString.prefix(8))")
        try fm.createDirectory(at: unzipDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: unzipDir) }
        let r = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", zip.path, unzipDir.path])
        guard r.status == 0 else { throw InstallError.unzip(r.stderr) }
        let exe = (fm.enumerator(at: unzipDir, includingPropertiesForKeys: nil)?.allObjects as? [URL])?
            .first { $0.lastPathComponent == item.binaryName }
        guard let exe else { throw InstallError.notFound(item.binaryName) }
        let root = exe.deletingLastPathComponent()
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exe.path)
        _ = try? await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/xattr"), ["-dr", "com.apple.quarantine", root.path])
        let dest = ToolLocator.binDir.appendingPathComponent(folder, isDirectory: true)
        if fm.fileExists(atPath: dest.path) {
            _ = try fm.replaceItemAt(dest, withItemAt: root)
        } else {
            try fm.moveItem(at: root, to: dest)
        }
    }

    private func download(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { c in
            self.continuation = c
            (self.begun[url].map { self.session.downloadTask(withResumeData: $0) } ?? self.session.downloadTask(with: url)).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw InstallError.http(http.statusCode)
            }
            let tmp = Traces.file("dl-\(UUID().uuidString)")
            try FileManager.default.moveItem(at: location, to: tmp)
            continuation?.resume(returning: tmp)
        } catch {
            continuation?.resume(throwing: error)
        }
        continuation = nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress?(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }
}
