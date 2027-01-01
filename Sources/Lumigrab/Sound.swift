import Accelerate
import AVFoundation

/// Reads the boxes an MP4 file is made of.
struct Boxes {
    let bytes: [UInt8]

    func number(_ at: Int, _ size: Int) -> Int {
        guard at >= 0, at + size <= bytes.count else { return 0 }
        return bytes[at..<(at + size)].reduce(0) { $0 << 8 | Int($1) }
    }

    /// The boxes lying side by side in a stretch: name, where the inside begins, where it ends (that may be beyond what has been read).
    func list(_ from: Int, _ to: Int) -> [(name: String, from: Int, to: Int)] {
        var found: [(String, Int, Int)] = [], p = from
        while p + 8 <= min(to, bytes.count) {
            var size = number(p, 4), head = 8
            if size == 1 { size = number(p + 8, 8); head = 16 }
            guard size >= head else { break }
            found.append((String(decoding: bytes[(p + 4)..<(p + 8)], as: UTF8.self), p + head, p + size))
            p += size
        }
        return found
    }

    /// Goes down through the boxes by their names.
    func find(_ path: [String], _ from: Int = 0, _ to: Int = .max) -> (from: Int, to: Int)? {
        guard let first = path.first, let b = list(from, to).first(where: { $0.name == first }) else { return nil }
        if path.count == 1 { return (b.from, b.to) }
        // Two boxes have something of their own before the ones inside.
        let skip = first == "stsd" ? 8 : first == "mp4a" ? 28 : 0
        return find(Array(path.dropFirst()), b.from + skip, b.to)
    }
}

/// What lies where in a sound file on a server, from the few bytes it begins with.
struct SoundIndex {
    struct Piece: Equatable { let from: Int; let size: Int; let start: Double; let length: Double }
    let pieces: [Piece]
    let format: AVAudioFormat
    let cookie: Data
    let scale: Double

    /// nil while the index isn't there whole.
    init?(_ head: Data) {
        let b = Boxes(bytes: [UInt8](head))
        guard let mp4a = b.find(["moov", "trak", "mdia", "minf", "stbl", "stsd", "mp4a"]), let esds = b.find(["esds"], mp4a.from + 28, mp4a.to),
              let mdhd = b.find(["moov", "trak", "mdia", "mdhd"]), let sidx = b.find(["sidx"]), sidx.to <= b.bytes.count else { return nil }
        scale = Double(b.number(mdhd.from + (b.number(mdhd.from, 1) == 1 ? 20 : 12), 4))
        let channels = b.number(mp4a.from + 16, 2), rate = Double(b.number(mp4a.from + 24, 2))
        guard scale > 0, rate > 0, channels > 0, channels <= 2 else { return nil }
        var about = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 1024,
                                                mBytesPerFrame: 0, mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 0, mReserved: 0)
        guard let f = AVAudioFormat(streamDescription: &about) else { return nil }
        format = f
        cookie = Data(b.bytes[(esds.from + 4)..<esds.to])
        let wide = b.number(sidx.from, 1) == 1
        let own = Double(b.number(sidx.from + 8, 4))
        var time = Double(b.number(sidx.from + 12, wide ? 8 : 4)), at = sidx.to + b.number(sidx.from + (wide ? 20 : 16), wide ? 8 : 4)
        let first = sidx.from + (wide ? 28 : 20), count = b.number(first + 2, 2)
        guard own > 0, count > 0 else { return nil }
        pieces = (0..<count).map { i in
            let p = first + 4 + i * 12, size = b.number(p, 4) & 0x7FFF_FFFF, length = Double(b.number(p + 4, 4))
            defer { at += size; time += length }
            return Piece(from: at, size: size, start: time / own, length: length / own)
        }
    }

    func piece(at time: Double) -> Int { pieces.lastIndex { $0.start <= time } ?? 0 }

    /// The packets of one piece and the second the first of them begins at.
    func packets(_ data: Data) -> (packed: AVAudioCompressedBuffer, start: Double)? {
        let b = Boxes(bytes: [UInt8](data))
        var sizes: [Int] = [], start = 0.0, body = Data()
        for box in b.list(0, b.bytes.count) {
            if box.name == "moof", let traf = b.find(["traf"], box.from, box.to) {
                var usual = 0
                for t in b.list(traf.from, traf.to) {
                    let flags = b.number(t.from + 1, 3)
                    if t.name == "tfhd", flags & 0x10 != 0 {
                        usual = b.number(t.from + 8 + (flags & 1 != 0 ? 8 : 0) + (flags & 2 != 0 ? 4 : 0) + (flags & 8 != 0 ? 4 : 0), 4)
                    }
                    if t.name == "tfdt", sizes.isEmpty { start = Double(b.number(t.from + 4, b.number(t.from, 1) == 1 ? 8 : 4)) / scale }
                    guard t.name == "trun" else { continue }
                    let step = [0x100, 0x200, 0x400, 0x800].reduce(0) { $0 + (flags & $1 != 0 ? 4 : 0) }
                    var p = t.from + 8 + (flags & 1 != 0 ? 4 : 0) + (flags & 4 != 0 ? 4 : 0)
                    for _ in 0..<b.number(t.from + 4, 4) {
                        sizes.append(flags & 0x200 != 0 ? b.number(p + (flags & 0x100 != 0 ? 4 : 0), 4) : usual)
                        p += step
                    }
                }
            } else if box.name == "mdat" {
                body.append(contentsOf: b.bytes[box.from..<min(box.to, b.bytes.count)])
            }
        }
        guard let most = sizes.max(), most > 0, sizes.reduce(0, +) <= body.count else { return nil }
        let packed = AVAudioCompressedBuffer(format: format, packetCapacity: AVAudioPacketCount(sizes.count), maximumPacketSize: most)
        body.withUnsafeBytes { packed.data.copyMemory(from: $0.baseAddress!, byteCount: sizes.reduce(0, +)) }
        var at = 0
        for (i, size) in sizes.enumerated() {
            packed.packetDescriptions?[i] = AudioStreamPacketDescription(mStartOffset: Int64(at), mVariableFramesInPacket: 0, mDataByteSize: UInt32(size))
            at += size
        }
        packed.packetCount = AVAudioPacketCount(sizes.count)
        packed.byteLength = UInt32(at)
        return (packed, start)
    }
}

