internal import Darwin

@_silgen_name("kevent")
private func darwinKevent(
    _ kq: Int32,
    _ changelist: UnsafePointer<kevent>?,
    _ nchanges: Int32,
    _ eventlist: UnsafeMutablePointer<kevent>?,
    _ nevents: Int32,
    _ timeout: UnsafePointer<timespec>?
) -> Int32

/// POSIX BSD TCP + Darwin `kqueue` networking runtime backend for `al.std.net`.
public enum AlPosixNet {
    /// Opens a loopback (`127.0.0.1`) IPv4 TCP listener on an OS-assigned ephemeral port (`port = 0`).
    /// Returns `(listenerFD, boundHostPort)`.
    public static func listenLoopback(backlog: Int32 = 128) throws(AlRuntimeError) -> (fd: Int32, port: UInt16) {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { throw AlRuntimeError("socket() failed", errnoCode: errno) }

        var yes: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: UInt32(0x7F00_0001).bigEndian)

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0 else {
            let err = errno
            _ = Darwin.close(fd)
            throw AlRuntimeError("bind() failed", errnoCode: err)
        }
        guard Darwin.listen(fd, backlog) == 0 else {
            let err = errno
            _ = Darwin.close(fd)
            throw AlRuntimeError("listen() failed", errnoCode: err)
        }

        var bound = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &bound) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.getsockname(fd, sa, &len)
            }
        }
        return (fd, UInt16(bigEndian: bound.sin_port))
    }

    /// Connects a POSIX TCP client socket to `127.0.0.1:port` with `TCP_NODELAY`.
    public static func connectLoopback(port: UInt16) throws(AlRuntimeError) -> Int32 {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { throw AlRuntimeError("socket() failed", errnoCode: errno) }

        var yes: Int32 = 1
        _ = setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: UInt32(0x7F00_0001).bigEndian)

        let res = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.connect(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard res == 0 else {
            let err = errno
            _ = Darwin.close(fd)
            throw AlRuntimeError("connect() failed", errnoCode: err)
        }
        return fd
    }

    /// Waits for `fd` to become readable using Darwin `kqueue(2)` with `timeoutMs` milliseconds.
    public static func waitReadable(fd: Int32, timeoutMs: Int) throws(AlRuntimeError) -> Bool {
        let kq = Darwin.kqueue()
        guard kq >= 0 else { throw AlRuntimeError("kqueue() failed", errnoCode: errno) }
        defer { _ = Darwin.close(kq) }

        var change = kevent(
            ident: UInt(fd),
            filter: Int16(EVFILT_READ),
            flags: UInt16(EV_ADD | EV_ONESHOT),
            fflags: 0,
            data: 0,
            udata: nil
        )
        var event = kevent()
        var ts = timespec(tv_sec: timeoutMs / 1000, tv_nsec: (timeoutMs % 1000) * 1_000_000)
        let ready = darwinKevent(kq, &change, 1, &event, 1, &ts)
        if ready < 0 { throw AlRuntimeError("kevent() failed", errnoCode: errno) }
        return ready > 0
    }

    public static func sendAll(fd: Int32, bytes: [UInt8]) throws(AlRuntimeError) {
        var sent = 0
        var sendErrno: Int32 = 0
        bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while sent < bytes.count {
                let n = Darwin.send(fd, base.advanced(by: sent), bytes.count - sent, 0)
                if n < 0 {
                    sendErrno = errno
                    return
                }
                sent += n
            }
        }
        if sendErrno != 0 {
            throw AlRuntimeError("send() failed", errnoCode: sendErrno)
        }
    }

    public static func recvBytes(fd: Int32, maxBytes: Int) throws(AlRuntimeError) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: maxBytes)
        let n = buf.withUnsafeMutableBytes { raw -> Int in
            guard let base = raw.baseAddress else { return -1 }
            return Darwin.recv(fd, base, raw.count, 0)
        }
        if n < 0 { throw AlRuntimeError("recv() failed", errnoCode: errno) }
        return Array(buf[0 ..< n])
    }

    public static func acceptConnection(listenerFD: Int32) throws(AlRuntimeError) -> Int32 {
        let peer = Darwin.accept(listenerFD, nil, nil)
        guard peer >= 0 else { throw AlRuntimeError("accept() failed", errnoCode: errno) }
        return peer
    }

    public static func closeFD(_ fd: Int32) {
        _ = Darwin.close(fd)
    }
}
