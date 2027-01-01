import Foundation

/// Thread-safe data accumulator for pipe output.
final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
    var value: Data { lock.lock(); defer { lock.unlock() }; return data }
}

struct ProcessResult {
    let status: Int32
    let stdout: Data
    let stderr: String
    var stdoutString: String { String(decoding: stdout, as: UTF8.self) }
}

enum ProcessRunner {
    /// Runs a process to completion and captures its output. When the task is cancelled, the process ends too.
    static func run(_ exe: URL, _ args: [String], environment: [String: String]? = nil) async throws -> ProcessResult {
        let p = Process()
        return try await withTaskCancellationHandler { try await run(p, exe, args, environment) } onCancel: {
            if p.isRunning { p.terminate() }
        }
    }

    private static func run(_ p: Process, _ exe: URL, _ args: [String], _ environment: [String: String]?) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { cont in
            p.executableURL = exe
            p.arguments = args
            if let environment { p.environment = environment }
            let outPipe = Pipe(), errPipe = Pipe()
            p.standardOutput = outPipe
            p.standardError = errPipe
            p.standardInput = FileHandle.nullDevice
            let out = LockedData(), err = LockedData()
            let group = DispatchGroup()
            group.enter(); group.enter(); group.enter()
            outPipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; group.leave() } else { out.append(d) }
            }
            errPipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; group.leave() } else { err.append(d) }
            }
            p.terminationHandler = { _ in group.leave() }
            do {
                try p.run()
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                cont.resume(throwing: error)
                return
            }
            group.notify(queue: .global()) {
                cont.resume(returning: ProcessResult(status: p.terminationStatus,
                                                     stdout: out.value,
                                                     stderr: String(decoding: err.value, as: UTF8.self)))
            }
        }
    }
}

/// Splits a byte stream into lines on \n or \r.
final class LineSplitter: @unchecked Sendable {
    private var buffer = Data()
    private let emit: (String) -> Void
    init(_ emit: @escaping (String) -> Void) { self.emit = emit }

    func feed(_ d: Data) {
        buffer.append(d)
        while let idx = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
            let lineData = buffer[buffer.startIndex..<idx]
            let line = String(decoding: lineData, as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...idx)
            if !line.isEmpty { emit(line) }
        }
    }

    func finish() {
        if !buffer.isEmpty {
            emit(String(decoding: buffer, as: UTF8.self))
            buffer.removeAll()
        }
    }
}

/// A long-running process whose output is delivered line by line on the main thread.
final class StreamingProcess: @unchecked Sendable {
    let process = Process()
    var onLine: (@MainActor (String) -> Void)?
    var onExit: (@MainActor (Int32) -> Void)?

    init(executable: URL, arguments: [String], environment: [String: String]) {
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
    }

    func start() throws {
        let outPipe = Pipe(), errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        let deliver: @Sendable (String) -> Void = { [weak self] line in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.onLine?(line) }
            }
        }
        let outSplitter = LineSplitter(deliver)
        let errSplitter = LineSplitter(deliver)
        let group = DispatchGroup()
        group.enter(); group.enter(); group.enter()

        outPipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; outSplitter.finish(); group.leave() } else { outSplitter.feed(d) }
        }
        errPipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; errSplitter.finish(); group.leave() } else { errSplitter.feed(d) }
        }
        process.terminationHandler = { _ in group.leave() }

        do {
            try process.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            throw error
        }
        group.notify(queue: .main) { [self] in
            let code = process.terminationStatus
            MainActor.assumeIsolated { self.onExit?(code) }
        }
    }

    var isRunning: Bool { process.isRunning }

    /// Graceful stop (SIGINT), escalating to SIGTERM / SIGKILL.
    func stop() {
        guard process.isRunning else { return }
        process.interrupt()
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.process.isRunning else { return }
            self.process.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [weak self] in
                if self?.process.isRunning == true { kill(pid, SIGKILL) }
            }
        }
    }
}
