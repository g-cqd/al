mod al.std.net.tcp

/// Direct POSIX / Darwin `libSystem.B.dylib` native OS syscalls (zero Swift bridge, zero C wrapper!).
native fun socket(_ domain: i32, _ kind: i32, _ proto: i32) -> i32
native fun setsockopt(_ fd: i32, _ level: i32, _ opt: i32, _ val: Span<u32>, _ len: u32) -> i32
native fun bind(_ fd: i32, _ addr: Span<u8>, _ len: u32) -> i32
native fun listen(_ fd: i32, _ backlog: i32) -> i32
native fun getsockname(_ fd: i32, mut addr: Span<u8>, mut len: Span<u32>) -> i32
native fun accept(_ fd: i32, mut addr: Span<u8>, mut len: Span<u32>) -> i32
native fun connect(_ fd: i32, _ addr: Span<u8>, _ len: u32) -> i32
native fun send(_ fd: i32, _ buf: Str, _ len: usize, _ flags: i32) -> i64
native fun recv(_ fd: i32, mut buf: Span<u8>, _ len: usize, _ flags: i32) -> i64
native fun kqueue() -> i32
native fun kevent(
    _ kq: i32,
    _ changelist: Span<u8>,
    _ nchanges: i32,
    mut eventlist: Span<u8>,
    _ nevents: i32,
    _ timeout: Span<u8>
) -> i32
native fun close(_ fd: i32) -> i32
native fun getpid() -> i32

/// Protocol seam separating real OS sockets (`Tcp`) from deterministic in-memory
/// fault-injectable network test doubles (`FakeTransport`).
/// `FormalSAT` enforces the backlog safety law (`1 <= result <= 4096`) on every conforming transport!
pub protocol SocketTransport {
    fun is_fake() -> bool
    fun clamp_backlog(_ requested: i32) -> i32
    spec {
        ensures result >= 1 && result <= 4096
    }
}

/// Linear POSIX TCP connection handle — must be explicitly closed or moved.
pub linear struct TcpSocket {
    let fd: i32
    let peer_ipv4: u32
    let peer_port: u16

    pub fun raw_fd(self) -> i32 { self.fd }
}

/// Linear POSIX TCP listening socket bound to a local IPv4 address and port.
pub linear struct TcpListener {
    let fd: i32
    let local_port: u16

    pub fun raw_fd(self) -> i32 { self.fd }
    pub fun port(self) -> u16   { self.local_port }
}

/// Live POSIX BSD TCP & Darwin `kqueue(2)` transport written directly in pure `al`.
pub struct Tcp: SocketTransport {
    pub fun is_fake() -> bool     { false }
    pub fun af_inet() -> i32      { 2 }
    pub fun af_inet6() -> i32     { 30 }
    pub fun sock_stream() -> i32  { 1 }
    pub fun sock_dgram() -> i32   { 2 }
    pub fun sol_socket() -> i32   { 0xFFFF }
    pub fun so_reuseaddr() -> i32 { 0x0004 }
    pub fun ipproto_tcp() -> i32  { 6 }
    pub fun tcp_nodelay() -> i32  { 0x01 }

    pub fun evfilt_read() -> i32  { -1 }
    pub fun evfilt_write() -> i32 { -2 }
    pub fun ev_add() -> u16       { 0x0001 }
    pub fun ev_enable() -> u16    { 0x0004 }
    pub fun ev_oneshot() -> u16   { 0x0010 }

    /// Opens a raw POSIX IPv4 TCP socket directly via OS `socket(2)` syscall.
    pub fun open_socket() -> i32 {
        socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())
    }

    /// Opens a Darwin `kqueue(2)` event multiplexer descriptor directly from `al`.
    pub fun open_kqueue() -> i32 {
        kqueue()
    }

    /// Closes a POSIX descriptor directly via OS `close(2)` syscall.
    pub fun close_fd(_ fd: i32) -> i32 {
        close(fd)
    }

    /// Encodes a 16-byte Darwin `struct sockaddr_in` for `127.0.0.1:port` (big-endian port).
    package fun encode_loopback_sockaddr(mut buf: Span<u8>, port: u16) {
        for i in 0..16 { buf[i] = 0 }
        buf[0] = 16                             // sin_len
        buf[1] = 2                              // AF_INET
        buf[2] = ((port >> 8) & 0xFF) as u8     // sin_port (high byte)
        buf[3] = (port & 0xFF) as u8            // sin_port (low byte)
        buf[4] = 127                            // 127.0.0.1
        buf[5] = 0
        buf[6] = 0
        buf[7] = 1
    }

    /// Decodes the host-order TCP port from a 16-byte Darwin `struct sockaddr_in`.
    package fun decode_sockaddr_port(_ buf: Span<u8>) -> u16 {
        (((buf[2] as u16) << 8) | (buf[3] as u16))
    }

    /// Waits for `fd` to become readable via Darwin `kqueue(2)` + `kevent(2)` (1-second timeout).
    pub fun wait_readable(_ fd: i32) -> bool {
        let kq: i32 = kqueue()
        if kq < 0 { return false }
        var change: Span<u8> = StackBuf.alloc(32)
        var event: Span<u8> = StackBuf.alloc(32)
        var ts: Span<u8> = StackBuf.alloc(16)
        for i in 0..32 {
            change[i] = 0
            event[i] = 0
        }
        for i in 0..16 { ts[i] = 0 }
        // struct kevent on 64-bit Darwin: ident (u64 @0), filter (i16 @8 = -1), flags (u16 @10 = EV_ADD|EV_ONESHOT)
        let id: u64 = fd as u64
        change[0] = (id & 0xFF) as u8
        change[1] = ((id >> 8) & 0xFF) as u8
        change[2] = ((id >> 16) & 0xFF) as u8
        change[3] = ((id >> 24) & 0xFF) as u8
        change[8] = 0xFF
        change[9] = 0xFF
        change[10] = 0x11                       // EV_ADD (0x01) | EV_ONESHOT (0x10)
        change[11] = 0x00
        ts[0] = 1                               // tv_sec = 1s
        let ready: i32 = kevent(kq, change, 1, mut event, 1, ts)
        let _ = close(kq)
        ready > 0
    }

    /// Clamps a listen backlog to safe POSIX bounds `[1, 4096]`.
    pub fun clamp_backlog(_ requested: i32) -> i32
    spec {
        ensures result >= 1 && result <= 4096
    } {
        requested < 1 ? 1 : (requested > 4096 ? 4096 : requested)
    }
}

