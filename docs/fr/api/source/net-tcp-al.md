# net/tcp.al · Source · al

> Syntax-highlighted source code for al.std.net.tcp (net/tcp.al) with line anchors and clickable API links.

[Retour](https://g-cqd.github.io/al/fr/api)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. net/tcp.al

SOURCE · al.std.net.tcp

## net/tcp.al

Pure-`al` POSIX BSD TCP sockets ([`TcpListener`](/fr/api/al-std-net-tcp#tcplistener), [`TcpStream`](/fr/api/al-std-net-tcp#tcpstream)) with Darwin `kqueue(2)` readiness, typed `throws(NetError)`, and [`FakeTransport`](/fr/api/al-std-net-tcp#faketransport).

[← Back to al.std.net.tcp API](https://g-cqd.github.io/al/fr/api/al-std-net-tcp) [View net/tcp.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al)

Jump to definition

[NetError :27](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L27) [SocketTransport :41](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L41) [TcpStream :53](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L53) [TcpListener :117](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L117) [Tcp :180](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L180) [FakeTransport :248](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L248)

```al
/// Pure-`al` POSIX BSD TCP sockets (`TcpListener`, `TcpStream`) with Darwin `kqueue(2)` readiness, typed `throws(NetError)`, and `FakeTransport`.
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

/// Typed error domain for POSIX TCP socket, listener, and Darwin `kqueue` operations.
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
/// `FormalSAT` enforces the backlog safety law (`1 <= result <= 4096`) on every conforming transport!
pub protocol SocketTransport {
    fun is_fake() -> bool
    fun clamp_backlog(_ requested: i32) -> i32
    spec {
        ensures result >= 1 && result <= 4096
    }
}

/// Linear POSIX TCP connection stream — must be explicitly released (`defer { stream.release() }`).
///
/// Declared `linear` so `AlCheck` proves at compile time that every open socket descriptor
/// is closed on both normal return and `throw` paths with zero descriptor leaks.
pub linear struct TcpStream {
    let fd: i32
    let peer_port: u16

    /// Returns the underlying open POSIX socket file descriptor.
    pub fun raw_fd(self) -> i32 { self.fd }

    /// Returns the remote peer TCP port number in host byte order.
    pub fun port(self) -> u16   { self.peer_port }

    /// Connects a new linear [[TcpStream]] to `127.0.0.1:port`.
    ///
    /// @param port Loopback TCP port number to connect to.
    /// @returns Connected linear [[TcpStream]].
    /// @throws NetError `socket_failed` or `connect_failed`.
    /// @see TcpListener.bind_loopback
    pub fun connect_loopback(port: u16) throws(NetError) -> TcpStream {
        let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())
        if fd < 0 { throw NetError.socket_failed }
        var target: Span<u8> = StackBuf.alloc(16)
        Tcp.encode_loopback_sockaddr(mut target, port: port)
        if connect(fd, target, 16) != 0 {
            let _c: i32 = close(fd)
            throw NetError.connect_failed
        }
        TcpStream(fd: fd, peer_port: port)
    }

    /// Waits via Darwin `kqueue(2)` for incoming data on this stream (1-second timeout).
    pub fun wait_readable(self) throws(NetError) -> bool {
        try Tcp.wait_readable_fd(self.fd)
    }

    /// Sends `len` bytes from `data` over this TCP stream.
    ///
    /// @param data UTF-8 string bytes to send.
    /// @param len Number of bytes to transmit.
    /// @returns Number of bytes written (`== len`).
    /// @throws NetError `send_failed` on short or failed transmit.
    pub fun send_str(self, _ data: Str, len: usize) throws(NetError) -> i64 {
        let n: i64 = send(self.fd, data, len, 0)
        if n != (len as i64) { throw NetError.send_failed }
        n
    }

    /// Receives up to `len` bytes into `buf`.
    ///
    /// @param buf Destination mutable byte buffer.
    /// @param len Maximum number of bytes to read.
    /// @returns Number of bytes received (`>= 0`).
    /// @throws NetError `recv_failed` when `recv(2)` returns `< 0`.
    pub fun recv_into(self, mut buf: Span<u8>, len: usize) throws(NetError) -> i64 {
        let n: i64 = recv(self.fd, mut buf, len, 0)
        if n < 0 { throw NetError.recv_failed }
        n
    }

    /// Consumes this linear [[TcpStream]] and closes the underlying POSIX socket descriptor.
    pub fun release(move self) {
        let _c: i32 = close(self.fd)
    }
}

/// Linear POSIX TCP listening socket bound to a local IPv4 address and port.
pub linear struct TcpListener {
    let fd: i32
    let local_port: u16

    /// Returns the underlying open POSIX listening socket file descriptor.
    pub fun raw_fd(self) -> i32 { self.fd }

    /// Returns the bound local TCP port number in host byte order.
    pub fun port(self) -> u16   { self.local_port }

    /// Binds and listens on `127.0.0.1:port` (`port == 0` assigns an ephemeral OS port).
    ///
    /// @param port Requested port (`0` for ephemeral assignment).
    /// @param backlog Desired listen queue depth (clamped to `[1, 4096]`).
    /// @returns Bound linear [[TcpListener]].
    /// @throws NetError `socket_failed`, `bind_failed`, or `listen_failed`.
    /// @see TcpStream.connect_loopback
    pub fun bind_loopback(port: u16, backlog: i32) throws(NetError) -> TcpListener {
        let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())
        if fd < 0 { throw NetError.socket_failed }
        var yes: Span<u32> = StackBuf.alloc_u32(1)
        yes[0] = 1
        let _s: i32 = setsockopt(fd, Tcp.sol_socket(), Tcp.so_reuseaddr(), yes, 4)

        var addr: Span<u8> = StackBuf.alloc(16)
        Tcp.encode_loopback_sockaddr(mut addr, port: port)
        if bind(fd, addr, 16) != 0 {
            let _c: i32 = close(fd)
            throw NetError.bind_failed
        }
        if listen(fd, Tcp.clamp_backlog(backlog)) != 0 {
            let _c: i32 = close(fd)
            throw NetError.listen_failed
        }
        var bound: Span<u8> = StackBuf.alloc(16)
        var blen: Span<u32> = StackBuf.alloc_u32(1)
        blen[0] = 16
        let _g: i32 = getsockname(fd, mut bound, mut blen)
        TcpListener(fd: fd, local_port: Tcp.decode_sockaddr_port(bound))
    }

    /// Waits for an incoming connection via Darwin `kqueue(2)` and accepts a linear [[TcpStream]].
    ///
    /// @returns Accepted peer [[TcpStream]].
    /// @throws NetError `kqueue_failed` or `accept_failed`.
    pub fun accept_stream(self) throws(NetError) -> TcpStream {
        let ready: bool = try Tcp.wait_readable_fd(self.fd)
        if !ready { throw NetError.accept_failed }
        var peer_addr: Span<u8> = StackBuf.alloc(16)
        var peer_len: Span<u32> = StackBuf.alloc_u32(1)
        peer_len[0] = 16
        let sfd: i32 = accept(self.fd, mut peer_addr, mut peer_len)
        if sfd < 0 { throw NetError.accept_failed }
        TcpStream(fd: sfd, peer_port: Tcp.decode_sockaddr_port(peer_addr))
    }

    /// Consumes this linear [[TcpListener]] and closes the listening descriptor.
    pub fun release(move self) {
        let _c: i32 = close(self.fd)
    }
}

/// Live POSIX BSD TCP & Darwin `kqueue(2)` transport constants and helpers in pure `al`.
pub struct Tcp: SocketTransport {
    /// Returns `false` because [[Tcp]] uses live host OS sockets.
    pub fun is_fake() -> bool     { false }
    /// IPv4 address family constant (`AF_INET = 2`).
    pub fun af_inet() -> i32      { 2 }
    /// IPv6 address family constant (`AF_INET6 = 30` on Darwin).
    pub fun af_inet6() -> i32     { 30 }
    /// Reliable stream socket type (`SOCK_STREAM = 1`).
    pub fun sock_stream() -> i32  { 1 }
    /// Datagram socket type (`SOCK_DGRAM = 2`).
    pub fun sock_dgram() -> i32   { 2 }
    /// Socket-level option namespace (`SOL_SOCKET = 0xFFFF` on Darwin).
    pub fun sol_socket() -> i32   { 0xFFFF }
    /// Local address reuse option (`SO_REUSEADDR = 0x0004`).
    pub fun so_reuseaddr() -> i32 { 0x0004 }
    /// TCP protocol number (`IPPROTO_TCP = 6`).
    pub fun ipproto_tcp() -> i32  { 6 }
    /// Disable Nagle's algorithm (`TCP_NODELAY = 0x01`).
    pub fun tcp_nodelay() -> i32  { 0x01 }

    /// Encodes a 16-byte Darwin `struct sockaddr_in` for `127.0.0.1:port` (big-endian port).
    package fun encode_loopback_sockaddr(mut buf: Span<u8>, port: u16) {
        for i in 0..16 { buf[i] = 0 }
        buf[0] = 16
        buf[1] = 2
        buf[2] = ((port >> 8) & 0xFF) as u8
        buf[3] = (port & 0xFF) as u8
        buf[4] = 127
        buf[7] = 1
    }

    /// Decodes the host-order TCP port from a 16-byte Darwin `struct sockaddr_in`.
    package fun decode_sockaddr_port(_ buf: Span<u8>) -> u16 {
        (((buf[2] as u16) << 8) | (buf[3] as u16))
    }

    /// Waits for `fd` to become readable via Darwin `kqueue(2)` + `kevent(2)` (1-second timeout).
    pub fun wait_readable_fd(_ fd: i32) throws(NetError) -> bool {
        let kq: i32 = kqueue()
        if kq < 0 { throw NetError.kqueue_failed }
        defer { let _c: i32 = close(kq) }
        var change: Span<u8> = StackBuf.alloc(32)
        var event: Span<u8> = StackBuf.alloc(32)
        var ts: Span<u8> = StackBuf.alloc(16)
        for i in 0..32 { change[i] = 0; event[i] = 0 }
        for i in 0..16 { ts[i] = 0 }
        let id: u64 = fd as u64
        change[0] = (id & 0xFF) as u8
        change[1] = ((id >> 8) & 0xFF) as u8
        change[2] = ((id >> 16) & 0xFF) as u8
        change[3] = ((id >> 24) & 0xFF) as u8
        change[8] = 0xFF; change[9] = 0xFF
        change[10] = 0x11
        ts[0] = 1
        let ready: i32 = kevent(kq, change, 1, mut event, 1, ts)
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

/// Deterministic zero-port [[SocketTransport]] fake with typed [[NetError]] fault injection.
pub struct FakeTransport: SocketTransport {
    var connects: u32
    var bytes_sent: usize
    var fail_next_send: bool

    /// Returns `true` because [[FakeTransport]] operates purely in memory without opening sockets.
    pub fun is_fake() -> bool { true }

    /// Clamps listen backlog to `[1, 4096]` satisfying the [[SocketTransport]] law.
    pub fun clamp_backlog(_ requested: i32) -> i32
    spec {
        ensures result >= 1 && result <= 4096
    } {
        Tcp.clamp_backlog(requested)
    }

    /// Creates a clean zero-counter [[FakeTransport]] double.
    pub fun create() -> FakeTransport {
        FakeTransport(connects: 0, bytes_sent: 0, fail_next_send: false)
    }

    /// Increments and returns the recorded connection count.
    pub fun record_connect(mut self) -> u32 {
        self.connects += 1
        self.connects
    }

    /// Records `byte_len` transmitted bytes, or throws `NetError.send_failed` when `fail_next_send` is armed.
    ///
    /// @param byte_len Number of simulated bytes sent.
    /// @throws NetError `send_failed` when `fail_next_send` is `true`.
    pub fun record_send(mut self, byte_len: usize) throws(NetError) {
        if self.fail_next_send {
            self.fail_next_send = false
            throw NetError.send_failed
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
        FakeTransport.is_fake() && !Tcp.is_fake() && c1 == 1 && caught_send_err && tr.bytes_sent == 192
    }

    serialized throws test "Linear TcpListener & TcpStream run full loopback kqueue/accept/send/recv via throws(NetError)" {
        let pid: i32 = getpid()
        let listener: TcpListener = try TcpListener.bind_loopback(port: 0, backlog: 128)
        defer { listener.release() }

        let client: TcpStream = try TcpStream.connect_loopback(port: listener.port())
        defer { client.release() }

        let server: TcpStream = try listener.accept_stream()
        defer { server.release() }

        let sent: i64 = try client.send_str("al-tcp-ok!", len: 10)
        let ready: bool = try server.wait_readable()
        var rx: Span<u8> = StackBuf.alloc(32)
        let nread: i64 = try server.recv_into(mut rx, len: 10)

        pid > 0 && listener.port() > 0 && sent == 10 && ready && nread == 10
            && rx[0] == 97 && rx[1] == 108 && rx[9] == 33
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
