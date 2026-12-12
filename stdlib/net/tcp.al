mod al.std.net.tcp

/// Direct POSIX / Darwin `libSystem` native OS syscalls (zero Swift bridge).
native fun socket(_ domain: i32, _ kind: i32, _ proto: i32) -> i32
native fun kqueue() -> i32
native fun close(_ fd: i32) -> i32
native fun getpid() -> i32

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

/// POSIX BSD TCP & Darwin `kqueue(2)` networking operations written directly in `al`.
pub struct Tcp {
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

    /// Clamps a listen backlog to safe POSIX bounds `[1, 4096]`.
    pub fun clamp_backlog(_ requested: i32) -> i32
    spec {
        ensures result >= 1 && result <= 4096
    } {
        requested < 1 ? 1 : (requested > 4096 ? 4096 : requested)
    }
}

suite "Tcp & Darwin kqueue" {
    test "Tcp.clamp_backlog enforces valid POSIX bounds" for req in [0, 1, 128, 4096, 99999] {
        let clamped: i32 = Tcp.clamp_backlog(req)
        clamped >= 1 && clamped <= 4096
    }

    serialized test "pure al opens real POSIX TCP socket and Darwin kqueue fd via native syscalls" {
        let pid: i32 = getpid()
        let sock_fd: i32 = Tcp.open_socket()
        let kq_fd: i32 = Tcp.open_kqueue()
        let c1: i32 = Tcp.close_fd(sock_fd)
        let c2: i32 = Tcp.close_fd(kq_fd)
        pid > 0 && sock_fd >= 0 && kq_fd >= 0 && c1 == 0 && c2 == 0
    }
}
