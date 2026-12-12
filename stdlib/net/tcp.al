mod al.std.net.tcp

/// POSIX / Darwin BSD socket constants for Apple Silicon (`<sys/socket.h>`, `<netinet/tcp.h>`).
pub fun af_inet() -> i32       { 2 }
pub fun af_inet6() -> i32      { 30 }
pub fun sock_stream() -> i32   { 1 }
pub fun sock_dgram() -> i32    { 2 }
pub fun sol_socket() -> i32    { 0xFFFF }
pub fun so_reuseaddr() -> i32  { 0x0004 }
pub fun ipproto_tcp() -> i32   { 6 }
pub fun tcp_nodelay() -> i32   { 0x01 }

/// Darwin `kqueue(2)` filter constants (`<sys/event.h>`).
pub fun evfilt_read() -> i32   { -1 }
pub fun evfilt_write() -> i32  { -2 }
pub fun ev_add() -> u16        { 0x0001 }
pub fun ev_enable() -> u16     { 0x0004 }
pub fun ev_oneshot() -> u16    { 0x0010 }

/// Linear POSIX TCP connection handle — must be explicitly closed or transferred.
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

/// Direct POSIX / Darwin `libSystem` C-ABI syscalls (same architecture as Rust's `libc` — zero Swift!).
extern fun socket(_ domain: i32, _ kind: i32, _ proto: i32) -> i32
extern fun kqueue() -> i32
extern fun close(_ fd: i32) -> i32
extern fun getpid() -> i32

/// Opens a raw POSIX IPv4 TCP socket directly via OS `socket(2)` syscall.
pub fun open_tcp_socket_fd() -> i32 {
    socket(af_inet(), sock_stream(), ipproto_tcp())
}

/// Opens a Darwin `kqueue(2)` event multiplexer descriptor directly from `al`.
pub fun open_kqueue_fd() -> i32 {
    kqueue()
}

/// Closes a POSIX descriptor directly via OS `close(2)` syscall.
pub fun close_fd(_ fd: i32) -> i32 {
    close(fd)
}

/// Clamps a listen backlog to safe POSIX bounds `[1, 4096]`.
///
/// Verified by FormalSAT across all `i32` inputs.
pub fun clamp_backlog(_ requested: i32) -> i32
spec {
    ensures result >= 1 && result <= 4096
} {
    requested < 1 ? 1 : (requested > 4096 ? 4096 : requested)
}

test "clamp_backlog enforces valid POSIX bounds" {
    clamp_backlog(0) == 1 && clamp_backlog(128) == 128 && clamp_backlog(99999) == 4096
}

test "pure al opens real POSIX TCP socket and Darwin kqueue fd via direct extern fun syscalls" {
    let pid: i32 = getpid()
    let sock_fd: i32 = open_tcp_socket_fd()
    let kq_fd: i32 = open_kqueue_fd()
    let c1: i32 = close_fd(sock_fd)
    let c2: i32 = close_fd(kq_fd)
    pid > 0 && sock_fd >= 0 && kq_fd >= 0 && c1 == 0 && c2 == 0
}
