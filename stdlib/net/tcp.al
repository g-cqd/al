/// Pure-`al` POSIX BSD TCP sockets (`TcpListener`, `TcpStream`) with `poll(2)` readiness, typed `throws(NetError)`, and `FakeTransport`.
///
/// Shares POSIX socket bindings, constants & `sockaddr_in` helpers via `al.std.net.posix` (`PosixNet`).
mod al.std.net.tcp

use al.std.core.ops
use al.std.net.posix

native fun write(_ fd: i32, _ buf: Str, _ len: usize) -> i64
native fun poll(mut fds: Span<u8>, _ nfds: u32, _ timeout_ms: i32) -> i32
native fun getpid() -> i32

/// Typed error domain for POSIX TCP socket and listener operations.
pub enum NetError {
    case socket_failed
    case bind_failed
    case listen_failed
    case connect_failed
    case kqueue_failed
    case accept_failed
    case send_failed
    case recv_failed
}

/// Protocol seam separating real OS sockets ([[Tcp]]) from deterministic in-memory
/// fault-injectable network test doubles ([[FakeTransport]]).
pub protocol SocketTransport {
    fun is_fake() -> bool
    fun clamp_backlog(_ requested: i32) -> i32
    spec { ensures result >= 1 && result <= 4096 }
}

/// Linear POSIX TCP connection stream — automatically released on every exit path via `Releasable`.
pub linear struct TcpStream: Releasable {
    let fd: i32
    let peer_port: u16

    pub fun raw_fd(self) -> i32 spec { ensures result == self.fd } { self.fd }
    pub fun port(self) -> u16 spec { ensures result == self.peer_port } { self.peer_port }

    /// Connects a new linear [[TcpStream]] to `127.0.0.1:port`.
    pub fun connect_loopback(port: u16) throws(NetError) -> TcpStream {
        let fd: i32 = PosixNet.open_socket(domain: PosixNet.af_inet(), kind: PosixNet.sock_stream(), proto: PosixNet.ipproto_tcp())
        if fd < 0 { throw .socket_failed }
        if PosixNet.connect_loopback_fd(fd, port: port) != 0 {
            PosixNet.close_fd(fd); throw .connect_failed
        }
        TcpStream(fd: fd, peer_port: port)
    }

    /// Waits via portable POSIX `poll(2)` for incoming data on this stream (1-second timeout).
    pub fun wait_readable(self) throws(NetError) -> bool {
        try Tcp.wait_readable_fd(self.fd)
    }

    /// Sends `len` bytes from `data` over this TCP stream.
    pub fun send_str(self, _ data: Str, len: usize) throws(NetError) -> i64 {
        let n: i64 = write(self.fd, data, len)
        if n != (len as i64) { throw .send_failed }
        n
    }

    /// Sends `len` bytes from a byte `Span<u8>` over this TCP stream.
    pub fun send_bytes(self, _ data: Span<u8>, len: usize) throws(NetError) -> i64
    spec { requires len <= data.len } {
        let n: i64 = PosixNet.send_span(self.fd, data, len: len)
        if n != (len as i64) { throw .send_failed }
        n
    }

    /// Receives up to `len` bytes into `buf`.
    pub fun recv_into(self, mut buf: Span<u8>, len: usize) throws(NetError) -> i64
    spec { requires len <= buf.len } {
        let n: i64 = PosixNet.recv_span(self.fd, mut buf, len: len)
        if n < 0 { throw .recv_failed }
        n
    }

    /// Consumes this linear [[TcpStream]] and closes the underlying POSIX socket descriptor.
    pub fun release(move self) { PosixNet.close_fd(self.fd) }
}

/// Linear POSIX TCP listening socket bound to a local IPv4 address and port.
pub linear struct TcpListener: Releasable {
    let fd: i32
    let local_port: u16

    pub fun raw_fd(self) -> i32 spec { ensures result == self.fd } { self.fd }
    pub fun port(self) -> u16 spec { ensures result == self.local_port } { self.local_port }

    /// Binds and listens on `127.0.0.1:port` (`port == 0` assigns an ephemeral OS port).
    pub fun bind_loopback(port: u16, backlog: i32) throws(NetError) -> TcpListener {
        let fd: i32 = PosixNet.open_socket(domain: PosixNet.af_inet(), kind: PosixNet.sock_stream(), proto: PosixNet.ipproto_tcp())
        if fd < 0 { throw .socket_failed }
        let _s: i32 = PosixNet.set_opt_u32(fd, level: PosixNet.sol_socket(), opt: PosixNet.so_reuseaddr(), val: 1)
        if PosixNet.bind_loopback_fd(fd, port: port) != 0 {
            PosixNet.close_fd(fd); throw .bind_failed
        }
        if PosixNet.listen_fd(fd, backlog: Tcp.clamp_backlog(backlog)) != 0 {
            PosixNet.close_fd(fd); throw .listen_failed
        }
        TcpListener(fd: fd, local_port: PosixNet.bound_port(fd))
    }

    /// Waits for an incoming connection and accepts a linear [[TcpStream]].
    pub fun accept_stream(self) throws(NetError) -> TcpStream {
        let ready: bool = try Tcp.wait_readable_fd(self.fd)
        if !ready { throw .accept_failed }
        var peer_addr: Span<u8> = StackBuf.alloc(16)
        let sfd: i32 = PosixNet.accept_peer(self.fd, mut peer_addr)
        if sfd < 0 { throw .accept_failed }
        TcpStream(fd: sfd, peer_port: PosixNet.decode_port(peer_addr))
    }

    /// Consumes this linear [[TcpListener]] and closes the listening descriptor.
    pub fun release(move self) { PosixNet.close_fd(self.fd) }
}

