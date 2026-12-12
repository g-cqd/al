# net/tcp.al · Source · al

> Syntax-highlighted source code for al.std.net.tcp (net/tcp.al) with line anchors.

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

[← Back to al.std.net.tcp API](https://g-cqd.github.io/al/fr/api/al-std-net-tcp) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al)

| [1](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L1) |

mod al.std.net.tcp

 |
| [2](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L3) |

/// Direct POSIX / Darwin `libSystem.B.dylib` native OS syscalls (zero Swift bridge, zero C wrapper!).

 |
| [4](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L4) |

native fun socket(_ domain: i32, _ kind: i32, _ proto: i32) -> i32

 |
| [5](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L5) |

native fun setsockopt(_ fd: i32, _ level: i32, _ opt: i32, _ val: Span<u32>, _ len: u32) -> i32

 |
| [6](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L6) |

native fun bind(_ fd: i32, _ addr: Span<u8>, _ len: u32) -> i32

 |
| [7](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L7) |

native fun listen(_ fd: i32, _ backlog: i32) -> i32

 |
| [8](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L8) |

native fun getsockname(_ fd: i32, mut addr: Span<u8>, mut len: Span<u32>) -> i32

 |
| [9](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L9) |

native fun accept(_ fd: i32, mut addr: Span<u8>, mut len: Span<u32>) -> i32

 |
| [10](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L10) |

native fun connect(_ fd: i32, _ addr: Span<u8>, _ len: u32) -> i32

 |
| [11](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L11) |

native fun send(_ fd: i32, _ buf: Str, _ len: usize, _ flags: i32) -> i64

 |
| [12](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L12) |

native fun recv(_ fd: i32, mut buf: Span<u8>, _ len: usize, _ flags: i32) -> i64

 |
| [13](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L13) |

native fun kqueue() -> i32

 |
| [14](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L14) |

native fun kevent(

 |
| [15](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L15) |

    _ kq: i32,

 |
| [16](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L16) |

    _ changelist: Span<u8>,

 |
| [17](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L17) |

    _ nchanges: i32,

 |
| [18](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L18) |

    mut eventlist: Span<u8>,

 |
| [19](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L19) |

    _ nevents: i32,

 |
| [20](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L20) |

    _ timeout: Span<u8>

 |
| [21](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L21) |

) -> i32

 |
| [22](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L22) |

native fun close(_ fd: i32) -> i32

 |
| [23](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L23) |

native fun getpid() -> i32

 |
| [24](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L24) | |
| [25](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L25) |

/// Protocol seam separating real OS sockets (`Tcp`) from deterministic in-memory

 |
| [26](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L26) |

/// fault-injectable network test doubles (`FakeTransport`).

 |
| [27](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L27) |

/// `FormalSAT` enforces the backlog safety law (`1 <= result <= 4096`) on every conforming transport!

 |
| [28](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L28) |

pub protocol SocketTransport {

 |
| [29](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L29) |

    fun is_fake() -> bool

 |
| [30](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L30) |

    fun clamp_backlog(_ requested: i32) -> i32

 |
| [31](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L31) |

    spec {

 |
| [32](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L32) |

        ensures result >= 1 && result <= 4096

 |
| [33](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L33) |

    }

 |
| [34](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L34) |

}

 |
| [35](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L35) | |
| [36](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L36) |

/// Linear POSIX TCP connection handle — must be explicitly closed or moved.

 |
| [37](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L37) |

pub linear struct TcpSocket {

 |
| [38](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L38) |

    let fd: i32

 |
| [39](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L39) |

    let peer_ipv4: u32

 |
| [40](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L40) |

    let peer_port: u16

 |
| [41](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L41) | |
| [42](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L42) |

    pub fun raw_fd(self) -> i32 { self.fd }

 |
| [43](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L43) |

}

 |
| [44](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L44) | |
| [45](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L45) |

/// Linear POSIX TCP listening socket bound to a local IPv4 address and port.

 |
| [46](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L46) |

pub linear struct TcpListener {

 |
| [47](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L47) |

    let fd: i32

 |
| [48](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L48) |

    let local_port: u16

 |
| [49](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L49) | |
| [50](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L50) |

    pub fun raw_fd(self) -> i32 { self.fd }

 |
| [51](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L51) |

    pub fun port(self) -> u16 { self.local_port }

 |
| [52](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L52) |

}

 |
| [53](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L53) | |
| [54](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L54) |

/// Live POSIX BSD TCP & Darwin `kqueue(2)` transport written directly in pure `al`.

 |
| [55](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L55) |

pub struct Tcp: SocketTransport {

 |
| [56](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L56) |

    pub fun is_fake() -> bool { false }

 |
| [57](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L57) |

    pub fun af_inet() -> i32 { 2 }

 |
| [58](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L58) |

    pub fun af_inet6() -> i32 { 30 }

 |
| [59](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L59) |

    pub fun sock_stream() -> i32 { 1 }

 |
| [60](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L60) |

    pub fun sock_dgram() -> i32 { 2 }

 |
| [61](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L61) |

    pub fun sol_socket() -> i32 { 0xFFFF }

 |
| [62](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L62) |

    pub fun so_reuseaddr() -> i32 { 0x0004 }

 |
| [63](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L63) |

    pub fun ipproto_tcp() -> i32 { 6 }

 |
| [64](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L64) |

    pub fun tcp_nodelay() -> i32 { 0x01 }

 |
| [65](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L65) | |
| [66](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L66) |

    pub fun evfilt_read() -> i32 { -1 }

 |
| [67](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L67) |

    pub fun evfilt_write() -> i32 { -2 }

 |
| [68](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L68) |

    pub fun ev_add() -> u16 { 0x0001 }

 |
| [69](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L69) |

    pub fun ev_enable() -> u16 { 0x0004 }

 |
| [70](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L70) |

    pub fun ev_oneshot() -> u16 { 0x0010 }

 |
| [71](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L71) | |
| [72](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L72) |

    /// Opens a raw POSIX IPv4 TCP socket directly via OS `socket(2)` syscall.

 |
| [73](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L73) |

    pub fun open_socket() -> i32 {

 |
| [74](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L74) |

        socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())

 |
| [75](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L75) |

    }

 |
| [76](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L76) | |
| [77](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L77) |

    /// Opens a Darwin `kqueue(2)` event multiplexer descriptor directly from `al`.

 |
| [78](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L78) |

    pub fun open_kqueue() -> i32 {

 |
| [79](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L79) |

        kqueue()

 |
| [80](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L80) |

    }

 |
| [81](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L81) | |
| [82](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L82) |

    /// Closes a POSIX descriptor directly via OS `close(2)` syscall.

 |
| [83](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L83) |

    pub fun close_fd(_ fd: i32) -> i32 {

 |
| [84](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L84) |

        close(fd)

 |
| [85](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L85) |

    }

 |
| [86](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L86) | |
| [87](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L87) |

    /// Encodes a 16-byte Darwin `struct sockaddr_in` for `127.0.0.1:port` (big-endian port).

 |
| [88](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L88) |

    package fun encode_loopback_sockaddr(mut buf: Span<u8>, port: u16) {

 |
| [89](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L89) |

        for i in 0..16 { buf[i] = 0 }

 |
| [90](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L90) |

        buf[0] = 16 // sin_len

 |
| [91](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L91) |

        buf[1] = 2 // AF_INET

 |
| [92](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L92) |

        buf[2] = ((port >> 8) & 0xFF) as u8 // sin_port (high byte)

 |
| [93](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L93) |

        buf[3] = (port & 0xFF) as u8 // sin_port (low byte)

 |
| [94](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L94) |

        buf[4] = 127 // 127.0.0.1

 |
| [95](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L95) |

        buf[5] = 0

 |
| [96](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L96) |

        buf[6] = 0

 |
| [97](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L97) |

        buf[7] = 1

 |
| [98](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L98) |

    }

 |
| [99](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L99) | |
| [100](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L100) |

    /// Decodes the host-order TCP port from a 16-byte Darwin `struct sockaddr_in`.

 |
| [101](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L101) |

    package fun decode_sockaddr_port(_ buf: Span<u8>) -> u16 {

 |
| [102](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L102) |

        (((buf[2] as u16) << 8) | (buf[3] as u16))

 |
| [103](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L103) |

    }

 |
| [104](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L104) | |
| [105](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L105) |

    /// Waits for `fd` to become readable via Darwin `kqueue(2)` + `kevent(2)` (1-second timeout).

 |
| [106](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L106) |

    pub fun wait_readable(_ fd: i32) -> bool {

 |
| [107](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L107) |

        let kq: i32 = kqueue()

 |
| [108](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L108) |

        if kq < 0 { return false }

 |
| [109](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L109) |

        var change: Span<u8> = StackBuf.alloc(32)

 |
| [110](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L110) |

        var event: Span<u8> = StackBuf.alloc(32)

 |
| [111](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L111) |

        var ts: Span<u8> = StackBuf.alloc(16)

 |
| [112](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L112) |

        for i in 0..32 {

 |
| [113](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L113) |

            change[i] = 0

 |
| [114](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L114) |

            event[i] = 0

 |
| [115](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L115) |

        }

 |
| [116](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L116) |

        for i in 0..16 { ts[i] = 0 }

 |
| [117](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L117) |

        // struct kevent on 64-bit Darwin: ident (u64 @0), filter (i16 @8 = -1), flags (u16 @10 = EV_ADD|EV_ONESHOT)

 |
| [118](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L118) |

        let id: u64 = fd as u64

 |
| [119](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L119) |

        change[0] = (id & 0xFF) as u8

 |
| [120](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L120) |

        change[1] = ((id >> 8) & 0xFF) as u8

 |
| [121](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L121) |

        change[2] = ((id >> 16) & 0xFF) as u8

 |
| [122](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L122) |

        change[3] = ((id >> 24) & 0xFF) as u8

 |
| [123](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L123) |

        change[8] = 0xFF

 |
| [124](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L124) |

        change[9] = 0xFF

 |
| [125](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L125) |

        change[10] = 0x11 // EV_ADD (0x01) | EV_ONESHOT (0x10)

 |
| [126](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L126) |

        change[11] = 0x00

 |
| [127](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L127) |

        ts[0] = 1 // tv_sec = 1s

 |
| [128](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L128) |

        let ready: i32 = kevent(kq, change, 1, mut event, 1, ts)

 |
| [129](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L129) |

        let _ = close(kq)

 |
| [130](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L130) |

        ready > 0

 |
| [131](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L131) |

    }

 |
| [132](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L132) | |
| [133](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L133) |

    /// Clamps a listen backlog to safe POSIX bounds `[1, 4096]`.

 |
| [134](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L134) |

    pub fun clamp_backlog(_ requested: i32) -> i32

 |
| [135](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L135) |

    spec {

 |
| [136](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L136) |

        ensures result >= 1 && result <= 4096

 |
| [137](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L137) |

    } {

 |
| [138](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L138) |

        requested < 1 ? 1 : (requested > 4096 ? 4096 : requested)

 |
| [139](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L139) |

    }

 |
| [140](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L140) |

}

 |
