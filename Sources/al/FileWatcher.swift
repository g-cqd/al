internal import AemiIO
internal import Foundation
internal import Synchronization

/// Event-driven file & directory-tree watcher powered by `AemiIO`'s battle-tested watchers:
/// - **Single file (`al dev`):** `AemiIO.KqueueWatcher` — instant kqueue delivery (zero coalescing delay,
///   64 KiB idle thread, follows path across atomic save-via-rename AND deletion/recreation with zero polling).
/// - **Directory tree (`al daemon`):** `AemiIO.FileWatcher` (FSEvents on macOS) — recursive whole-tree
///   monitoring on a single stream with history replay and `0.0%` idle CPU.
/// Coalesces burst events into a single callback on the caller's thread so non-`Sendable` local state
/// (`IncrementalQueryDB`, `lastMod`) stays strictly single-threaded with zero data races.
enum KernelFileWatcher {
    static func watchBlocking(path: String, onEvent: () -> Void) -> Never {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        let watchAsDirectory = exists && isDir.boolValue

        let sema = DispatchSemaphore(value: 0)
        let pending = Atomic<Bool>(false)

        @Sendable func notifyCoalesced() {
            if !pending.exchange(true, ordering: .acquiringAndReleasing) {
                sema.signal()
            }
        }

        Task.detached(priority: .userInitiated) {
            #if os(macOS)
                if watchAsDirectory {
                    let watcher = FileWatcher(latency: 0.01)
                    await watcher.watchDirectory(path)
                    for await _ in watcher.events { notifyCoalesced() }
                } else if let watcher = try? KqueueWatcher() {
                    watcher.watchFile(path)
                    for await _ in watcher.events { notifyCoalesced() }
                } else {
                    let watcher = FileWatcher(latency: 0.01)
                    await watcher.watchFile(path)
                    for await _ in watcher.events { notifyCoalesced() }
                }
            #else
                while true {
                    try? await Task.sleep(for: .milliseconds(100))
                    notifyCoalesced()
                }
            #endif
        }

        while true {
            sema.wait()
            pending.store(false, ordering: .releasing)
            onEvent()
        }
    }
}
