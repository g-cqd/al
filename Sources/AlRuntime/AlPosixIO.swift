internal import Darwin

/// POSIX error wrapper carrying the raw Darwin `errno`.
public struct AlRuntimeError: Error, Sendable, Equatable {
    public let message: String
    public let errnoCode: Int32

    public init(_ message: String, errnoCode: Int32 = 0) {
        self.message = message
        self.errnoCode = errnoCode
    }
}

/// POSIX file I/O runtime backend for `al.std.io` (`open`/`read`/`write`/`close`, Apple Silicon & POSIX).
public enum AlPosixIO {
    /// Atomically writes `bytes` to `path` using `O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC`.
    public static func writeFile(path: String, bytes: [UInt8]) throws(AlRuntimeError) {
        let fd = Darwin.open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, mode_t(0o644))
        guard fd >= 0 else {
            throw AlRuntimeError("open(\(path)) failed", errnoCode: errno)
        }
        defer { _ = Darwin.close(fd) }

        var written = 0
        var writeErrno: Int32 = 0
        bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while written < bytes.count {
                let res = Darwin.write(fd, base.advanced(by: written), bytes.count - written)
                if res < 0 {
                    if errno == EINTR { continue }
                    writeErrno = errno
                    return
                }
                written += res
            }
        }
        if writeErrno != 0 {
            throw AlRuntimeError("write(\(path)) failed", errnoCode: writeErrno)
        }
    }

    /// Reads all bytes from `path` using `O_RDONLY | O_CLOEXEC` with bounded chunk reads.
    public static func readFile(path: String) throws(AlRuntimeError) -> [UInt8] {
        let fd = Darwin.open(path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else {
            throw AlRuntimeError("open(\(path)) failed", errnoCode: errno)
        }
        defer { _ = Darwin.close(fd) }

        var out: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = chunk.withUnsafeMutableBytes { buf -> Int in
                guard let ptr = buf.baseAddress else { return -1 }
                return Darwin.read(fd, ptr, buf.count)
            }
            if count < 0 {
                if errno == EINTR { continue }
                throw AlRuntimeError("read(\(path)) failed", errnoCode: errno)
            }
            if count == 0 { break }
            out.append(contentsOf: chunk[0 ..< count])
        }
        return out
    }
}