| [141](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L141) | |
| [142](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L142) |

/// Deterministic zero-port `SocketTransport` fake with connection tracking and fault injection.

 |
| [143](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L143) |

pub struct FakeTransport: SocketTransport {

 |
| [144](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L144) |

    var connects: u32

 |
| [145](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L145) |

    var bytes_sent: usize

 |
| [146](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L146) |

    var fail_next_send: bool

 |
| [147](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L147) | |
| [148](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L148) |

    pub fun is_fake() -> bool { true }

 |
| [149](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L149) | |
| [150](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L150) |

    pub fun clamp_backlog(_ requested: i32) -> i32

 |
| [151](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L151) |

    spec {

 |
| [152](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L152) |

        ensures result >= 1 && result <= 4096

 |
| [153](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L153) |

    } {

 |
| [154](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L154) |

        Tcp.clamp_backlog(requested)

 |
| [155](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L155) |

    }

 |
| [156](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L156) | |
| [157](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L157) |

    pub fun create() -> FakeTransport {

 |
| [158](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L158) |

        FakeTransport(connects: 0, bytes_sent: 0, fail_next_send: false)

 |
| [159](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L159) |

    }

 |
| [160](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L160) | |
| [161](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L161) |

    pub fun record_connect(mut self) -> u32 {

 |
| [162](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L162) |

        self.connects += 1

 |
| [163](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L163) |

        self.connects

 |
| [164](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L164) |

    }