/// Live POSIX BSD TCP transport constants and helpers delegating to `PosixNet`.
pub struct Tcp: SocketTransport {
    pub fun is_fake() -> bool spec { ensures result == false } { false }
    pub fun af_inet() -> i32 spec { ensures result == 2 } { PosixNet.af_inet() }
    pub fun af_inet6() -> i32 spec { ensures result == 30 } { PosixNet.af_inet6() }
    pub fun sock_stream() -> i32 spec { ensures result == 1 } { PosixNet.sock_stream() }
    pub fun sock_dgram() -> i32 spec { ensures result == 2 } { PosixNet.sock_dgram() }
    pub fun sol_socket() -> i32 spec { ensures result == 0xFFFF } { PosixNet.sol_socket() }
    pub fun so_reuseaddr() -> i32 spec { ensures result == 0x0004 } { PosixNet.so_reuseaddr() }
    pub fun ipproto_tcp() -> i32 spec { ensures result == 6 } { PosixNet.ipproto_tcp() }
    pub fun tcp_nodelay() -> i32 spec { ensures result == 0x01 } { PosixNet.tcp_nodelay() }

    /// Waits for `fd` to become readable via portable POSIX `poll(2)` (1-second timeout).
    pub fun wait_readable_fd(_ fd: i32) throws(NetError) -> bool {
        var pfd: Span<u8> = StackBuf.alloc(8)
        for i in 0..8 { pfd[i] = 0 }
        let u: u32 = fd as u32
        pfd[0] = (u & 0xFF) as u8
        pfd[1] = ((u >> 8) & 0xFF) as u8
        pfd[2] = ((u >> 16) & 0xFF) as u8
        pfd[3] = ((u >> 24) & 0xFF) as u8
        pfd[4] = 1
        let ready: i32 = poll(mut pfd, 1, 1000)
        if ready < 0 { throw .kqueue_failed }
        ready > 0
    }

    /// Clamps a listen backlog to safe POSIX bounds `[1, 4096]`.
    pub fun clamp_backlog(_ requested: i32) -> i32
    spec { ensures result >= 1 && result <= 4096 } {
        requested < 1 ? 1 : (requested > 4096 ? 4096 : requested)
    }
}

/// Deterministic zero-port [[SocketTransport]] fake with typed [[NetError]] fault injection.
pub struct FakeTransport: SocketTransport {
    var connects: u32
    var bytes_sent: usize
    var fail_next_send: bool

    pub fun is_fake() -> bool spec { ensures result == true } { true }

    pub fun clamp_backlog(_ requested: i32) -> i32
    spec { ensures result >= 1 && result <= 4096 } { Tcp.clamp_backlog(requested) }

    pub fun create() -> FakeTransport
    spec {
        ensures result.connects == 0
        ensures result.bytes_sent == 0
        ensures result.fail_next_send == false
    } {
        FakeTransport(connects: 0, bytes_sent: 0, fail_next_send: false)
    }

    pub fun record_connect(mut self) -> u32
    spec {
        requires self.connects < 0xFFFFFFFF
        ensures  result == self.connects && result >= 1
    } {
        self.connects += 1
        self.connects
    }

    pub fun record_send(mut self, byte_len: usize) throws(NetError)
    spec { requires self.bytes_sent <= 1_000_000_000 && byte_len <= 1_000_000_000 } {
        if self.fail_next_send {
            self.fail_next_send = false
            throw .send_failed
        }
        self.bytes_sent += byte_len
    }
}

suite "SocketTransport Protocol (Linear TcpListener/TcpStream + throws(NetError))" {
    test "Tcp.clamp_backlog enforces valid POSIX bounds" for req in [0, 1, 128, 4096, 99999] {
        let clamped: i32 = Tcp.clamp_backlog(req)
        clamped >= 1 && clamped <= 4096
    }

    throws test "FakeTransport tracks connections, bytes sent, and throws deterministic NetError.send_failed" {
        var tr: FakeTransport = FakeTransport.create()
        let c1: u32 = tr.record_connect()
        try tr.record_send(128)
        tr.fail_next_send = true
        let caught_send_err: bool = do {
            try tr.record_send(64)
            false
        } catch err {
            switch err {
                case .send_failed { true }
                default { false }
            }
        }
        try tr.record_send(64)
        FakeTransport.is_fake() && !Tcp.is_fake()
            && Tcp.af_inet6() == 30 && Tcp.sock_dgram() == 2 && Tcp.tcp_nodelay() == 1
            && c1 == 1 && caught_send_err && tr.bytes_sent == 192
    }

    serialized throws test "Linear TcpListener & TcpStream run full loopback accept/send/recv via throws(NetError)" {
        let pid: i32 = getpid()
        let listener: TcpListener = try TcpListener.bind_loopback(port: 0, backlog: 128)
        let client: TcpStream = try TcpStream.connect_loopback(port: listener.port())
        let server: TcpStream = try listener.accept_stream()

        let sent: i64 = try client.send_str("al-tcp-ok!", len: 10)
        let ready: bool = try server.wait_readable()
        var rx = Span<u8>(capacity: 32)
        let nread: i64 = try server.recv_into(mut rx, len: 10)

        pid > 0 && listener.raw_fd() >= 0 && client.raw_fd() >= 0 && listener.port() > 0 && sent == 10 && ready && nread == 10
            && rx[0] == 97 && rx[1] == 108 && rx[9] == 33
    }
}
