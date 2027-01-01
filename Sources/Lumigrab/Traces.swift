import Foundation

/// The app collects nothing. What comes from the internet while it runs, and every file that is needed for a moment, lies in one folder:
/// pictures, lists, what the engine remembers. When the app quits, the folder goes with it. Only what the user has chosen stays:
/// the downloads, the library, the channels that are followed, the settings.
enum Traces {
    private static let prefix = "lumigrab-run-"
    private static let temporary = FileManager.default.temporaryDirectory

    /// The folder of this run. Its name tells whose it is, so that the next start can clear away what a crash has left behind;
    /// and where it lies, the Mac itself removes what nobody has touched for some days.
    static let folder: URL = {
        atexit { Traces.end() }
        return temporary.appendingPathComponent(prefix + "\(getpid())", isDirectory: true)
    }()

    nonisolated(unsafe) private static var isOver = false
    /// What still writes into the folder by itself.
    nonisolated(unsafe) static var writer: URLSession?

    /// A place in that folder, which is there by then. Nobody else on this Mac can look into it.
    static func file(_ name: String) -> URL {
        if !isOver { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        return folder.appendingPathComponent(name)
    }

    /// For what is read only once, like subtitles: neither answers nor cookies are written to the disk.
    static let session = URLSession(configuration: .ephemeral)

    // MARK: The beginning

    /// Clears away what an earlier run couldn't: it has crashed, or it was a version that still kept such things.
    static func begin() {
        // Before anything is asked for: later the Mac has these files open.
        clearOwnNotes()
        // Whoever asks the internet in the app's name without a word about it writes nothing down either.
        URLCache.shared = URLCache(memoryCapacity: 4 << 20, diskCapacity: 0)
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        DispatchQueue.global(qos: .utility).async {
            clear(temporary)
            if let id = Bundle.main.bundleIdentifier, let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first { clearOld(caches.appendingPathComponent(id)) }
        }
    }

    /// Folders of runs that are over, and files that earlier versions have left.
    static func clear(_ place: URL) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: place.path)) ?? [] {
            if name.hasPrefix(prefix) {
                guard let owner = Int32(name.dropFirst(prefix.count)), owner != getpid(), kill(owner, 0) != 0, errno == ESRCH else { continue }
            } else if !["lumigrab-notice-", "lumigrab-info-", "lumigrab-dl-", "lumigrab-unzip-"].contains(where: name.hasPrefix) { continue }
            try? fm.removeItem(at: place.appendingPathComponent(name))
        }
    }

    /// Until now this lay in the folder for caches, and stayed there.
    static func clearOld(_ caches: URL) {
        for name in ["Pictures", "Lists", "fsCachedData", "Cache.db", "Cache.db-shm", "Cache.db-wal"] { try? FileManager.default.removeItem(at: caches.appendingPathComponent(name)) }
    }

    /// What the Mac itself notes down in the name of every app that uses the internet: which sites it has talked to, and their cookies.
    static func clearNotes(_ place: URL, of app: String) {
        let fm = FileManager.default, own = place.appendingPathComponent(app, isDirectory: true)
        for name in ["httpstorages.sqlite", "httpstorages.sqlite-shm", "httpstorages.sqlite-wal"] { try? fm.removeItem(at: own.appendingPathComponent(name)) }
        try? fm.removeItem(at: place.appendingPathComponent(app + ".binarycookies"))
        rmdir(own.path)   // only if nothing else is in it
    }

    private static func clearOwnNotes() {
        guard let id = Bundle.main.bundleIdentifier, let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first else { return }
        clearNotes(library.appendingPathComponent("HTTPStorages", isDirectory: true), of: id)
    }

    // MARK: The end

    /// The app quits. What is still being asked for nobody waits for any more, and it must not write anything behind us.
    static func end() {
        guard !isOver else { return }
        isOver = true
        writer?.invalidateAndCancel()
        stop(childrenOf: getpid())
        // Something may have been just about to write.
        for _ in 0..<5 {
            try? FileManager.default.removeItem(at: folder)
            if !FileManager.default.fileExists(atPath: folder.path) { break }
            usleep(20_000)
        }
        clearOwnNotes()
    }

    private static func stop(childrenOf pid: pid_t) {
        var all = [pid_t](repeating: 0, count: 256)
        let n = proc_listchildpids(pid, &all, Int32(all.count * MemoryLayout<pid_t>.size))
        for child in all.prefix(max(0, min(Int(n), all.count))) where child > 0 {
            // The engine has helpers of its own.
            stop(childrenOf: child)
            kill(child, SIGKILL)
        }
    }
}
