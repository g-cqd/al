/// Shared `proven` POSIX / Darwin BSD socket syscall bindings, constants & `sockaddr_in` codecs.
///
/// Single source of truth imported by `al.std.net.{reactor,tcp,udp}` — eliminates duplicated
/// `native fun` declarations, socket constants, and loopback address helpers across `stdlib/net/`.
proven mod al.std.net.posix

native fun socket(_ domain: i32, _ kind: i32, _ proto: i32) -> i32
native fun setsockopt(_ fd: i32, _ level: i32, _ opt: i32, _ val: Span<u32>, _ len: u32) -> i32
native fun bind(_ fd: i32, _ addr: Span<u8>, _ len: u32) -> i32
native fun listen(_ fd: i32, _ backlog: i32) -> i32
native fun getsockname(_ fd: i32, mut addr: Span<u8>, mut len: Span<u32>) -> i32
native fun accept(_ fd: i32, mut addr: Span<u8>, mut len: Span<u32>) -> i32
native fun connect(_ fd: i32, _ addr: Span<u8>, _ len: u32) -> i32
native fun send(_ fd: i32, _ buf: Span<u8>, _ len: usize, _ flags: i32) -> i64
native fun recv(_ fd: i32, mut buf: Span<u8>, _ len: usize, _ flags: i32) -> i64
native fun shutdown(_ fd: i32, _ how: i32) -> i32
native fun close(_ fd: i32) -> i32

/// Shared POSIX/Darwin socket constants, `sockaddr_in` helpers, and zero-allocation syscall wrappers (`proven`).
pub struct PosixNet {
    pub fun af_inet() -> i32 spec { ensures result == 2 } { 2 }
    pub fun af_inet6() -> i32 spec { ensures result == 30 } { 30 }
    pub fun sock_stream() -> i32 spec { ensures result == 1 } { 1 }
    pub fun sock_dgram() -> i32 spec { ensures result == 2 } { 2 }
    pub fun ipproto_tcp() -> i32 spec { ensures result == 6 } { 6 }
    pub fun ipproto_udp() -> i32 spec { ensures result == 17 } { 17 }
    pub fun sol_socket() -> i32 spec { ensures result == 0xFFFF } { 0xFFFF }
    pub fun so_reuseaddr() -> i32 spec { ensures result == 0x0004 } { 0x0004 }
    pub fun so_reuseport() -> i32 spec { ensures result == 0x0200 } { 0x0200 }
    pub fun so_nosigpipe() -> i32 spec { ensures result == 0x1022 } { 0x1022 }
    pub fun tcp_nodelay() -> i32 spec { ensures result == 0x0001 } { 0x0001 }
    pub fun msg_dontwait() -> i32 spec { ensures result == 0x0080 } { 0x0080 }

    /// Encodes a 16-byte Darwin `struct sockaddr_in` for `127.0.0.1:port` (big-endian port).
    pub fun encode_loopback(mut addr: Span<u8>, port: u16)
    spec {
        effects no_alloc, no_recursion
        requires addr.count >= 16
        ensures  addr[0] == 16 && addr[1] == 2 && addr[4] == 127 && addr[7] == 1
    } {
        for i in 0..16 { addr[i] = 0 }
        addr[0] = 16; addr[1] = 2
        addr[2] = ((port >> 8) & 0xFF) as u8
        addr[3] = (port & 0xFF) as u8
        addr[4] = 127; addr[7] = 1
    }

    /// Decodes the host-order TCP/UDP port from a `sockaddr_in` buffer.
    pub fun decode_port(_ addr: Span<u8>) -> u16
    spec { effects no_alloc, no_recursion; requires addr.count >= 4 } {
        ((addr[2] as u16) << 8) | (addr[3] as u16)
    }

    /// Queries the OS-assigned local port of a bound socket FD via `getsockname(2)`.
    pub fun bound_port(_ fd: i32) -> u16
    spec { effects no_alloc, no_recursion } {
        var bound: Span<u8> = StackBuf.alloc(16)
        var blen: Span<u32> = [16]
        let _g: i32 = getsockname(fd, mut bound, mut blen)
        PosixNet.decode_port(bound)
    }

