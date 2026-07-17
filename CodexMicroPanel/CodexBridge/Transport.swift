import Foundation

/// Bidirectional message transport: one JSON message per element/send.
/// `incoming` finishes when the peer goes away (process exit, EOF).
protocol JSONRPCTransport: Sendable {
    var incoming: AsyncStream<Data> { get }
    func send(_ data: Data) throws
    func terminate()
}

enum TransportError: Error {
    case closed
    case spawnFailed(String)
}

/// Spawns a subprocess and frames newline-delimited JSON over its stdio.
final class ProcessTransport: JSONRPCTransport, @unchecked Sendable {
    let incoming: AsyncStream<Data>

    private let lock = NSLock()
    private let process: Process
    private let stdinHandle: FileHandle
    private var closed = false

    init(executable: URL, arguments: [String]) throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        // Local-only IPC; scrub inherited environment down to essentials.
        process.environment = ProcessInfo.processInfo.environment.filter {
            ["PATH", "HOME", "USER", "TMPDIR", "SHELL", "LANG"].contains($0.key)
        }

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice

        let (stream, continuation) = AsyncStream<Data>.makeStream()
        incoming = stream
        self.process = process
        self.stdinHandle = stdinPipe.fileHandleForWriting

        let framer = LineFramer()
        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                continuation.finish()
                return
            }
            for line in framer.consume(chunk) {
                continuation.yield(line)
            }
        }
        process.terminationHandler = { _ in
            continuation.finish()
        }

        do {
            try process.run()
        } catch {
            continuation.finish()
            throw TransportError.spawnFailed(error.localizedDescription)
        }
    }

    func send(_ data: Data) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !closed, process.isRunning else { throw TransportError.closed }
        var framed = data
        framed.append(0x0A)
        try stdinHandle.write(contentsOf: framed)
    }

    func terminate() {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        closed = true
        try? stdinHandle.close()
        if process.isRunning { process.terminate() }
    }
}

/// Accumulates raw chunks and splits complete newline-terminated messages.
final class LineFramer: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()

    func consume(_ chunk: Data) -> [Data] {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(chunk)
        var lines: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<newline)
            buffer.removeSubrange(buffer.startIndex...newline)
            if !line.isEmpty { lines.append(line) }
        }
        return lines
    }
}