 |
| [165](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L165) | |
| [166](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L166) |

    pub fun record_send(mut self, byte_len: usize) -> bool {

 |
| [167](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L167) |

        if self.fail_next_send {

 |
| [168](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L168) |

            self.fail_next_send = false

 |
| [169](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L169) |

            return false

 |
| [170](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L170) |

        }

 |
| [171](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L171) |

        self.bytes_sent += byte_len

 |
| [172](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L172) |

        true

 |
| [173](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L173) |

    }

 |
| [174](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L174) |

}

 |
| [175](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L175) | |
| [176](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L176) |

suite "SocketTransport Protocol (Pure-al POSIX TCP + Darwin kqueue & FakeTransport)" {

 |
| [177](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L177) |

    test "Tcp.clamp_backlog enforces valid POSIX bounds" for req in [0, 1, 128, 4096, 99999] {

 |
| [178](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L178) |

        let clamped: i32 = Tcp.clamp_backlog(req)

 |
| [179](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L179) |

        clamped >= 1 && clamped <= 4096

 |
| [180](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L180) |

    }

 |
| [181](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L181) | |
| [182](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L182) |

    test "FakeTransport tracks connections, bytes sent, and deterministic fault injection" {

 |
| [183](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L183) |

        var tr: FakeTransport = FakeTransport.create()

 |
| [184](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L184) |

        let c1: u32 = tr.record_connect()

 |
| [185](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L185) |

        let s1: bool = tr.record_send(128)

 |
| [186](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L186) |

        tr.fail_next_send = true

 |
| [187](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L187) |

        let s_fail: bool = tr.record_send(64)

 |
| [188](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L188) |

        let s2: bool = tr.record_send(64)

 |
| [189](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L189) |

        FakeTransport.is_fake()

 |
| [190](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L190) |

            && !Tcp.is_fake()

 |
| [191](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L191) |

            && c1 == 1

 |
| [192](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L192) |

            && s1

 |
| [193](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L193) |

            && !s_fail

 |
| [194](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L194) |

            && s2

 |
| [195](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L195) |

            && tr.bytes_sent == 192

 |
| [196](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L196) |

    }

 |
| [197](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L197) | |
| [198](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L198) |

    serialized test "pure al runs full TCP loopback bind/listen/connect/kqueue/accept/send/recv with zero Swift" {

 |
| [199](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L199) |

        let pid: i32 = getpid()

 |
| [200](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L200) |

        let lfd: i32 = Tcp.open_socket()

 |
| [201](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L201) |

        var yes: Span<u32> = StackBuf.alloc_u32(1)

 |
| [202](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L202) |

        yes[0] = 1

 |
| [203](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L203) |

        let _ = setsockopt(lfd, Tcp.sol_socket(), Tcp.so_reuseaddr(), yes, 4)

 |
| [204](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L204) | |
| [205](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L205) |

        var addr: Span<u8> = StackBuf.alloc(16)

 |
| [206](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L206) |

        Tcp.encode_loopback_sockaddr(mut addr, port: 0)

 |
| [207](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L207) |

        let b_rc: i32 = bind(lfd, addr, 16)

 |
| [208](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L208) |

        let l_rc: i32 = listen(lfd, Tcp.clamp_backlog(128))

 |
| [209](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L209) | |
| [210](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L210) |

        var bound: Span<u8> = StackBuf.alloc(16)

 |
| [211](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L211) |

        var blen: Span<u32> = StackBuf.alloc_u32(1)

 |
| [212](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L212) |

        blen[0] = 16

 |
| [213](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L213) |

        let _ = getsockname(lfd, mut bound, mut blen)

 |
| [214](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L214) |

        let port: u16 = Tcp.decode_sockaddr_port(bound)

 |
| [215](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L215) | |
| [216](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L216) |

        let cfd: i32 = Tcp.open_socket()

 |
| [217](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L217) |

        var target: Span<u8> = StackBuf.alloc(16)

 |
| [218](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L218) |

        Tcp.encode_loopback_sockaddr(mut target, port: port)

 |
| [219](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L219) |

        let conn_rc: i32 = connect(cfd, target, 16)

 |
| [220](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L220) | |
| [221](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L221) |

        let listen_ready: bool = Tcp.wait_readable(lfd)

 |
| [222](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L222) |

        var peer_addr: Span<u8> = StackBuf.alloc(16)

 |
| [223](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L223) |

        var peer_len: Span<u32> = StackBuf.alloc_u32(1)

 |
| [224](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L224) |

        peer_len[0] = 16

 |
| [225](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L225) |

        let sfd: i32 = accept(lfd, mut peer_addr, mut peer_len)

 |
| [226](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L226) | |
| [227](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L227) |

        let sent: i64 = send(cfd, "al-tcp-ok!", 10, 0)

 |
| [228](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L228) |

        let data_ready: bool = Tcp.wait_readable(sfd)

 |
| [229](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L229) |

        var rx: Span<u8> = StackBuf.alloc(32)

 |
| [230](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L230) |

        let got: i64 = recv(sfd, mut rx, 32, 0)

 |
| [231](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L231) | |
| [232](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L232) |

        let _ = Tcp.close_fd(sfd)

 |
| [233](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L233) |

        let _ = Tcp.close_fd(cfd)

 |
| [234](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L234) |

        let _ = Tcp.close_fd(lfd)

 |
| [235](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L235) | |
| [236](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L236) |

        pid > 0 && lfd >= 0 && b_rc == 0 && l_rc == 0 && port > 0 && conn_rc == 0

 |
| [237](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L237) |

            && listen_ready && sfd >= 0 && sent == 10 && data_ready && got == 10

 |
| [238](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L238) |

            && rx[0] == 'a' && rx[1] == 'l' && rx[9] == '!'

 |
| [239](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L239) |

    }

 |
| [240](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L240) |

}

 |
| [241](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L241) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