    /// Opens a raw socket FD (`socket(2)`).
    pub fun open_socket(domain: i32, kind: i32, proto: i32) -> i32
    spec { effects no_alloc, no_recursion } { socket(domain, kind, proto) }

    /// Sets an integer socket option (`setsockopt(2)`).
    pub fun set_opt_u32(_ fd: i32, level: i32, opt: i32, val: u32) -> i32
    spec { effects no_alloc, no_recursion } {
        let v: Span<u32> = [val]
        setsockopt(fd, level, opt, v, 4)
    }

    /// Applies `TCP_NODELAY` + `SO_NOSIGPIPE` to an accepted or connected TCP socket.
    pub fun tune_tcp_fd(_ fd: i32)
    spec { effects no_alloc, no_recursion } {
        if fd < 0 { return }
        let _nd: i32 = PosixNet.set_opt_u32(fd, level: PosixNet.ipproto_tcp(), opt: PosixNet.tcp_nodelay(), val: 1)
        let _np: i32 = PosixNet.set_opt_u32(fd, level: PosixNet.sol_socket(), opt: PosixNet.so_nosigpipe(), val: 1)
    }

    /// Binds `fd` to `127.0.0.1:port`. Returns `0` on success.
    pub fun bind_loopback_fd(_ fd: i32, port: u16) -> i32
    spec { effects no_alloc, no_recursion } {
        var addr: Span<u8> = StackBuf.alloc(16)
        PosixNet.encode_loopback(mut addr, port: port)
        bind(fd, addr, 16)
    }

    /// Connects `fd` to `127.0.0.1:port`. Returns `0` on success.
    pub fun connect_loopback_fd(_ fd: i32, port: u16) -> i32
    spec { effects no_alloc, no_recursion } {
        var addr: Span<u8> = StackBuf.alloc(16)
        PosixNet.encode_loopback(mut addr, port: port)
        connect(fd, addr, 16)
    }

    /// Calls `listen(2)` on `fd` with backlog clamped to `[1, 4096]`.
    pub fun listen_fd(_ fd: i32, backlog: i32) -> i32
    spec { effects no_alloc, no_recursion } {
        let bl: i32 = backlog < 1 ? 1 : (backlog > 4096 ? 4096 : backlog)
        listen(fd, bl)
    }

    /// Accepts one peer on `lfd` and writes peer `sockaddr_in` into `peer_addr[0..16)`.
    pub fun accept_peer(_ lfd: i32, mut peer_addr: Span<u8>) -> i32
    spec { effects no_alloc, no_recursion; requires peer_addr.count >= 16 } {
        var plen: Span<u32> = [16]
        accept(lfd, mut peer_addr, mut plen)
    }

    /// Sends `buf[0..n)` over `fd` (blocking).
    pub fun send_span(_ fd: i32, _ buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.count } { send(fd, buf, n, 0) }

    /// Sends `buf[0..n)` over `fd` without blocking (`MSG_DONTWAIT`).
    pub fun send_nonblock(_ fd: i32, _ buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.count } { send(fd, buf, n, PosixNet.msg_dontwait()) }

    /// Receives up to `n` bytes into `buf[0..n)` from `fd` (blocking).
    pub fun recv_span(_ fd: i32, mut buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.count } { recv(fd, mut buf, n, 0) }

    /// Receives up to `n` bytes into `buf[0..n)` from `fd` without blocking (`MSG_DONTWAIT`).
    pub fun recv_nonblock(_ fd: i32, mut buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.count } { recv(fd, mut buf, n, PosixNet.msg_dontwait()) }

    /// Half-closes the write side (`SHUT_WR = 1`) for RFC 9112 §9.6 graceful tear-down.
    pub fun shutdown_write(_ fd: i32)
    spec { effects no_alloc, no_recursion } { if fd >= 0 { let _s: i32 = shutdown(fd, 1) } }

    /// Closes a raw socket FD safely.
    pub fun close_fd(_ fd: i32)
    spec { effects no_alloc, no_recursion } { if fd >= 0 { let _c: i32 = close(fd) } }
}

test "PosixNet loopback sockaddr encode/decode round-trip" {
    var addr = Span<u8>(capacity: 16)
    PosixNet.encode_loopback(mut addr, port: 8080)
    PosixNet.decode_port(addr) == 8080 && addr[4] == 127 && addr[7] == 1
}
