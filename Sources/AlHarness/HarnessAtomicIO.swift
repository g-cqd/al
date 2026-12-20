public import Foundation

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#elseif canImport(Musl)
    internal import Musl
#endif

/// POSIX-hardened file I/O (`O_CREAT | O_EXCL | O_NOFOLLOW` `0600` + `fsync` + `rename`),
/// isolated temporary workspace management, and host telemetry readers (`loadavg`, `rusage`, open FDs).
public enum HarnessAtomicIO {
    /// Atomically writes `data` to `path` via an exclusive `0600` sibling temp file + `fsync` + `rename`.
    /// Refuses symlink targets and guarantees zero partial writes on failure.
    public static func writeAtomically(_ data: Data, toPath path: String) throws(HarnessError) {
        let url = URL(fileURLWithPath: path)
        let dirURL = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: dirURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw HarnessError("failed creating parent directory for '\(path)': \(error)")
        }

        var st = stat()
        if lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK {
            throw HarnessError("refusing to write through symlink '\(path)'")
        }

        let dir = dirURL.path
        let base = url.lastPathComponent
        let nonce = UUID().uuidString.prefix(12)
        let tmpPath = "\(dir)/.\(base).tmp.\(getpid()).\(nonce)"
        let fd = open(tmpPath, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            throw HarnessError("failed creating exclusive temp file '\(tmpPath)' (errno=\(errno))")
        }

        var closed = false
        var renamed = false
        defer {
            if !closed { _ = close(fd) }
            if !renamed { _ = unlink(tmpPath) }
        }

        let bytes = Array(data)
        var written = 0
        while written < bytes.count {
            let n = bytes.withUnsafeBytes { raw -> Int in
                guard let ptr = raw.baseAddress else { return 0 }
                return write(fd, ptr.advanced(by: written), bytes.count - written)
            }
            if n < 0 {
                if errno == EINTR { continue }
                throw HarnessError("write failed for '\(tmpPath)' (errno=\(errno))")
            }
            if n == 0 {
                throw HarnessError("short write for '\(tmpPath)'")
            }
            written += n
        }
        if fsync(fd) != 0 {
            throw HarnessError("fsync failed for '\(tmpPath)' (errno=\(errno))")
        }
        if close(fd) != 0 {
            closed = true
            throw HarnessError("close failed for '\(tmpPath)' (errno=\(errno))")
        }
        closed = true

        if lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK {
            throw HarnessError("refusing to replace symlink '\(path)'")
        }
        if rename(tmpPath, path) != 0 {
            throw HarnessError("atomic rename '\(tmpPath)' -> '\(path)' failed (errno=\(errno))")
        }
        renamed = true
    }

    public static func writeAtomically(_ text: String, toPath path: String) throws(HarnessError) {
        try writeAtomically(Data(text.utf8), toPath: path)
    }

    /// Creates an isolated `0700` temp directory under `TMPDIR`, runs `body`, and always deletes it on exit.
    public static func withIsolatedTempDir<T>(prefix: String = "al-harness", _ body: (String) throws -> T) rethrows -> T
    {
        let base = FileManager.default.temporaryDirectory.path
        let dir = "\(base)/\(prefix)-\(getpid())-\(UUID().uuidString.prefix(12))"
        try? FileManager.default.createDirectory(
            atPath: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(atPath: dir) }
        return try body(dir)
    }

    /// Reads 1-minute system load average, logical core count, and platform metadata.
    public static func captureHostTelemetry() -> HostTelemetry {
        var avgs: [Double] = [0.0, 0.0, 0.0]
        _ = getloadavg(&avgs, 3)
        let cores = max(1, ProcessInfo.processInfo.processorCount)
        #if os(macOS)
            let osName = "macos"
        #elseif os(Linux)
            let osName = "linux"
        #else
            let osName = "unknown"
        #endif
        #if arch(arm64)
            let archName = "arm64"
        #elseif arch(x86_64)
            let archName = "x86_64"
        #else
            let archName = "unknown"
        #endif
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return HostTelemetry(
            os: osName,
            arch: archName,
            coreCount: cores,
            loadAvg1m: avgs[0],
            timestampUTC: formatter.string(from: Date())
        )
    }

    /// Returns current process resident peak memory (`ru_maxrss`) normalized to bytes (macOS returns bytes; Linux KiB).
    public static func currentMaxRSSBytes() -> Int {
        var usage = rusage()
        #if os(macOS)
            guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
            return Int(usage.ru_maxrss)
        #else
            guard getrusage(Int32(RUSAGE_SELF.rawValue), &usage) == 0 else { return 0 }
            return Int(usage.ru_maxrss) * 1024
        #endif
    }

    /// Counts currently open file descriptors in `/dev/fd` (macOS) or `/proc/self/fd` (Linux) for FD-leak checks.
    public static func openFileDescriptorCount() -> Int {
        #if os(macOS)
            let fdDir = "/dev/fd"
        #else
            let fdDir = "/proc/self/fd"
        #endif
        return (try? FileManager.default.contentsOfDirectory(atPath: fdDir).count) ?? -1
    }

    /// Expands a target path list (files or directories) into sorted `.al` source paths relative to `rootDir`.
    public static func collectAlFiles(paths: [String], relativeTo rootDir: String) -> [String] {
        var results: [String] = []
        let fm = FileManager.default
        for raw in paths {
            let full = raw.hasPrefix("/") ? raw : "\(rootDir)/\(raw)"
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: full, isDirectory: &isDir) else { continue }
            if !isDir.boolValue {
                if full.hasSuffix(".al") { results.append(full) }
                continue
            }
            if let enumerator = fm.enumerator(atPath: full) {
                while let rel = enumerator.nextObject() as? String {
                    if rel.hasSuffix(".al") {
                        results.append("\(full)/\(rel)")
                    }
                }
            }
        }
        return Array(Set(results)).sorted()
    }
}
