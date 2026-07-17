import CoreServices
import Foundation

/// Kernel-level FSEvents watch on ~/.codex/sessions/ — detects activity from threads
/// driven by other Codex clients without polling (research R2). The 1 s FSEvents
/// latency doubles as a debounce for reconcile storms.
final class SessionsWatcher: @unchecked Sendable {
    let changes: AsyncStream<Void>

    private let continuation: AsyncStream<Void>.Continuation
    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "dev.codexmicromac.sessionswatcher")

    static var defaultDirectory: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".codex/sessions", isDirectory: true)
    }

    init?(directory: URL = SessionsWatcher.defaultDirectory) {
        guard FileManager.default.fileExists(atPath: directory.path) else { return nil }
        (changes, continuation) = AsyncStream.makeStream()

        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<SessionsWatcher>.fromOpaque(info).takeUnretainedValue()
            watcher.continuation.yield()
        }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        guard
            let stream = FSEventStreamCreate(
                kCFAllocatorDefault,
                callback,
                &context,
                [directory.path] as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                1.0,
                FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)
            )
        else { return nil }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        continuation.finish()
    }

    deinit {
        stop()
    }
}
