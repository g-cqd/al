/// Shared `proven` POSIX / Darwin BSD socket syscall bindings, constants & `sockaddr_in` codecs.
///
/// ```al
/// var addr = Span<u8>(stack: 16)
/// POSIXNet.encodeLoopback(&addr, port: 8080)
/// expect(POSIXNet.decodePort(addr) == 8080 && addr[4] == 127 && addr[7] == 1)
/// ```
proven mod al.std.net.posix

target(posix)
native fun socket(_ domain: i32, _ kind: i32, _ protocolNumber: i32) -> i32
target(posix)
native fun setsockopt(_ fileDescriptor: i32, _ level: i32, _ option: i32, _ value: Span<u32>, _ length: u32) -> i32
target(posix)
native fun bind(_ fileDescriptor: i32, _ address: Span<u8>, _ length: u32) -> i32
target(posix)
native fun listen(_ fileDescriptor: i32, _ backlog: i32) -> i32
target(posix)
native fun getsockname(_ fileDescriptor: i32, address: inout Span<u8>, length: inout Span<u32>) -> i32
target(posix)
native fun accept(_ fileDescriptor: i32, address: inout Span<u8>, length: inout Span<u32>) -> i32
target(posix)
native fun connect(_ fileDescriptor: i32, _ address: Span<u8>, _ length: u32) -> i32
target(posix)
native fun send(_ fileDescriptor: i32, _ buffer: Span<u8>, _ length: usize, _ flags: i32) -> i64
target(posix)
native fun recv(_ fileDescriptor: i32, buffer: inout Span<u8>, _ length: usize, _ flags: i32) -> i64
target(posix)
native fun poll(_ descriptors: inout Span<u8>, _ descriptorCount: u32, _ timeoutMilliseconds: i32) -> i32
target(posix)
native fun shutdown(_ fileDescriptor: i32, _ how: i32) -> i32
target(posix)
native fun close(_ fileDescriptor: i32) -> i32

/// Shared POSIX/Darwin socket constants, `sockaddr_in` helpers, and zero-allocation syscall wrappers (`proven`).
pub struct POSIXNet: Sendable {
    /// IPv4 Internet address family (`AF_INET = 2`).
    pub static let afInet: i32 = 2
    /// IPv6 Internet address family (`AF_INET6 = 10` on Linux, `30` on Darwin).
    pub static let afInet6: i32 = Target.os == .linux ? 10 : 30
    /// Sequenced, reliable byte-stream socket type (`SOCK_STREAM = 1`).
    pub static let sockStream: i32 = 1
    /// Connectionless datagram socket type (`SOCK_DGRAM = 2`).
    pub static let sockDatagram: i32 = 2
    /// TCP transport protocol number (`IPPROTO_TCP = 6`).
    pub static let ipProtoTCP: i32 = 6
    /// UDP transport protocol number (`IPPROTO_UDP = 17`).
    pub static let ipProtoUDP: i32 = 17
    /// Socket-level `setsockopt` option namespace (`SOL_SOCKET = 1` on Linux, `0xFFFF` on Darwin).
    pub static let solSocket: i32 = Target.os == .linux ? 1 : 0xFFFF
    /// Allow local address reuse (`SO_REUSEADDR = 2` on Linux, `0x0004` on Darwin).
    pub static let soReuseAddress: i32 = Target.os == .linux ? 2 : 0x0004
    /// Allow multiple sockets to bind the same port (`SO_REUSEPORT = 15` on Linux, `0x0200` on Darwin).
    pub static let soReusePort: i32 = Target.os == .linux ? 15 : 0x0200
    /// Suppress `SIGPIPE` on broken peers (`SO_NOSIGPIPE = 0x1022` on Darwin).
    pub static let soNoSIGPIPE: i32 = 0x1022
    /// Disable Nagle's algorithm (`TCP_NODELAY = 0x0001`).
    pub static let tcpNoDelay: i32 = 0x0001
    /// Non-blocking single-call I/O flag (`MSG_DONTWAIT = 0x0040` on Linux, `0x0080` on Darwin).
    pub static let messageDontWait: i32 = Target.os == .linux ? 0x0040 : 0x0080

