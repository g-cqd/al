/// Linear POSIX/Darwin UDP socket (`UdpSocket`) with `SO_REUSEPORT`, non-blocking mode & `sendto`/`recvfrom` (`proven`).
proven mod al.std.net.udp

/// Direct POSIX / Darwin `libSystem` UDP syscalls (zero C wrapper).
native fun socket(_ domain: i32, _ kind: i32, _ proto: i32) -> i32
native fun setsockopt(_ fd: i32, _ level: i32, _ opt: i32, _ val: Span<u32>, _ len: u32) -> i32
native fun fcntl(_ fd: i32, _ cmd: i32, _ arg: i32) -> i32
native fun bind(_ fd: i32, _ addr: Span<u8>, _ len: u32) -> i32
native fun getsockname(_ fd: i32, mut addr: Span<u8>, mut len: Span<u32>) -> i32
native fun sendto(_ fd: i32, _ buf: Span<u8>, _ len: usize, _ flags: i32, _ addr: Span<u8>, _ addrlen: u32) -> i64
native fun recvfrom(
    _ fd: i32,
    mut buf: Span<u8>,
    _ len: usize,
    _ flags: i32,
    mut addr: Span<u8>,
    mut addrlen: Span<u32>
) -> i64
native fun close(_ fd: i32) -> i32

/// Typed error domain for UDP socket operations.
pub enum UdpError {
    case socket_failed
    case bind_failed
    case send_failed
    case recv_failed
    case option_failed
}

/// IPv4 sockaddr & POSIX UDP constants (`proven`).
pub struct Udp {
    pub fun af_inet() -> i32 spec { ensures result == 2 } { 2 }
    pub fun sock_dgram() -> i32 spec { ensures result == 2 } { 2 }
    pub fun ipproto_udp() -> i32 spec { ensures result == 17 } { 17 }
    pub fun sol_socket() -> i32 spec { ensures result == 0xFFFF } { 0xFFFF }
    pub fun so_reuseaddr() -> i32 spec { ensures result == 0x0004 } { 0x0004 }
    pub fun so_reuseport() -> i32 spec { ensures result == 0x0200 } { 0x0200 }
    pub fun f_getfl() -> i32 spec { ensures result == 3 } { 3 }
    pub fun f_setfl() -> i32 spec { ensures result == 4 } { 4 }
    pub fun o_nonblock() -> i32 spec { ensures result == 0x0004 } { 0x0004 }

    /// Encodes a Darwin `sockaddr_in` for `127.0.0.1:port` (16 bytes).
    pub fun encode_loopback(mut addr: Span<u8>, port: u16)
    spec {
        effects no_alloc, no_recursion
        requires addr.len >= 16
        ensures  addr[0] == 16 && addr[1] == 2 && addr[4] == 127 && addr[7] == 1
    } {
        for i in 0..16 { addr[i] = 0 }
        addr[0] = 16
        addr[1] = 2
        addr[2] = ((port >> 8) & 0xFF) as u8
        addr[3] = (port & 0xFF) as u8
        addr[4] = 127
        addr[7] = 1
    }

    /// Decodes big-endian UDP port from `sockaddr_in`.
    pub fun decode_port(_ addr: Span<u8>) -> u16
    spec {
        effects no_alloc, no_recursion
        requires addr.len >= 4
    } {
        (((addr[2] as u16) << 8) | (addr[3] as u16))
    }
}