/// Gives sound bit by bit, from some second on: samples side by side, and the second they belong to.
protocol SoundMaker {
    mutating func next() async throws -> (AVAudioPCMBuffer, Double)?
}

/// The sound of a video on a server. Fetched in pieces by their place: asked for in one go it comes at the speed of listening.
struct NetSound: SoundMaker {
    struct Failure: Error {}
    let url: URL
    let from: Double
    private var index: SoundIndex?
    private var decoder: AVAudioConverter?
    private var at = 0

    init(url: URL, from: Double) { self.url = url; self.from = from }

    private func read(_ from: Int, _ size: Int) async throws -> Data {
        var ask = URLRequest(url: url, timeoutInterval: 15)
        ask.setValue("bytes=\(from)-\(from + size - 1)", forHTTPHeaderField: "Range")
        for attempt in 0..<3 {
            do {
                let (data, answer) = try await Traces.session.data(for: ask)
                if let code = (answer as? HTTPURLResponse)?.statusCode, code == 206 { return data }
                throw Failure()
            } catch {
                if attempt == 2 || Task.isCancelled || error is Failure { throw error }
                try await Task.sleep(for: .seconds(1))
            }
        }
        throw Failure()
    }

    mutating func next() async throws -> (AVAudioPCMBuffer, Double)? {
        if index == nil {
            var size = 40_000
            while index == nil, size < 2_000_000 { index = SoundIndex(try await read(0, size)); size *= 7 }
            guard let index, let out = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: index.format.sampleRate, channels: index.format.channelCount, interleaved: true),
                  let made = AVAudioConverter(from: index.format, to: out) else { throw Failure() }
            made.magicCookie = index.cookie
            made.primeMethod = .none
            decoder = made
            // One earlier, so that the decoder is in full swing when it counts.
            at = index.piece(at: max(from - 0.1, 0))
        }
        guard let index, let decoder, at < index.pieces.count else { return nil }
        let piece = index.pieces[at]
        at += 1
        guard let (packed, start) = index.packets(try await read(piece.from, piece.size)),
              let out = AVAudioPCMBuffer(pcmFormat: decoder.outputFormat, frameCapacity: (packed.packetCount + 4) * 1024) else { throw Failure() }
        var given = false, problem: NSError?
        decoder.convert(to: out, error: &problem) { _, state in
            state.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : packed
        }
        if let problem { throw problem }
        return (out, start)
    }
}

/// The sound of a file on the Mac.
struct FileSound: SoundMaker {
    let reader: AVAssetReader
    let output: AVAssetReaderTrackOutput

