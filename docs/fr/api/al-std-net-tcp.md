# al.std.net.tcp · API · al

> Pure-al POSIX BSD TCP sockets (TcpListener, TcpStream) with Darwin kqueue(2) readiness, typed throws(NetError), and FakeTransport. (36 symbols in net/tcp.al).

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

Sur cette page

1. [NetError](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#neterror)
2. [SocketTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#sockettransport)
3. [TcpStream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream)
4. [TcpStream.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-raw-fd)
5. [TcpStream.port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-port)
6. [TcpStream.connect_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-connect-loopback)
7. [TcpStream.wait_readable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-wait-readable)
8. [TcpStream.send_str](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-send-str)
9. [TcpStream.recv_into](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-recv-into)
10. [TcpStream.release](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-release)
11. [TcpListener](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener)
12. [TcpListener.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-raw-fd)
13. [TcpListener.port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-port)
14. [TcpListener.bind_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-bind-loopback)
15. [TcpListener.accept_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-accept-stream)
16. [TcpListener.release](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-release)
17. [Tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp)
18. [Tcp.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-is-fake)
19. [Tcp.af_inet](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af-inet)
20. [Tcp.af_inet6](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af-inet6)
21. [Tcp.sock_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock-stream)
22. [Tcp.sock_dgram](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock-dgram)
23. [Tcp.sol_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sol-socket)
24. [Tcp.so_reuseaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-so-reuseaddr)
25. [Tcp.ipproto_tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ipproto-tcp)
26. [Tcp.tcp_nodelay](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-tcp-nodelay)
27. [Tcp.encode_loopback_sockaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-encode-loopback-sockaddr)
28. [Tcp.decode_sockaddr_port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-decode-sockaddr-port)
29. [Tcp.wait_readable_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-wait-readable-fd)
30. [Tcp.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-clamp-backlog)
31. [FakeTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport)
32. [FakeTransport.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-is-fake)
33. [FakeTransport.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-clamp-backlog)
34. [FakeTransport.create](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-create)
35. [FakeTransport.record_connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record-connect)
36. [FakeTransport.record_send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record-send)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.net.tcp

NET · safe · 36 SYMBOLS · 30 VERIFIED

## al.std.net.tcp

Pure-`al` POSIX BSD TCP sockets ([`TcpListener`](#tcplistener), [`TcpStream`](#tcpstream)) with Darwin `kqueue(2)` readiness, typed `throws(NetError)`, and [`FakeTransport`](#faketransport).

Source [net/tcp.al](https://g-cqd.github.io/al/fr/api/source/net-tcp-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al)

Topics

Protocols & Sessions

[SocketTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#sockettransport)

Protocol seam separating real OS sockets (`Tcp`) from deterministic in-memory fault-injectable network test doubles (`FakeTransport`). `FormalSAT` enforces the backlog safety law (`1 \<= result \<= 4096`) on every conforming transport!

Structures

[TcpStream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream)

Linear POSIX TCP connection stream — must be explicitly released (`defer { stream.release() }`).

[TcpListener](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener)

Linear POSIX TCP listening socket bound to a local IPv4 address and port.

[Tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp)

Live POSIX BSD TCP & Darwin `kqueue(2)` transport constants and helpers in pure `al`.

[FakeTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport)

Deterministic zero-port `SocketTransport` fake with typed `NetError` fault injection.

Enumerations

[NetError](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#neterror)

Typed error domain for POSIX TCP socket, listener, and Darwin `kqueue` operations.

## [NetError](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#neterror)

enum

[net/tcp.al:27](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L27) [GitHub L27](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L27)

```al
pub enum NetError
```

Typed error domain for POSIX TCP socket, listener, and Darwin `kqueue` operations.

Cases

`case socket_failed`

`case bind_failed`

`case listen_failed`

`case connect_failed`

`case kqueue_failed`

`case accept_failed`

`case send_failed`

`case recv_failed`

## [SocketTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#sockettransport)

protocol

[net/tcp.al:41](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L41) [GitHub L41](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L41)

```al
pub protocol SocketTransport
```

Protocol seam separating real OS sockets ([`Tcp`](#tcp)) from deterministic in-memory fault-injectable network test doubles ([`FakeTransport`](#faketransport)). `FormalSAT` enforces the backlog safety law (`1 <= result <= 4096`) on every conforming transport!

Protocol Requirements

`pub fun is_fake() -> bool`

`pub fun clamp_backlog(_ requested: i32) -> i32`

## [TcpStream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream)

linear struct

[net/tcp.al:53](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L53) [GitHub L53](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L53)

```al
pub linear struct TcpStream
```

Linear POSIX TCP connection stream — must be explicitly released (`defer { stream.release() }`).

Declared `linear` so `AlCheck` proves at compile time that every open socket descriptor
is closed on both normal return and `throw` paths with zero descriptor leaks.

Fields

`let fd: i32`

`let peer_port: u16`

Methods

### [TcpStream.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-raw-fd)

method FormalSAT VERIFIED

[net/tcp.al:58](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L58) [GitHub L58](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L58)

```al
pub fun raw_fd(self) -> i32
```

Returns the underlying open POSIX socket file descriptor.

### [TcpStream.port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-port)

method FormalSAT VERIFIED

[net/tcp.al:61](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L61) [GitHub L61](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L61)

```al
pub fun port(self) -> u16
```

Returns the remote peer TCP port number in host byte order.

### [TcpStream.connect_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-connect-loopback)

method FormalSAT VERIFIED

[net/tcp.al:69](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L69) [GitHub L69](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L69)

```al
pub fun connect_loopback(port: u16) throws(NetError) -> TcpStream
```

Connects a new linear [`TcpStream`](#tcpstream) to `127.0.0.1:port`.

**Returns:** Connected linear [`TcpStream`](#tcpstream).

**Throws:**

- [`NetError`](#neterror) — `socket_failed` or `connect_failed`.

**See also:** [`TcpListener.bind_loopback`](#tcplistener-bind-loopback)

| Parameter | Description |
| --- | --- |
| `port` |

Loopback TCP port number to connect to.

 |

### [TcpStream.wait_readable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-wait-readable)

method FormalSAT VERIFIED

[net/tcp.al:82](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L82) [GitHub L82](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L82)

```al
pub fun wait_readable(self) throws(NetError) -> bool
```

Waits via Darwin `kqueue(2)` for incoming data on this stream (1-second timeout).

### [TcpStream.send_str](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-send-str)

method FormalSAT VERIFIED

[net/tcp.al:92](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L92) [GitHub L92](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L92)

```al
pub fun send_str(self, _ data: Str, len: usize) throws(NetError) -> i64
```

Sends `len` bytes from `data` over this TCP stream.

**Returns:** Number of bytes written (`== len`).

**Throws:**

- [`NetError`](#neterror) — `send_failed` on short or failed transmit.

| Parameter | Description |
| --- | --- |
| `data` |

UTF-8 string bytes to send.

 |
| `len` |

Number of bytes to transmit.

 |

### [TcpStream.recv_into](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-recv-into)

method FormalSAT VERIFIED

[net/tcp.al:104](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L104) [GitHub L104](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L104)

```al
pub fun recv_into(self, mut buf: Span<u8>, len: usize) throws(NetError) -> i64
```

Receives up to `len` bytes into `buf`.

**Returns:** Number of bytes received (`>= 0`).

**Throws:**

- [`NetError`](#neterror) — `recv_failed` when `recv(2)` returns `< 0`.

| Parameter | Description |
| --- | --- |
| `buf` |

Destination mutable byte buffer.

 |
| `len` |

Maximum number of bytes to read.

 |

### [TcpStream.release](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-release)

method FormalSAT VERIFIED

[net/tcp.al:111](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L111) [GitHub L111](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L111)

```al
pub fun release(move self)
```

Consumes this linear [`TcpStream`](#tcpstream) and closes the underlying POSIX socket descriptor.

## [TcpListener](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener)

linear struct

[net/tcp.al:117](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L117) [GitHub L117](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L117)

```al
pub linear struct TcpListener
```

Linear POSIX TCP listening socket bound to a local IPv4 address and port.

Fields

`let fd: i32`

`let local_port: u16`

Methods

### [TcpListener.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-raw-fd)

method FormalSAT VERIFIED

[net/tcp.al:122](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L122) [GitHub L122](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L122)

```al
pub fun raw_fd(self) -> i32
```

Returns the underlying open POSIX listening socket file descriptor.

### [TcpListener.port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-port)

method FormalSAT VERIFIED

[net/tcp.al:125](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L125) [GitHub L125](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L125)

```al
pub fun port(self) -> u16
```

Returns the bound local TCP port number in host byte order.

### [TcpListener.bind_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-bind-loopback)

method FormalSAT VERIFIED

[net/tcp.al:134](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L134) [GitHub L134](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L134)

```al
pub fun bind_loopback(port: u16, backlog: i32) throws(NetError) -> TcpListener
```

Binds and listens on `127.0.0.1:port` (`port == 0` assigns an ephemeral OS port).

**Returns:** Bound linear [`TcpListener`](#tcplistener).

**Throws:**

- [`NetError`](#neterror) — `socket_failed`, `bind_failed`, or `listen_failed`.

**See also:** [`TcpStream.connect_loopback`](#tcpstream-connect-loopback)

| Parameter | Description |
| --- | --- |
| `port` |

Requested port (`0` for ephemeral assignment).

 |
| `backlog` |

Desired listen queue depth (clamped to `[1, 4096]`).

 |

### [TcpListener.accept_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-accept-stream)

method FormalSAT VERIFIED

[net/tcp.al:162](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L162) [GitHub L162](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L162)

```al
pub fun accept_stream(self) throws(NetError) -> TcpStream
```

Waits for an incoming connection via Darwin `kqueue(2)` and accepts a linear [`TcpStream`](#tcpstream).

**Returns:** Accepted peer [`TcpStream`](#tcpstream).

**Throws:**

- [`NetError`](#neterror) — `kqueue_failed` or `accept_failed`.

### [TcpListener.release](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-release)

method FormalSAT VERIFIED

[net/tcp.al:174](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L174) [GitHub L174](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L174)

```al
pub fun release(move self)
```

Consumes this linear [`TcpListener`](#tcplistener) and closes the listening descriptor.

## [Tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp)

struct

[net/tcp.al:180](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L180) [GitHub L180](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L180)

```al
pub struct Tcp: SocketTransport
```

Live POSIX BSD TCP & Darwin `kqueue(2)` transport constants and helpers in pure `al`.

Methods

### [Tcp.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-is-fake)

method FormalSAT VERIFIED

[net/tcp.al:182](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L182) [GitHub L182](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L182)

```al
pub fun is_fake() -> bool
```

Returns `false` because [`Tcp`](#tcp) uses live host OS sockets.

### [Tcp.af_inet](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af-inet)

method FormalSAT VERIFIED

[net/tcp.al:184](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L184) [GitHub L184](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L184)

```al
pub fun af_inet() -> i32
```

IPv4 address family constant (`AF_INET = 2`).

### [Tcp.af_inet6](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af-inet6)

method FormalSAT VERIFIED

[net/tcp.al:186](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L186) [GitHub L186](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L186)

```al
pub fun af_inet6() -> i32
```

IPv6 address family constant (`AF_INET6 = 30` on Darwin).

### [Tcp.sock_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock-stream)

method FormalSAT VERIFIED

[net/tcp.al:188](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L188) [GitHub L188](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L188)

```al
pub fun sock_stream() -> i32
```

Reliable stream socket type (`SOCK_STREAM = 1`).

### [Tcp.sock_dgram](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock-dgram)

method FormalSAT VERIFIED

[net/tcp.al:190](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L190) [GitHub L190](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L190)

```al
pub fun sock_dgram() -> i32
```

Datagram socket type (`SOCK_DGRAM = 2`).

### [Tcp.sol_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sol-socket)

method FormalSAT VERIFIED

[net/tcp.al:192](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L192) [GitHub L192](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L192)

```al
pub fun sol_socket() -> i32
```

Socket-level option namespace (`SOL_SOCKET = 0xFFFF` on Darwin).

### [Tcp.so_reuseaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-so-reuseaddr)

method FormalSAT VERIFIED

[net/tcp.al:194](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L194) [GitHub L194](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L194)

```al
pub fun so_reuseaddr() -> i32
```

Local address reuse option (`SO_REUSEADDR = 0x0004`).

### [Tcp.ipproto_tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ipproto-tcp)

method FormalSAT VERIFIED

[net/tcp.al:196](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L196) [GitHub L196](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L196)

```al
pub fun ipproto_tcp() -> i32
```

TCP protocol number (`IPPROTO_TCP = 6`).

### [Tcp.tcp_nodelay](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-tcp-nodelay)

method FormalSAT VERIFIED

[net/tcp.al:198](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L198) [GitHub L198](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L198)

```al
pub fun tcp_nodelay() -> i32
```

Disable Nagle's algorithm (`TCP_NODELAY = 0x01`).

### [Tcp.encode_loopback_sockaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-encode-loopback-sockaddr)

method FormalSAT VERIFIED

[net/tcp.al:201](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L201) [GitHub L201](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L201)

```al
fun encode_loopback_sockaddr(mut buf: Span<u8>, port: u16)
```

Encodes a 16-byte Darwin `struct sockaddr_in` for `127.0.0.1:port` (big-endian port).

### [Tcp.decode_sockaddr_port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-decode-sockaddr-port)

method FormalSAT VERIFIED

[net/tcp.al:212](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L212) [GitHub L212](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L212)

```al
fun decode_sockaddr_port(_ buf: Span<u8>) -> u16
```

Decodes the host-order TCP port from a 16-byte Darwin `struct sockaddr_in`.

### [Tcp.wait_readable_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-wait-readable-fd)

method FormalSAT PROVEN (3)

[net/tcp.al:217](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L217) [GitHub L217](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L217)

```al
pub fun wait_readable_fd(_ fd: i32) throws(NetError) -> bool
```

Waits for `fd` to become readable via Darwin `kqueue(2)` + `kevent(2)` (1-second timeout).

### [Tcp.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-clamp-backlog)

method 1 ensures FormalSAT PROVEN (2)

[net/tcp.al:239](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L239) [GitHub L239](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L239)

```al
pub fun clamp_backlog(_ requested: i32) -> i32
```

Clamps a listen backlog to safe POSIX bounds `[1, 4096]`.

## [FakeTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport)

struct

[net/tcp.al:248](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L248) [GitHub L248](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L248)

```al
pub struct FakeTransport: SocketTransport
```

Deterministic zero-port [`SocketTransport`](#sockettransport) fake with typed [`NetError`](#neterror) fault injection.

Fields

`var connects: u32`

`var bytes_sent: usize`

`var fail_next_send: bool`

Methods

### [FakeTransport.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-is-fake)

method FormalSAT VERIFIED

[net/tcp.al:254](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L254) [GitHub L254](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L254)

```al
pub fun is_fake() -> bool
```

Returns `true` because [`FakeTransport`](#faketransport) operates purely in memory without opening sockets.

### [FakeTransport.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-clamp-backlog)

method 1 ensures FormalSAT PROVEN (2)

[net/tcp.al:257](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L257) [GitHub L257](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L257)

```al
pub fun clamp_backlog(_ requested: i32) -> i32
```

Clamps listen backlog to `[1, 4096]` satisfying the [`SocketTransport`](#sockettransport) law.

### [FakeTransport.create](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-create)

method FormalSAT VERIFIED

[net/tcp.al:265](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L265) [GitHub L265](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L265)

```al
pub fun create() -> FakeTransport
```

Creates a clean zero-counter [`FakeTransport`](#faketransport) double.

### [FakeTransport.record_connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record-connect)

method FormalSAT VERIFIED

[net/tcp.al:270](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L270) [GitHub L270](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L270)

```al
pub fun record_connect(mut self) -> u32
```

Increments and returns the recorded connection count.

### [FakeTransport.record_send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record-send)

method FormalSAT VERIFIED

[net/tcp.al:279](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L279) [GitHub L279](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L279)

```al
pub fun record_send(mut self, byte_len: usize) throws(NetError)
```

Records `byte_len` transmitted bytes, or throws `NetError.send_failed` when `fail_next_send` is armed.

**Throws:**

- [`NetError`](#neterror) — `send_failed` when `fail_next_send` is `true`.

| Parameter | Description |
| --- | --- |
| `byte_len` |

Number of simulated bytes sent.

 |

[Previous Module al.std.net.addr](https://g-cqd.github.io/al/fr/api/al-std-net-addr) [Next Module al.std.text.utf8](https://g-cqd.github.io/al/fr/api/al-std-text-utf8)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [NetError](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#neterror)
2. [SocketTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#sockettransport)
3. [TcpStream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream)
4. [TcpStream.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-raw-fd)
5. [TcpStream.port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-port)
6. [TcpStream.connect_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-connect-loopback)
7. [TcpStream.wait_readable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-wait-readable)
8. [TcpStream.send_str](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-send-str)
9. [TcpStream.recv_into](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-recv-into)
10. [TcpStream.release](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-release)
11. [TcpListener](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener)
12. [TcpListener.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-raw-fd)
13. [TcpListener.port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-port)
14. [TcpListener.bind_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-bind-loopback)
15. [TcpListener.accept_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-accept-stream)
16. [TcpListener.release](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-release)
17. [Tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp)
18. [Tcp.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-is-fake)
19. [Tcp.af_inet](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af-inet)
20. [Tcp.af_inet6](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af-inet6)
21. [Tcp.sock_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock-stream)
22. [Tcp.sock_dgram](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock-dgram)
23. [Tcp.sol_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sol-socket)
24. [Tcp.so_reuseaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-so-reuseaddr)
25. [Tcp.ipproto_tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ipproto-tcp)
26. [Tcp.tcp_nodelay](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-tcp-nodelay)
27. [Tcp.encode_loopback_sockaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-encode-loopback-sockaddr)
28. [Tcp.decode_sockaddr_port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-decode-sockaddr-port)
29. [Tcp.wait_readable_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-wait-readable-fd)
30. [Tcp.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-clamp-backlog)
31. [FakeTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport)
32. [FakeTransport.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-is-fake)
33. [FakeTransport.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-clamp-backlog)
34. [FakeTransport.create](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-create)
35. [FakeTransport.record_connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record-connect)
36. [FakeTransport.record_send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record-send)
