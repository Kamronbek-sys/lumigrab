import Foundation

/// Where a video is going. One click is enough: the format follows from the device.
enum Destination: String, Codable, CaseIterable, Identifiable {
    case computer, iphone, telegram, music, mine
    var id: String { rawValue }

    var title: String {
        switch self {
        case .computer: L("to.computer")
        case .iphone: "iPhone"
        case .telegram: "Telegram"
        case .music: L("to.music")
        case .mine: L("to.mine")
        }
    }

    /// "For iPhone".
    /// Whole phrases for the words that bend in many languages; names of things stay as they are.
    var forTitle: String {
        switch self {
        case .computer: L("for.computer")
        case .music: L("for.music")
        case .mine: title
        default: L("to.for", title)
        }
    }

    var icon: String {
        switch self {
        case .computer: "display"
        case .iphone: "iphone"
        case .telegram: "paperplane"
        case .music: "music.note"
        case .mine: "star"
        }
    }

    /// The settings of the device; folder, speed and account are the same for all. `mine`: the user's own ones.
    func options(_ general: DownloadOptions, mine: DownloadOptions?) -> DownloadOptions {
        var o = DownloadOptions()
        switch self {
        case .computer: break
        case .iphone, .telegram:
            // Plays in Photos and in every messenger, and needs no conversion on the way.
            o.quality = self == .iphone ? .p1080 : .p720
            o.hdrMode = .sdrOnly
            o.codec = .h264
            o.container = .mp4
        case .music: o.mode = .audioOnly
        case .mine: o = mine ?? o
        }
        return o.general(from: general)
    }

    /// To make this kind of file out of one that is already there.
    func conversion(_ general: DownloadOptions, mine: DownloadOptions?) -> DownloadOptions? {
        switch self {
        case .computer, .mine: return nil
        case .music: return options(general, mine: mine)
        case .iphone, .telegram:
            var o = options(general, mine: mine)
            o.reencode = true
            o.outContainer = .mp4
            o.outVideo = .h264
            o.outAudio = .aac
            o.outHeight = o.quality.rawValue
            o.hdrHandling = .sdr
            o.encQuality = self == .iphone ? .high : .medium
            return o
        }
    }

    /// "4K HDR, MKV" for a video that has been looked at, the promise of the device otherwise.
    func about(_ o: DownloadOptions, _ info: VideoInfo?) -> String {
        if o.mode == .audioOnly {
            let quality = o.audioFormat.isLossless || o.audioFormat == .best ? nil : o.audioQuality == .best ? L("to.bestSound") : "\(o.audioQuality.rawValue.dropLast())k"
            return [o.audioFormat == .best ? L("sum.orig") : o.audioFormat.rawValue.uppercased(), quality].compactMap { $0 }.joined(separator: ", ")
        }
        let file = o.willReencode ? o.encodeSettings.label : o.container.rawValue.uppercased()
        if let info, !info.isPlaylist, !info.formats.isEmpty, let v = FormatPredictor.choose(info, o, manual: "").video, let r = v.res {
            return Fmt.resName(r) + (v.isHDR && o.hdrMode != .sdrOnly ? " HDR" : "") + ", " + file
        }
        return (o.quality == .best ? L("to.best") : L("to.upTo", Fmt.resName(o.quality.rawValue))) + ", " + file
    }
}

extension DownloadOptions {
    /// What is set once for everything rather than for one kind of file.
    func general(from o: DownloadOptions) -> DownloadOptions {
        var n = self
        n.outputPath = o.outputPath
        n.playlist = o.playlist
        n.skipDownloaded = o.skipDownloaded
        n.cookies = o.cookies
        n.fragments = o.fragments
        n.maxConcurrent = o.maxConcurrent
        n.speedLimit = o.speedLimit
        n.audioLanguage = o.audioLanguage
        n.clip = nil
        return n
    }
}
