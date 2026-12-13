/// Linear POSIX/Darwin UDP socket (`UdpSocket`) with `SO_REUSEPORT` & `sendto`/`recvfrom` (`proven`).
///
/// Shares POSIX socket bindings & `sockaddr_in` helpers via `al.std.net.posix` (`PosixNet`).
proven mod al.std.net.udp

use al.std.core.ops
use al.std.net.posix

native fun sendto(_ fd: i32, _ buf: Span<u8>, _ len: usize, _ flags: i32, _ addr: Span<u8>, _ addrlen: u32) -> i64
native fun recvfrom(
    _ fd: i32,
    mut buf: Span<u8>,
    _ len: usize,
    _ flags: i32,
    mut addr: Span<u8>,
    mut addrlen: Span<u32>
) -> i64

/// Typed error domain for UDP socket operations.
pub enum UdpError {
    case socket_failed
    case bind_failed
    case send_failed
    case recv_failed
    case option_failed
}

/// UDP helper facade delegating to shared `PosixNet` (`proven`).
pub struct Udp {
    pub fun encode_loopback(mut addr: Span<u8>, port: u16)
    spec { effects no_alloc, no_recursion; requires addr.count >= 16 } {
        PosixNet.encode_loopback(mut addr, port: port)
    }

    pub fun decode_port(_ addr: Span<u8>) -> u16
    spec { effects no_alloc, no_recursion; requires addr.count >= 4 } {
        PosixNet.decode_port(addr)
    }
}

/// Linear POSIX UDP socket — guaranteed exact-once `release()` by `AlCheck`.
pub linear struct UdpSocket: Releasable {
    let fd: i32
    let local_port: u16

    pub fun raw_fd(self) -> i32 spec { ensures result == self.fd } { self.fd }
    pub fun port(self) -> u16 spec { ensures result == self.local_port } { self.local_port }

    /// Binds a linear UDP socket on `127.0.0.1:port` (`port == 0` picks an ephemeral port).
    /// Enables `SO_REUSEADDR` + `SO_REUSEPORT` when `reuse_port == true` (for thread-per-core QUIC reactors).
    pub fun bind_loopback(port: u16, reuse_port: bool) throws(UdpError) -> UdpSocket
    spec { effects no_alloc, no_recursion } {
        let fd: i32 = PosixNet.open_socket(domain: PosixNet.af_inet(), kind: PosixNet.sock_dgram(), proto: PosixNet.ipproto_udp())
        if fd < 0 { throw .socket_failed }
        let _r1: i32 = PosixNet.set_opt_u32(fd, level: PosixNet.sol_socket(), opt: PosixNet.so_reuseaddr(), val: 1)
        if reuse_port {
            let _r2: i32 = PosixNet.set_opt_u32(fd, level: PosixNet.sol_socket(), opt: PosixNet.so_reuseport(), val: 1)
        }
        if PosixNet.bind_loopback_fd(fd, port: port) != 0 {
            PosixNet.close_fd(fd); throw .bind_failed
        }
        UdpSocket(fd: fd, local_port: PosixNet.bound_port(fd))
    }

    /// Sends a single datagram `buf[0..n)` to `127.0.0.1:peer_port`.
    pub fun send_to_loopback(self, _ buf: Span<u8>, len n: usize, port peer_port: u16) throws(UdpError) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.count } {
        var dst: Span<u8> = StackBuf.alloc(16)
        PosixNet.encode_loopback(mut dst, port: peer_port)
        let sent: i64 = sendto(self.fd, buf, n, 0, dst, 16)
        if sent < 0 { throw .send_failed }
        sent
    }

    /// Sends a non-blocking datagram (`MSG_DONTWAIT`) to `127.0.0.1:peer_port`.
    pub fun send_to_loopback_nonblock(self, _ buf: Span<u8>, len n: usize, port peer_port: u16) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.count } {
        var dst: Span<u8> = StackBuf.alloc(16)
        PosixNet.encode_loopback(mut dst, port: peer_port)
        sendto(self.fd, buf, n, PosixNet.msg_dontwait(), dst, 16)
    }

    /// Receives a datagram into `buf[0..n)` and writes sender `sockaddr_in` into `peer_addr[0..16)`.
    pub fun recv_from(self, mut buf: Span<u8>, len n: usize, mut peer_addr: Span<u8>) throws(UdpError) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.count && peer_addr.count >= 16 } {
        var plen: Span<u32> = [16]
        let got: i64 = recvfrom(self.fd, mut buf, n, 0, mut peer_addr, mut plen)
        if got < 0 { throw .recv_failed }
        got
    }

    /// Consumes and closes the UDP socket descriptor.
    pub fun release(move self)
    spec { effects no_alloc, no_recursion } { PosixNet.close_fd(self.fd) }
}

test "UdpSocket loopback datagram round-trip with SO_REUSEPORT" {
    var ok: bool = false
    do {
        let server: UdpSocket = try UdpSocket.bind_loopback(port: 0, reuse_port: true)
        let client: UdpSocket = try UdpSocket.bind_loopback(port: 0, reuse_port: false)

        let tx: Span<u8> = "QUIC"
        let sent: i64 = try client.send_to_loopback(tx, len: 4, port: server.port())

        var rx = Span<u8>(capacity: 16)
        var peer = Span<u8>(capacity: 16)
        let got: i64 = try server.recv_from(mut rx, len: 16, mut peer)
        let peer_p: u16 = Udp.decode_port(peer)

        ok = sent == 4 && got == 4 && peer_p == client.port()
            && rx[0] == 81 && rx[1] == 85 && rx[2] == 73 && rx[3] == 67
    } catch _ {
        ok = false
    }
    ok
}
