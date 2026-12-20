internal import AemiDigest
internal import Foundation

#if canImport(Darwin)
    internal import Darwin
    internal import MachO
#elseif canImport(Glibc)
    internal import Glibc
#elseif canImport(Musl)
    internal import Musl
#endif

extension ProofCache {
    /// Content digest of the running compiler executable so rebuilding `al` invalidates stale on-disk proof caches.
    public static let currentBuildStamp: String = computeExecutableBuildStamp()

    static func writeAtomically(_ data: Data, toPath path: String) throws(VerificationIOError) {
        let url = URL(fileURLWithPath: path)
        let dir = url.deletingLastPathComponent().path
        let base = url.lastPathComponent
        let pid = getpid()
        let nonce = UUID().uuidString.prefix(12)
        let tmpPath = "\(dir)/.\(base).tmp.\(pid).\(nonce)"

        let fd = open(tmpPath, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            throw VerificationIOError("failed creating exclusive temp file '\(tmpPath)' (errno=\(errno))")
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
            let chunk = bytes.withUnsafeBytes { raw -> Int in
                guard let basePtr = raw.baseAddress else { return 0 }
                return write(fd, basePtr.advanced(by: written), bytes.count - written)
            }
            if chunk < 0 {
                if errno == EINTR { continue }
                throw VerificationIOError("failed writing proof cache temp file '\(tmpPath)' (errno=\(errno))")
            }
            if chunk == 0 {
                throw VerificationIOError("short write while saving proof cache temp file '\(tmpPath)'")
            }
            written += chunk
        }

        if fsync(fd) != 0 {
            throw VerificationIOError("failed fsyncing proof cache temp file '\(tmpPath)' (errno=\(errno))")
        }
        if close(fd) != 0 {
            closed = true
            throw VerificationIOError("failed closing proof cache temp file '\(tmpPath)' (errno=\(errno))")
        }
        closed = true

        var st = stat()
        if lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK {
            throw VerificationIOError("refusing to replace symlinked proof cache '\(path)'")
        }
        if rename(tmpPath, path) != 0 {
            throw VerificationIOError("failed atomically renaming '\(tmpPath)' to '\(path)' (errno=\(errno))")
        }
        renamed = true
    }

    private static func computeExecutableBuildStamp() -> String {
        guard let exePath = resolveExecutablePath() else {
            return sha256Hex("fallback|\(schemaVersion)")
        }
        let fd = open(exePath, O_RDONLY)
        guard fd >= 0 else { return sha256Hex("fallback|\(schemaVersion)") }
        defer { _ = close(fd) }

        var hasher = ContentDigest.SHA256()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let ptr = raw.baseAddress else { return 0 }
                return read(fd, ptr, raw.count)
            }
            if count < 0 {
                if errno == EINTR { continue }
                return sha256Hex("fallback|\(schemaVersion)")
            }
            if count == 0 { break }
            hasher.update(buffer[0 ..< count])
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func resolveExecutablePath() -> String? {
        #if canImport(Darwin)
            var size: UInt32 = 0
            _ = _NSGetExecutablePath(nil, &size)
            guard size > 0 else { return nil }
            var buf = [CChar](repeating: 0, count: Int(size))
            guard _NSGetExecutablePath(&buf, &size) == 0 else { return nil }
            return buf.withUnsafeBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return nil }
                return String(cString: base)
            }
        #else
            var buf = [CChar](repeating: 0, count: 4096)
            let len = readlink("/proc/self/exe", &buf, buf.count - 1)
            guard len > 0 else { return CommandLine.arguments.first }
            buf[len] = 0
            return buf.withUnsafeBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return nil }
                return String(cString: base)
            }
        #endif
    }
}