    /// Encodes a 16-byte OS `struct sockaddr_in` for an arbitrary IPv4 address `(a, b, c, d):port`.
    pub static fun encodeIPv4(address: inout Span<u8>, a: u8, b: u8, c: u8, d: u8, port: u16)
    spec {
        effects no_alloc, no_recursion
        requires address.count >= 16
        ensures address[4] == a && address[5] == b && address[6] == c && address[7] == d
    } {
        for index in 0..16 {
            address[index] = 0
        }
        if Target.os == .linux {
            address[0] = 2
            address[1] = 0
        } else {
            address[0] = 16
            address[1] = 2
        }
        address[2] = ((port >> 8) & 0xFF) as u8
        address[3] = (port & 0xFF) as u8
        address[4] = a
        address[5] = b
        address[6] = c
        address[7] = d
    }

    /// Encodes a 28-byte OS `struct sockaddr_in6` for an arbitrary IPv6 address `(hi, lo)` (big-endian) & `port`.
    pub static fun encodeIPv6(address: inout Span<u8>, hi: u64, lo: u64, port: u16)
    spec {
        effects no_alloc, no_recursion
        requires address.count >= 28
    } {
        for index in 0..28 {
            address[index] = 0
        }
        if Target.os == .linux {
            address[0] = 10
            address[1] = 0
        } else {
            address[0] = 28
            address[1] = 30
        }
        address[2] = ((port >> 8) & 0xFF) as u8
        address[3] = (port & 0xFF) as u8
        for i in 0..8 {
            let shift: u64 = (7 -% (i as u64)) *% 8
            address[8 +% i] = ((hi >> shift) & 0xFF) as u8
            address[16 +% i] = ((lo >> shift) & 0xFF) as u8
        }
    }

    /// Encodes a 16-byte OS `struct sockaddr_in` for `127.0.0.1:port` (big-endian port).
    pub static fun encodeLoopback(address: inout Span<u8>, port: u16)
    spec {
        effects no_alloc, no_recursion
        requires address.count >= 16
        ensures address[4] == 127 && address[7] == 1
    } {
        POSIXNet.encodeIPv4(&address, a: 127, b: 0, c: 0, d: 1, port: port)
    }

    /// Decodes the host-order TCP/UDP port from a `sockaddr_in` buffer.
    pub static fun decodePort(_ address: Span<u8>) -> u16
    spec {
        effects no_alloc, no_recursion
        requires address.count >= 4
    } {
        ((address[2] as u16) << 8) | (address[3] as u16)
    }