    init?(asset: AVAsset, track: AVAssetTrack, from: Double) {
        guard let r = try? AVAssetReader(asset: asset) else { return nil }
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
                                                                        AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false, AVNumberOfChannelsKey: 2])
        output.alwaysCopiesSampleData = false
        guard r.canAdd(output) else { return nil }
        r.add(output)
        r.timeRange = CMTimeRange(start: CMTime(seconds: max(from, 0), preferredTimescale: 48000), duration: .positiveInfinity)
        guard r.startReading() else { return nil }
        reader = r
    }

    mutating func next() async throws -> (AVAudioPCMBuffer, Double)? {
        while let s = output.copyNextSampleBuffer() {
            let n = CMSampleBufferGetNumSamples(s)
            guard n > 0, let about = CMSampleBufferGetFormatDescription(s) else { continue }
            let format = AVAudioFormat(cmAudioFormatDescription: about)
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
            out.frameLength = AVAudioFrameCount(n)
            guard CMSampleBufferCopyPCMDataIntoAudioBufferList(s, at: 0, frameCount: Int32(n), into: out.mutableAudioBufferList) == noErr else { return nil }
            return (out, CMSampleBufferGetPresentationTimeStamp(s).seconds)
        }
        if let error = reader.error { throw error }
        return nil
    }
}

/// What can be done with the sound.
struct SoundWork: Equatable, Codable {
    /// Quiet places louder, loud ones quieter.
    var steady = false
    /// Words clearer than what is around them.
    var voice = false
    var isOn: Bool { steady || voice }
}

/// Does it, sample by sample.
final class SoundShaper {
    /// One bend in the line of tones.
    private struct Bend {
        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
        var state = [(Double, Double)](repeating: (0, 0), count: 2)

        enum Kind { case cutLow, hill, lowShelf }
        init(_ kind: Kind, _ tone: Double, rate: Double, db: Double = 0, width q: Double = 0.707) {
            let w = 2 * Double.pi * min(tone, rate * 0.45) / rate, c = cos(w), s = sin(w), al = s / (2 * q), a = pow(10, db / 40)
            let n: (Double, Double, Double, Double, Double, Double) = switch kind {
            case .cutLow: ((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + al, -2 * c, 1 - al)
            case .hill: (1 + al * a, -2 * c, 1 - al * a, 1 + al / a, -2 * c, 1 - al / a)
            case .lowShelf:
                (a * ((a + 1) - (a - 1) * c + 2 * a.squareRoot() * al), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - 2 * a.squareRoot() * al),
                 (a + 1) + (a - 1) * c + 2 * a.squareRoot() * al, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - 2 * a.squareRoot() * al)
            }
            b0 = n.0 / n.3; b1 = n.1 / n.3; b2 = n.2 / n.3; a1 = n.4 / n.3; a2 = n.5 / n.3
        }

        mutating func run(_ x: Double, _ ch: Int) -> Double {
            let y = b0 * x + state[ch].0
            state[ch].0 = b1 * x - a1 * y + state[ch].1
            state[ch].1 = b2 * x - a2 * y
            return y
        }
    }

    private let work: SoundWork
    private var bends: [Bend] = []
    private let rate: Double
    /// How loud it is, slowly followed, and what it is multiplied by.
    private var loud = 0.0
    private var gain = 1.0

    init(_ work: SoundWork, rate: Double) {
        self.work = work
        self.rate = rate
        if work.voice {
            bends = [Bend(.cutLow, 90, rate: rate), Bend(.lowShelf, 260, rate: rate, db: -4), Bend(.hill, 2600, rate: rate, db: 5.5, width: 0.8)]
        }
    }

    /// Works on the samples from one place to another, where they lie.
    func run(_ buffer: AVAudioPCMBuffer, from: Int = 0, count: Int? = nil) {
        guard work.isOn, let data = buffer.floatChannelData?[0] else { return }
        let channels = Int(buffer.format.channelCount), all = min(from + (count ?? .max / 2), Int(buffer.frameLength)), block = 128
        var at = from
        while at < all {
            let n = min(block, all - at), p = data + at * channels
            if work.voice {
                for i in 0..<n {
                    // What stands in the middle is mostly speech; music and noise are wide.
                    if channels == 2 {
                        let l = Double(p[i * 2]), r = Double(p[i * 2 + 1]), mid = (l + r) / 2, side = (l - r) / 2 * 0.55
                        p[i * 2] = Float(mid + side); p[i * 2 + 1] = Float(mid - side)
                    }
                    for ch in 0..<min(channels, 2) {
                        var x = Double(p[i * channels + ch])
                        for b in bends.indices { x = bends[b].run(x, ch) }
                        p[i * channels + ch] = Float(x)
                    }
                }
            }
            var power: Float = 0
            vDSP_measqv(p, 1, &power, vDSP_Length(n * channels))
            let now = Double(power), span = Double(n) / rate
            // Loud at once, quiet only after a while: words don't pump.
            loud += (now - loud) * (1 - exp(-span / (now > loud ? 0.06 : 1.2)))
            let db = 10 * log10(max(loud, 1e-9))
            var want = 0.0
            if work.steady { want = db < -55 ? 0 : max(min((-19 - db) * 0.75, 12), -14) }
            else { want = 2.5 - max(db + 22, 0) * 0.45 }
            if work.steady, work.voice { want += 1.5 }
            let aim = pow(10, want / 20), before = gain
            gain += (aim - gain) * (1 - exp(-span / (aim < gain ? 0.03 : 0.6)))
            for i in 0..<n {
                let g = before + (gain - before) * Double(i + 1) / Double(n)
                for ch in 0..<channels {
                    let x = Double(p[i * channels + ch]) * g, size = abs(x)
                    // Never over the edge: the last bit bends instead of breaking.
                    p[i * channels + ch] = Float(size < 0.75 ? x : (x < 0 ? -1 : 1) * (0.75 + 0.23 * tanh((size - 0.75) / 0.23)))
                }
            }
            at += n
        }
    }
}