/// Linear POSIX UDP socket — guaranteed exact-once `release()` by `AlCheck`.
pub linear struct UdpSocket {
    let fd: i32
    let local_port: u16

    pub fun raw_fd(self) -> i32 spec { ensures result == self.fd } { self.fd }
    pub fun port(self) -> u16 spec { ensures result == self.local_port } { self.local_port }

    /// Binds a linear UDP socket on `127.0.0.1:port` (`port == 0` picks an ephemeral port).
    /// Enables `SO_REUSEADDR` + `SO_REUSEPORT` when `reuse_port == true` (for thread-per-core QUIC reactors).
    pub fun bind_loopback(port: u16, reuse_port: bool) throws(UdpError) -> UdpSocket
    spec { effects no_alloc, no_recursion } {
        let fd: i32 = socket(Udp.af_inet(), Udp.sock_dgram(), Udp.ipproto_udp())
        if fd < 0 { throw UdpError.socket_failed }
        var yes: Span<u32> = StackBuf.alloc_u32(1)
        yes[0] = 1
        let _r1: i32 = setsockopt(fd, Udp.sol_socket(), Udp.so_reuseaddr(), yes, 4)
        if reuse_port {
            let _r2: i32 = setsockopt(fd, Udp.sol_socket(), Udp.so_reuseport(), yes, 4)
        }
        var addr: Span<u8> = StackBuf.alloc(16)
        Udp.encode_loopback(mut addr, port: port)
        if bind(fd, addr, 16) != 0 {
            let _c: i32 = close(fd)
            throw UdpError.bind_failed
        }
        var bound: Span<u8> = StackBuf.alloc(16)
        var blen: Span<u32> = StackBuf.alloc_u32(1)
        blen[0] = 16
        let _g: i32 = getsockname(fd, mut bound, mut blen)
        UdpSocket(fd: fd, local_port: Udp.decode_port(bound))
    }

    /// Switches this UDP socket into `O_NONBLOCK` mode for event-loop reactors.
    pub fun set_nonblocking(self) throws(UdpError)
    spec { effects no_alloc, no_recursion } {
        let flags: i32 = fcntl(self.fd, Udp.f_getfl(), 0)
        if flags < 0 { throw UdpError.option_failed }
        if fcntl(self.fd, Udp.f_setfl(), flags | Udp.o_nonblock()) != 0 {
            throw UdpError.option_failed
        }
    }

    /// Sends a single datagram `buf[0..n)` to `127.0.0.1:peer_port`.
    pub fun send_to_loopback(self, _ buf: Span<u8>, len n: usize, port peer_port: u16) throws(UdpError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.len
    } {
        var dst: Span<u8> = StackBuf.alloc(16)
        Udp.encode_loopback(mut dst, port: peer_port)
        let sent: i64 = sendto(self.fd, buf, n, 0, dst, 16)
        if sent < 0 { throw UdpError.send_failed }
        sent
    }

    /// Receives a datagram into `buf[0..n)` and writes sender `sockaddr_in` into `peer_addr[0..16)`.
    pub fun recv_from(self, mut buf: Span<u8>, len n: usize, mut peer_addr: Span<u8>) throws(UdpError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.len && peer_addr.len >= 16
    } {
        var plen: Span<u32> = StackBuf.alloc_u32(1)
        plen[0] = 16
        let got: i64 = recvfrom(self.fd, mut buf, n, 0, mut peer_addr, mut plen)
        if got < 0 { throw UdpError.recv_failed }
        got
    }

    /// Consumes and closes the UDP socket descriptor.
    pub fun release(move self)
    spec { effects no_alloc, no_recursion } {
        let _c: i32 = close(self.fd)
    }
}

test "UdpSocket loopback datagram round-trip with SO_REUSEPORT" {
    var ok: bool = false
    do {
        let server: UdpSocket = try UdpSocket.bind_loopback(port: 0, reuse_port: true)
        defer { server.release() }
        let client: UdpSocket = try UdpSocket.bind_loopback(port: 0, reuse_port: false)
        defer { client.release() }

        var tx: Span<u8> = StackBuf.alloc(4)
        tx[0] = 81; tx[1] = 85; tx[2] = 73; tx[3] = 67 // "QUIC"
        let sent: i64 = try client.send_to_loopback(tx, len: 4, port: server.port())

        var rx: Span<u8> = StackBuf.alloc(16)
        var peer: Span<u8> = StackBuf.alloc(16)
        let got: i64 = try server.recv_from(mut rx, len: 16, mut peer)
        let peer_p: u16 = Udp.decode_port(peer)

        ok = sent == 4 && got == 4 && peer_p == client.port()
            && rx[0] == 81 && rx[1] == 85 && rx[2] == 73 && rx[3] == 67
    } catch _ {
        ok = false
    }
    ok
}