    /// Queries the OS-assigned local port of a bound IPv4/IPv6 socket via `getsockname(2)` (`0` on error).
    pub static fun boundPort(_ fileDescriptor: i32) -> u16
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return 0 }
        var bound = Span<u8>(stack: 28)
        var boundLength: Span<u32> = [28]
        let rc: i32 = switch Target.os {
            case .macOS, .iOS, .linux { getsockname(fileDescriptor, &bound, &boundLength) }
        }
        guard rc == 0 else { return 0 }
        POSIXNet.decodePort(bound)
    }

    /// Opens a raw socket file descriptor (`socket(2)`).
    pub static fun openSocket(domain: i32, kind: i32, protocolNumber: i32) -> i32
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .macOS, .iOS, .linux { socket(domain, kind, protocolNumber) }
        }
    }

    /// Sets an integer socket option (`setsockopt(2)`).
    pub static fun setOptionU32(_ fileDescriptor: i32, level: i32, option: i32, value: u32) -> i32
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        let optionValue: Span<u32> = [value]
        switch Target.os {
            case .macOS, .iOS, .linux { setsockopt(fileDescriptor, level, option, optionValue, 4) }
        }
    }

    /// Applies `TCP_NODELAY` (and `SO_NOSIGPIPE` on Darwin) to an accepted or connected TCP socket.
    pub static fun tuneTCPFileDescriptor(_ fileDescriptor: i32)
    spec { effects io.net, no_alloc, no_recursion } {
        if fileDescriptor < 0 {
            return
        }
        let _noDelay: i32 = POSIXNet.setOptionU32(fileDescriptor, level: POSIXNet.ipProtoTCP, option: POSIXNet.tcpNoDelay, value: 1)
        if Target.os != .linux {
            let _noSIGPIPE: i32 = POSIXNet.setOptionU32(fileDescriptor, level: POSIXNet.solSocket, option: POSIXNet.soNoSIGPIPE, value: 1)
        }
    }

    /// Binds `fileDescriptor` to `127.0.0.1:port`. Returns `0` on success.
    pub static fun bindLoopbackFileDescriptor(_ fileDescriptor: i32, port: u16) -> i32
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        var address = Span<u8>(stack: 16)
        POSIXNet.encodeLoopback(&address, port: port)
        switch Target.os {
            case .macOS, .iOS, .linux { bind(fileDescriptor, address, 16) }
        }
    }

    /// Connects `fileDescriptor` to an encoded `sockaddr_in` / `sockaddr_in6` buffer. Returns `0` on success.
    pub static fun connectAddress(_ fileDescriptor: i32, _ address: Span<u8>, length: u32) -> i32
    spec {
        effects io.net, no_alloc, no_recursion
        requires (length as usize) <= address.count
    } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .macOS, .iOS, .linux { connect(fileDescriptor, address, length) }
        }
    }

    private static fun rawPoll(_ pfd: inout Span<u8>, timeoutMs: i32) -> i32
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os {
            case .macOS, .iOS, .linux { poll(&pfd, 1, timeoutMs) }
        }
    }

    /// Waits up to `timeoutMs` milliseconds (`>= 0`, or `-1` for blocking wait) for `fileDescriptor` to become readable.
    /// Returns `1` if readable (`POLLIN`/`POLLHUP`), `0` on timeout, `-1` on invalid timeout, `POLLERR`/`POLLNVAL`, or error.
    pub static fun waitReadable(_ fileDescriptor: i32, timeoutMs: i32) -> i32
    spec { effects io.net, no_alloc, no_recursion } {
        guard fileDescriptor >= 0 && timeoutMs >= -1 else { return -1 }
        var pfd = Span<u8>(stack: 8)
        let fdU = fileDescriptor as u32
        pfd[0] = (fdU & 0xFF) as u8
        pfd[1] = ((fdU >> 8) & 0xFF) as u8
        pfd[2] = ((fdU >> 16) & 0xFF) as u8
        pfd[3] = ((fdU >> 24) & 0xFF) as u8
        pfd[4] = 1
        pfd[5] = 0
        pfd[6] = 0
        pfd[7] = 0
        let rc: i32 = POSIXNet.rawPoll(&pfd, timeoutMs: timeoutMs)
        if rc <= 0 {
            return rc
        }
        let revents: u32 = (pfd[6] as u32) | ((pfd[7] as u32) << 8)
        if (revents & 0x28) != 0 {
            return -1
        }
        (revents & 0x11) != 0 ? 1 : 0
    }

    /// Connects `fileDescriptor` to `127.0.0.1:port`. Returns `0` on success.
    pub static fun connectLoopbackFileDescriptor(_ fileDescriptor: i32, port: u16) -> i32
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        var address = Span<u8>(stack: 16)
        POSIXNet.encodeLoopback(&address, port: port)
        switch Target.os {
            case .macOS, .iOS, .linux { connect(fileDescriptor, address, 16) }
        }
    }

    /// Calls `listen(2)` on `fileDescriptor` with backlog clamped to `[1, 4096]`.
    pub static fun listenFileDescriptor(_ fileDescriptor: i32, backlog: i32) -> i32
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        let clampedBacklog: i32 = backlog < 1 ? 1 : (backlog > 4096 ? 4096 : backlog)
        switch Target.os {
            case .macOS, .iOS, .linux { listen(fileDescriptor, clampedBacklog) }
        }
    }

    /// Accepts one peer on `listenFileDescriptor` and writes peer `sockaddr_in` into `peerAddress[0..16)`.
    pub static fun acceptPeer(_ listenFileDescriptor: i32, peerAddress: inout Span<u8>) -> i32
    spec {
        effects io.net, no_alloc, no_recursion
        requires peerAddress.count >= 16
    } {
        if Target.arch == .wasm32 || peerAddress.count < 16 {
            return -1
        }
        var peerLength: Span<u32> = [16]
        switch Target.os {
            case .macOS, .iOS, .linux { accept(listenFileDescriptor, &peerAddress, &peerLength) }
        }
    }

    /// Sends `buffer[0..length)` over `fileDescriptor` (blocking).
    pub static fun sendSpan(_ fileDescriptor: i32, _ buffer: Span<u8>, length: usize) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } {
        if Target.arch == .wasm32 || length > buffer.count {
            return -1
        }
        switch Target.os {
            case .macOS, .iOS, .linux { send(fileDescriptor, buffer, length, 0) }
        }
    }

    /// Sends `buffer[0..length)` over `fileDescriptor` without blocking (`MSG_DONTWAIT`).
    pub static fun sendNonblocking(_ fileDescriptor: i32, _ buffer: Span<u8>, length: usize) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } {
        if Target.arch == .wasm32 || length > buffer.count {
            return -1
        }
        switch Target.os {
            case .macOS, .iOS, .linux { send(fileDescriptor, buffer, length, POSIXNet.messageDontWait) }
        }
    }

    /// Receives up to `length` bytes into `buffer[0..length)` from `fileDescriptor` (blocking).
    pub static fun receiveSpan(_ fileDescriptor: i32, buffer: inout Span<u8>, length: usize) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } {
        if Target.arch == .wasm32 || length > buffer.count {
            return -1
        }
        switch Target.os {
            case .macOS, .iOS, .linux { recv(fileDescriptor, &buffer, length, 0) }
        }
    }

    /// Receives up to `length` bytes into `buffer[0..length)` from `fileDescriptor` without blocking (`MSG_DONTWAIT`).
    pub static fun receiveNonblocking(_ fileDescriptor: i32, buffer: inout Span<u8>, length: usize) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } {
        if Target.arch == .wasm32 || length > buffer.count {
            return -1
        }
        switch Target.os {
            case .macOS, .iOS, .linux { recv(fileDescriptor, &buffer, length, POSIXNet.messageDontWait) }
        }
    }

    /// Half-closes the write side (`SHUT_WR = 1`) for RFC 9112 §9.6 graceful tear-down.
    pub static fun shutdownWrite(_ fileDescriptor: i32)
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 || fileDescriptor < 0 {
            return
        }
        let _status: i32 = switch Target.os {
            case .macOS, .iOS, .linux { shutdown(fileDescriptor, 1) }
        }
    }

    /// Closes a raw socket file descriptor safely.
    pub static fun closeFileDescriptor(_ fileDescriptor: i32)
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 || fileDescriptor < 0 {
            return
        }
        let _status: i32 = switch Target.os {
            case .macOS, .iOS, .linux { close(fileDescriptor) }
        }
    }
}

test "POSIXNet loopback sockaddr encode/decode and waitReadable fail-closed checks" {
    var address = Span<u8>(stack: 16)
    POSIXNet.encodeLoopback(&address, port: 8080)
    expect(POSIXNet.decodePort(address) == 8080)
    expect(address[4] == 127)
    expect(address[7] == 1)
    expect(POSIXNet.waitReadable(9999, timeoutMs: 10) == -1)
    expect(POSIXNet.waitReadable(0, timeoutMs: -5) == -1)
}