/// The sound on a way of its own: worked on, and played in step with the picture.
@MainActor
final class SoundPath {
    private let renderer = AVSampleBufferAudioRenderer()
    private let clock = AVSampleBufferRenderSynchronizer()
    private var feed: Task<Void, Never>?
    /// The sound is there up to this second.
    private(set) var edge = 0.0
    private(set) var ended = false
    private(set) var failed = false

    init(_ make: @escaping @Sendable () async throws -> (any SoundMaker)?, from: Double, work: SoundWork) {
        renderer.audioTimePitchAlgorithm = .timeDomain
        clock.addRenderer(renderer)
        // Whether there is enough to begin with is decided here, in `follow`.
        clock.delaysRateChangeUntilHasSufficientMediaData = false
        edge = from
        let renderer = renderer
        feed = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                guard var maker = try await make() else { throw NetSound.Failure() }
                var shaper: SoundShaper?
                while !Task.isCancelled, let (sound, start) = try await maker.next() {
                    let rate = sound.format.sampleRate
                    if shaper == nil { shaper = SoundShaper(work, rate: rate) }
                    // In small bits: the first one is heard at once, and what lies ready stays little.
                    var i = max(0, Int(((from - start) * rate).rounded(.up)))
                    while i < Int(sound.frameLength), !Task.isCancelled {
                        let n = min(8192, Int(sound.frameLength) - i)
                        shaper?.run(sound, from: i, count: n)
                        while !renderer.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(40)) }
                        guard let bit = Self.sample(sound, i, n, start + Double(i) / rate) else { throw NetSound.Failure() }
                        renderer.enqueue(bit)
                        i += n
                        let end = start + Double(i) / rate
                        await MainActor.run { [weak self] in self?.edge = end }
                    }
                }
                await MainActor.run { [weak self] in self?.ended = true }
            } catch {
                if !Task.isCancelled { await MainActor.run { [weak self] in self?.failed = true } }
            }
        }
    }

    var volume: Float {
        get { renderer.volume }
        set { renderer.volume = newValue }
    }

    /// Follows the picture's clock. Says whether there is something to hear at that second.
    func follow(_ time: Double, rate: Float) -> Bool {
        guard !failed, edge - time > (clock.rate > 0 ? 0.05 : 0.4) || ended else {
            if clock.rate != 0 { clock.rate = 0 }
            return false
        }
        if rate == 0 { if clock.rate != 0 { clock.rate = 0 } }
        else if clock.rate != rate || abs(clock.currentTime().seconds - time) > 0.045 {
            clock.setRate(rate, time: CMTime(seconds: time, preferredTimescale: 90000), atHostTime: CMClockGetTime(CMClockGetHostTimeClock()))
        }
        return true
    }

    /// How far it is from the picture, in seconds.
    func gap(_ time: Double) -> Double { clock.currentTime().seconds - time }

    func stop() {
        feed?.cancel()
        clock.rate = 0
        renderer.flush()
    }

    private nonisolated static func sample(_ sound: AVAudioPCMBuffer, _ from: Int, _ count: Int, _ time: Double) -> CMSampleBuffer? {
        let frame = Int(sound.format.streamDescription.pointee.mBytesPerFrame), size = count * frame
        var block: CMBlockBuffer?, out: CMSampleBuffer?
        guard let data = sound.floatChannelData?[0],
              CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
                                                 dataLength: size, flags: 0, blockBufferOut: &block) == noErr, let block,
              CMBlockBufferReplaceDataBytes(with: UnsafeRawPointer(data) + from * frame, blockBuffer: block, offsetIntoDestination: 0, dataLength: size) == noErr,
              CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: sound.format.formatDescription, sampleCount: count,
                                                                   presentationTimeStamp: CMTime(seconds: time, preferredTimescale: CMTimeScale(sound.format.sampleRate)),
                                                                   packetDescriptions: nil, sampleBufferOut: &out) == noErr else { return nil }
        return out
    }
}
