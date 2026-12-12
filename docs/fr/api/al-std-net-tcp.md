# al.std.net.tcp · API · al

> Pure-`al` POSIX BSD TCP sockets (`TcpListener`, `TcpStream`) with Darwin `kqueue(2)` readiness, typed `throws(NetError)`, and `FakeTransport`. (36 symbols in net/tcp.al).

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

NET · safe · 36 SYMBOLS · ☑ 30 VERIFIED

## al.std.net.tcp

Pure-\`al\` POSIX BSD TCP sockets (\`TcpListener\`, \`TcpStream\`) with Darwin \`kqueue(2)\` readiness, typed \`throws(NetError)\`, and \`FakeTransport\`.

Source: [`net/tcp.al`](https://g-cqd.github.io/al/fr/api/source/net-tcp-al)· [View net/tcp.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al)

Symbols in al.std.net.tcp

[NetError (enum)](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#neterror) [SocketTransport (protocol)](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#sockettransport) [TcpStream (linear struct)](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream) [TcpListener (linear struct)](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener) [Tcp (struct)](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp) [FakeTransport (struct)](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport)

## [NetError](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#neterror)

enum

```al
pub enum NetError
```

Definition: [net/tcp.al:27](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L27)· [GitHub L27](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L27)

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

Referenced by (19)

- [net/tcp.al:69](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L69) — `pub fun connect_loopback(port: u16) throws(NetError) -> TcpStream {`
- [net/tcp.al:71](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L71) — `if fd \< 0 { throw NetError.socket_failed }`
- [net/tcp.al:76](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L76) — `throw NetError.connect_failed`
- [net/tcp.al:82](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L82) — `pub fun wait_readable(self) throws(NetError) -> bool {`
- [net/tcp.al:92](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L92) — `pub fun send_str(self, _ data: Str, len: usize) throws(NetError) -> i64 {`
- [net/tcp.al:94](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L94) — `if n != (len as i64) { throw NetError.send_failed }`
- [net/tcp.al:104](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L104) — `pub fun recv_into(self, mut buf: Span\<u8>, len: usize) throws(NetError) -> i64 {`
- [net/tcp.al:106](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L106) — `if n \< 0 { throw NetError.recv_failed }`
- [net/tcp.al:134](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L134) — `pub fun bind_loopback(port: u16, backlog: i32) throws(NetError) -> TcpListener {`
- [net/tcp.al:136](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L136) — `if fd \< 0 { throw NetError.socket_failed }`
- [net/tcp.al:145](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L145) — `throw NetError.bind_failed`
- [net/tcp.al:149](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L149) — `throw NetError.listen_failed`
- [net/tcp.al:162](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L162) — `pub fun accept_stream(self) throws(NetError) -> TcpStream {`
- [net/tcp.al:164](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L164) — `if !ready { throw NetError.accept_failed }`
- [net/tcp.al:169](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L169) — `if sfd \< 0 { throw NetError.accept_failed }`
- [net/tcp.al:217](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L217) — `pub fun wait_readable_fd(_ fd: i32) throws(NetError) -> bool {`
- [net/tcp.al:219](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L219) — `if kq \< 0 { throw NetError.kqueue_failed }`
- [net/tcp.al:279](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L279) — `pub fun record_send(mut self, byte_len: usize) throws(NetError) {`
- [net/tcp.al:282](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L282) — `throw NetError.send_failed`

## [SocketTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#sockettransport)

protocol

```al
pub protocol SocketTransport
```

Definition: [net/tcp.al:41](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L41)· [GitHub L41](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L41)

Protocol seam separating real OS sockets ([`Tcp`](#tcp)) from deterministic in-memory fault-injectable network test doubles ([`FakeTransport`](#faketransport)). `FormalSAT` enforces the backlog safety law (`1 <= result <= 4096`) on every conforming transport!

Protocol Requirements

`pub fun is_fake() -> bool`

`pub fun clamp_backlog(_ requested: i32) -> i32`

Referenced by (2)

- [net/tcp.al:180](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L180) — `pub struct Tcp: SocketTransport {`
- [net/tcp.al:248](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L248) — `pub struct FakeTransport: SocketTransport {`

## [TcpStream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream)

linear struct

```al
pub linear struct TcpStream
```

Definition: [net/tcp.al:53](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L53)· [GitHub L53](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L53)

Linear POSIX TCP connection stream — must be explicitly released (`defer { stream.release() }`).

Declared `linear` so `AlCheck` proves at compile time that every open socket descriptor
is closed on both normal return and `throw` paths with zero descriptor leaks.

Fields

`let fd: i32`

`let peer_port: u16`

Referenced by (6)

- [net/tcp.al:69](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L69) — `pub fun connect_loopback(port: u16) throws(NetError) -> TcpStream {`
- [net/tcp.al:78](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L78) — `TcpStream(fd: fd, peer_port: port)`
- [net/tcp.al:162](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L162) — `pub fun accept_stream(self) throws(NetError) -> TcpStream {`
- [net/tcp.al:170](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L170) — `TcpStream(fd: sfd, peer_port: Tcp.decode_sockaddr_port(peer_addr))`
- [net/tcp.al:317](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L317) — `let client: TcpStream = try TcpStream.connect_loopback(port: listener.port())`
- [net/tcp.al:320](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L320) — `let server: TcpStream = try listener.accept_stream()`

### [TcpStream.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-raw-fd)

method ☑ FormalSAT VERIFIED

```al
pub fun raw_fd(self) -> i32
```

Definition: [net/tcp.al:58](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L58)· [GitHub L58](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L58)

Returns the underlying open POSIX socket file descriptor.

### [TcpStream.port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-port)

method ☑ FormalSAT VERIFIED

```al
pub fun port(self) -> u16
```

Definition: [net/tcp.al:61](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L61)· [GitHub L61](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L61)

Returns the remote peer TCP port number in host byte order.

### [TcpStream.connect_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-connect-loopback)

method ☑ FormalSAT VERIFIED

```al
pub fun connect_loopback(port: u16) throws(NetError) -> TcpStream
```

Definition: [net/tcp.al:69](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L69)· [GitHub L69](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L69)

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

Referenced by (1)

- [net/tcp.al:317](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L317) — `let client: TcpStream = try TcpStream.connect_loopback(port: listener.port())`

### [TcpStream.wait_readable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-wait-readable)

method ☑ FormalSAT VERIFIED

```al
pub fun wait_readable(self) throws(NetError) -> bool
```

Definition: [net/tcp.al:82](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L82)· [GitHub L82](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L82)

Waits via Darwin `kqueue(2)` for incoming data on this stream (1-second timeout).

### [TcpStream.send_str](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcpstream-send-str)

method ☑ FormalSAT VERIFIED

```al
pub fun send_str(self, _ data: Str, len: usize) throws(NetError) -> i64
```

Definition: [net/tcp.al:92](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L92)· [GitHub L92](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L92)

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

method ☑ FormalSAT VERIFIED

```al
pub fun recv_into(self, mut buf: Span<u8>, len: usize) throws(NetError) -> i64
```

Definition: [net/tcp.al:104](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L104)· [GitHub L104](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L104)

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

method ☑ FormalSAT VERIFIED

```al
pub fun release(move self)
```

Definition: [net/tcp.al:111](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L111)· [GitHub L111](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L111)

Consumes this linear [`TcpStream`](#tcpstream) and closes the underlying POSIX socket descriptor.

## [TcpListener](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener)

linear struct

```al
pub linear struct TcpListener
```

Definition: [net/tcp.al:117](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L117)· [GitHub L117](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L117)

Linear POSIX TCP listening socket bound to a local IPv4 address and port.

Fields

`let fd: i32`

`let local_port: u16`

Referenced by (3)

- [net/tcp.al:134](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L134) — `pub fun bind_loopback(port: u16, backlog: i32) throws(NetError) -> TcpListener {`
- [net/tcp.al:155](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L155) — `TcpListener(fd: fd, local_port: Tcp.decode_sockaddr_port(bound))`
- [net/tcp.al:314](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L314) — `let listener: TcpListener = try TcpListener.bind_loopback(port: 0, backlog: 128)`

### [TcpListener.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-raw-fd)

method ☑ FormalSAT VERIFIED

```al
pub fun raw_fd(self) -> i32
```

Definition: [net/tcp.al:122](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L122)· [GitHub L122](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L122)

Returns the underlying open POSIX listening socket file descriptor.

### [TcpListener.port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-port)

method ☑ FormalSAT VERIFIED

```al
pub fun port(self) -> u16
```

Definition: [net/tcp.al:125](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L125)· [GitHub L125](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L125)

Returns the bound local TCP port number in host byte order.

### [TcpListener.bind_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-bind-loopback)

method ☑ FormalSAT VERIFIED

```al
pub fun bind_loopback(port: u16, backlog: i32) throws(NetError) -> TcpListener
```

Definition: [net/tcp.al:134](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L134)· [GitHub L134](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L134)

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

Referenced by (1)

- [net/tcp.al:314](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L314) — `let listener: TcpListener = try TcpListener.bind_loopback(port: 0, backlog: 128)`

### [TcpListener.accept_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-accept-stream)

method ☑ FormalSAT VERIFIED

```al
pub fun accept_stream(self) throws(NetError) -> TcpStream
```

Definition: [net/tcp.al:162](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L162)· [GitHub L162](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L162)

Waits for an incoming connection via Darwin `kqueue(2)` and accepts a linear [`TcpStream`](#tcpstream).

**Returns:** Accepted peer [`TcpStream`](#tcpstream).

**Throws:**

- [`NetError`](#neterror) — `kqueue_failed` or `accept_failed`.

### [TcpListener.release](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcplistener-release)

method ☑ FormalSAT VERIFIED

```al
pub fun release(move self)
```

Definition: [net/tcp.al:174](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L174)· [GitHub L174](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L174)

Consumes this linear [`TcpListener`](#tcplistener) and closes the listening descriptor.

## [Tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp)

struct

```al
pub struct Tcp: SocketTransport
```

Definition: [net/tcp.al:180](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L180)· [GitHub L180](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L180)

Live POSIX BSD TCP & Darwin `kqueue(2)` transport constants and helpers in pure `al`.

Referenced by (13)

- [net/tcp.al:70](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L70) — `let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`
- [net/tcp.al:73](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L73) — `Tcp.encode_loopback_sockaddr(mut target, port: port)`
- [net/tcp.al:83](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L83) — `try Tcp.wait_readable_fd(self.fd)`
- [net/tcp.al:135](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L135) — `let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`
- [net/tcp.al:139](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L139) — `let _s: i32 = setsockopt(fd, Tcp.sol_socket(), Tcp.so_reuseaddr(), yes, 4)`
- [net/tcp.al:142](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L142) — `Tcp.encode_loopback_sockaddr(mut addr, port: port)`
- [net/tcp.al:147](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L147) — `if listen(fd, Tcp.clamp_backlog(backlog)) != 0 {`
- [net/tcp.al:155](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L155) — `TcpListener(fd: fd, local_port: Tcp.decode_sockaddr_port(bound))`
- [net/tcp.al:163](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L163) — `let ready: bool = try Tcp.wait_readable_fd(self.fd)`
- [net/tcp.al:170](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L170) — `TcpStream(fd: sfd, peer_port: Tcp.decode_sockaddr_port(peer_addr))`
- [net/tcp.al:261](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L261) — `Tcp.clamp_backlog(requested)`
- [net/tcp.al:290](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L290) — `let clamped: i32 = Tcp.clamp_backlog(req)`
- [net/tcp.al:309](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L309) — `FakeTransport.is_fake() && !Tcp.is_fake() && c1 == 1 && caught_send_err && tr.bytes_sent == 192`

### [Tcp.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-is-fake)

method ☑ FormalSAT VERIFIED

```al
pub fun is_fake() -> bool
```

Definition: [net/tcp.al:182](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L182)· [GitHub L182](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L182)

Returns `false` because [`Tcp`](#tcp) uses live host OS sockets.

Referenced by (1)

- [net/tcp.al:309](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L309) — `FakeTransport.is_fake() && !Tcp.is_fake() && c1 == 1 && caught_send_err && tr.bytes_sent == 192`

### [Tcp.af_inet](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af-inet)

method ☑ FormalSAT VERIFIED

```al
pub fun af_inet() -> i32
```

Definition: [net/tcp.al:184](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L184)· [GitHub L184](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L184)

IPv4 address family constant (`AF_INET = 2`).

Referenced by (2)

- [net/tcp.al:70](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L70) — `let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`
- [net/tcp.al:135](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L135) — `let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`

### [Tcp.af_inet6](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-af-inet6)

method ☑ FormalSAT VERIFIED

```al
pub fun af_inet6() -> i32
```

Definition: [net/tcp.al:186](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L186)· [GitHub L186](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L186)

IPv6 address family constant (`AF_INET6 = 30` on Darwin).

### [Tcp.sock_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock-stream)

method ☑ FormalSAT VERIFIED

```al
pub fun sock_stream() -> i32
```

Definition: [net/tcp.al:188](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L188)· [GitHub L188](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L188)

Reliable stream socket type (`SOCK_STREAM = 1`).

Referenced by (2)

- [net/tcp.al:70](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L70) — `let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`
- [net/tcp.al:135](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L135) — `let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`

### [Tcp.sock_dgram](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sock-dgram)

method ☑ FormalSAT VERIFIED

```al
pub fun sock_dgram() -> i32
```

Definition: [net/tcp.al:190](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L190)· [GitHub L190](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L190)

Datagram socket type (`SOCK_DGRAM = 2`).

### [Tcp.sol_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-sol-socket)

method ☑ FormalSAT VERIFIED

```al
pub fun sol_socket() -> i32
```

Definition: [net/tcp.al:192](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L192)· [GitHub L192](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L192)

Socket-level option namespace (`SOL_SOCKET = 0xFFFF` on Darwin).

Referenced by (1)

- [net/tcp.al:139](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L139) — `let _s: i32 = setsockopt(fd, Tcp.sol_socket(), Tcp.so_reuseaddr(), yes, 4)`

### [Tcp.so_reuseaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-so-reuseaddr)

method ☑ FormalSAT VERIFIED

```al
pub fun so_reuseaddr() -> i32
```

Definition: [net/tcp.al:194](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L194)· [GitHub L194](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L194)

Local address reuse option (`SO_REUSEADDR = 0x0004`).

Referenced by (1)

- [net/tcp.al:139](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L139) — `let _s: i32 = setsockopt(fd, Tcp.sol_socket(), Tcp.so_reuseaddr(), yes, 4)`

### [Tcp.ipproto_tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-ipproto-tcp)

method ☑ FormalSAT VERIFIED

```al
pub fun ipproto_tcp() -> i32
```

Definition: [net/tcp.al:196](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L196)· [GitHub L196](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L196)

TCP protocol number (`IPPROTO_TCP = 6`).

Referenced by (2)

- [net/tcp.al:70](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L70) — `let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`
- [net/tcp.al:135](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L135) — `let fd: i32 = socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())`

### [Tcp.tcp_nodelay](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-tcp-nodelay)

method ☑ FormalSAT VERIFIED

```al
pub fun tcp_nodelay() -> i32
```

Definition: [net/tcp.al:198](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L198)· [GitHub L198](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L198)

Disable Nagle's algorithm (`TCP_NODELAY = 0x01`).

### [Tcp.encode_loopback_sockaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-encode-loopback-sockaddr)

method ☑ FormalSAT VERIFIED

```al
fun encode_loopback_sockaddr(mut buf: Span<u8>, port: u16)
```

Definition: [net/tcp.al:201](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L201)· [GitHub L201](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L201)

Encodes a 16-byte Darwin `struct sockaddr_in` for `127.0.0.1:port` (big-endian port).

Referenced by (2)

- [net/tcp.al:73](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L73) — `Tcp.encode_loopback_sockaddr(mut target, port: port)`
- [net/tcp.al:142](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L142) — `Tcp.encode_loopback_sockaddr(mut addr, port: port)`

### [Tcp.decode_sockaddr_port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-decode-sockaddr-port)

method ☑ FormalSAT VERIFIED

```al
fun decode_sockaddr_port(_ buf: Span<u8>) -> u16
```

Definition: [net/tcp.al:212](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L212)· [GitHub L212](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L212)

Decodes the host-order TCP port from a 16-byte Darwin `struct sockaddr_in`.

Referenced by (2)

- [net/tcp.al:155](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L155) — `TcpListener(fd: fd, local_port: Tcp.decode_sockaddr_port(bound))`
- [net/tcp.al:170](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L170) — `TcpStream(fd: sfd, peer_port: Tcp.decode_sockaddr_port(peer_addr))`

### [Tcp.wait_readable_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-wait-readable-fd)

method ☑ FormalSAT PROVEN (3)

```al
pub fun wait_readable_fd(_ fd: i32) throws(NetError) -> bool
```

Definition: [net/tcp.al:217](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L217)· [GitHub L217](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L217)

Waits for `fd` to become readable via Darwin `kqueue(2)` + `kevent(2)` (1-second timeout).

Referenced by (2)

- [net/tcp.al:83](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L83) — `try Tcp.wait_readable_fd(self.fd)`
- [net/tcp.al:163](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L163) — `let ready: bool = try Tcp.wait_readable_fd(self.fd)`

### [Tcp.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#tcp-clamp-backlog)

method 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun clamp_backlog(_ requested: i32) -> i32
```

Definition: [net/tcp.al:239](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L239)· [GitHub L239](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L239)

Clamps a listen backlog to safe POSIX bounds `[1, 4096]`.

Referenced by (3)

- [net/tcp.al:147](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L147) — `if listen(fd, Tcp.clamp_backlog(backlog)) != 0 {`
- [net/tcp.al:261](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L261) — `Tcp.clamp_backlog(requested)`
- [net/tcp.al:290](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L290) — `let clamped: i32 = Tcp.clamp_backlog(req)`

## [FakeTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport)

struct

```al
pub struct FakeTransport: SocketTransport
```

Definition: [net/tcp.al:248](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L248)· [GitHub L248](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L248)

Deterministic zero-port [`SocketTransport`](#sockettransport) fake with typed [`NetError`](#neterror) fault injection.

Fields

`var connects: u32`

`var bytes_sent: usize`

`var fail_next_send: bool`

Referenced by (4)

- [net/tcp.al:265](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L265) — `pub fun create() -> FakeTransport {`
- [net/tcp.al:266](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L266) — `FakeTransport(connects: 0, bytes_sent: 0, fail_next_send: false)`
- [net/tcp.al:295](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L295) — `var tr: FakeTransport = FakeTransport.create()`
- [net/tcp.al:309](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L309) — `FakeTransport.is_fake() && !Tcp.is_fake() && c1 == 1 && caught_send_err && tr.bytes_sent == 192`

### [FakeTransport.is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-is-fake)

method ☑ FormalSAT VERIFIED

```al
pub fun is_fake() -> bool
```

Definition: [net/tcp.al:254](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L254)· [GitHub L254](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L254)

Returns `true` because [`FakeTransport`](#faketransport) operates purely in memory without opening sockets.

Referenced by (1)

- [net/tcp.al:309](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L309) — `FakeTransport.is_fake() && !Tcp.is_fake() && c1 == 1 && caught_send_err && tr.bytes_sent == 192`

### [FakeTransport.clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-clamp-backlog)

method 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun clamp_backlog(_ requested: i32) -> i32
```

Definition: [net/tcp.al:257](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L257)· [GitHub L257](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L257)

Clamps listen backlog to `[1, 4096]` satisfying the [`SocketTransport`](#sockettransport) law.

### [FakeTransport.create](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-create)

method ☑ FormalSAT VERIFIED

```al
pub fun create() -> FakeTransport
```

Definition: [net/tcp.al:265](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L265)· [GitHub L265](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L265)

Creates a clean zero-counter [`FakeTransport`](#faketransport) double.

Referenced by (1)

- [net/tcp.al:295](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L295) — `var tr: FakeTransport = FakeTransport.create()`

### [FakeTransport.record_connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record-connect)

method ☑ FormalSAT VERIFIED

```al
pub fun record_connect(mut self) -> u32
```

Definition: [net/tcp.al:270](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L270)· [GitHub L270](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L270)

Increments and returns the recorded connection count.

### [FakeTransport.record_send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#faketransport-record-send)

method ☑ FormalSAT VERIFIED

```al
pub fun record_send(mut self, byte_len: usize) throws(NetError)
```

Definition: [net/tcp.al:279](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L279)· [GitHub L279](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L279)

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