/// Deterministic zero-port `SocketTransport` fake with connection tracking and fault injection.
pub struct FakeTransport: SocketTransport {
    var connects: u32
    var bytes_sent: usize
    var fail_next_send: bool

    pub fun is_fake() -> bool { true }

    pub fun clamp_backlog(_ requested: i32) -> i32
    spec {
        ensures result >= 1 && result <= 4096
    } {
        Tcp.clamp_backlog(requested)
    }

    pub fun create() -> FakeTransport {
        FakeTransport(connects: 0, bytes_sent: 0, fail_next_send: false)
    }

    pub fun record_connect(mut self) -> u32 {
        self.connects += 1
        self.connects
    }

    pub fun record_send(mut self, byte_len: usize) -> bool {
        if self.fail_next_send {
            self.fail_next_send = false
            return false
        }
        self.bytes_sent += byte_len
        true
    }
}

suite "SocketTransport Protocol (Pure-al POSIX TCP + Darwin kqueue & FakeTransport)" {
    test "Tcp.clamp_backlog enforces valid POSIX bounds" for req in [0, 1, 128, 4096, 99999] {
        let clamped: i32 = Tcp.clamp_backlog(req)
        clamped >= 1 && clamped <= 4096
    }

    test "FakeTransport tracks connections, bytes sent, and deterministic fault injection" {
        var tr: FakeTransport = FakeTransport.create()
        let c1: u32 = tr.record_connect()
        let s1: bool = tr.record_send(128)
        tr.fail_next_send = true
        let s_fail: bool = tr.record_send(64)
        let s2: bool = tr.record_send(64)
        FakeTransport.is_fake()
            && !Tcp.is_fake()
            && c1 == 1
            && s1
            && !s_fail
            && s2
            && tr.bytes_sent == 192
    }

    serialized test "pure al runs full TCP loopback bind/listen/connect/kqueue/accept/send/recv with zero Swift" {
        let pid: i32 = getpid()
        let lfd: i32 = Tcp.open_socket()
        var yes: Span<u32> = StackBuf.alloc_u32(1)
        yes[0] = 1
        let _ = setsockopt(lfd, Tcp.sol_socket(), Tcp.so_reuseaddr(), yes, 4)

        var addr: Span<u8> = StackBuf.alloc(16)
        Tcp.encode_loopback_sockaddr(mut addr, port: 0)
        let b_rc: i32 = bind(lfd, addr, 16)
        let l_rc: i32 = listen(lfd, Tcp.clamp_backlog(128))

        var bound: Span<u8> = StackBuf.alloc(16)
        var blen: Span<u32> = StackBuf.alloc_u32(1)
        blen[0] = 16
        let _ = getsockname(lfd, mut bound, mut blen)
        let port: u16 = Tcp.decode_sockaddr_port(bound)

        let cfd: i32 = Tcp.open_socket()
        var target: Span<u8> = StackBuf.alloc(16)
        Tcp.encode_loopback_sockaddr(mut target, port: port)
        let conn_rc: i32 = connect(cfd, target, 16)

        let listen_ready: bool = Tcp.wait_readable(lfd)
        var peer_addr: Span<u8> = StackBuf.alloc(16)
        var peer_len: Span<u32> = StackBuf.alloc_u32(1)
        peer_len[0] = 16
        let sfd: i32 = accept(lfd, mut peer_addr, mut peer_len)

        let sent: i64 = send(cfd, "al-tcp-ok!", 10, 0)
        let data_ready: bool = Tcp.wait_readable(sfd)
        var rx: Span<u8> = StackBuf.alloc(32)
        let got: i64 = recv(sfd, mut rx, 32, 0)

        let _ = Tcp.close_fd(sfd)
        let _ = Tcp.close_fd(cfd)
        let _ = Tcp.close_fd(lfd)

        pid > 0 && lfd >= 0 && b_rc == 0 && l_rc == 0 && port > 0 && conn_rc == 0
            && listen_ready && sfd >= 0 && sent == 10 && data_ready && got == 10
            && rx[0] == 'a' && rx[1] == 'l' && rx[9] == '!'
    }
}
