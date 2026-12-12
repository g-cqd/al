# TcpStream · al.std.net.tcp · al

> Linear POSIX TCP connection stream — must be explicitly released (defer { stream.release() }). — linear struct in al.std.net.tcp.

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

1. [raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#raw-fd)
2. [port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#port)
3. [connect_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#connect-loopback)
4. [wait_readable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#wait-readable)
5. [send_str](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#send-str)
6. [recv_into](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#recv-into)
7. [release](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#release)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.net.tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp) / TcpStream

LINEAR STRUCT · al.std.net.tcp

## TcpStream

[net/tcp.al:53](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L53) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L53)

```al
pub linear struct TcpStream
```

Linear POSIX TCP connection stream — must be explicitly released (`defer { stream.release() }`).

Declared `linear` so `AlCheck` proves at compile time that every open socket descriptor
is closed on both normal return and `throw` paths with zero descriptor leaks.

Fields

`let fd: i32`

`let peer_port: u16`

Methods (7)

[raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#raw-fd)

Returns the underlying open POSIX socket file descriptor.

[port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#port)

Returns the remote peer TCP port number in host byte order.

[connect_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#connect-loopback)

Connects a new linear `TcpStream` to `127.0.0.1:port`.

[wait_readable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#wait-readable)

Waits via Darwin `kqueue(2)` for incoming data on this stream (1-second timeout).

[send_str](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#send-str)

Sends `len` bytes from `data` over this TCP stream.

[recv_into](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#recv-into)

Receives up to `len` bytes into `buf`.

[release](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#release)

Consumes this linear `TcpStream` and closes the underlying POSIX socket descriptor.

## [raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#raw-fd)

 FormalSAT VERIFIED

[L58](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L58) [GitHub L58](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L58)

```al
pub fun raw_fd(self) -> i32
```

Returns the underlying open POSIX socket file descriptor.

## [port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#port)

 FormalSAT VERIFIED

[L61](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L61) [GitHub L61](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L61)

```al
pub fun port(self) -> u16
```

Returns the remote peer TCP port number in host byte order.

## [connect_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#connect-loopback)

 FormalSAT VERIFIED

[L69](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L69) [GitHub L69](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L69)

```al
pub fun connect_loopback(port: u16) throws(NetError) -> TcpStream
```

Connects a new linear `TcpStream` to `127.0.0.1:port`.

**Returns:** Connected linear `TcpStream`.

**Throws:**

- [`NetError`](/fr/api/al-std-net-tcp/neterror) — `socket_failed` or `connect_failed`.

**See also:** [`TcpListener.bind_loopback`](/fr/api/al-std-net-tcp/tcplistener#bind-loopback)

| Parameter | Description |
| --- | --- |
| `port` |

Loopback TCP port number to connect to.

 |

## [wait_readable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#wait-readable)

 FormalSAT VERIFIED

[L82](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L82) [GitHub L82](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L82)

```al
pub fun wait_readable(self) throws(NetError) -> bool
```

Waits via Darwin `kqueue(2)` for incoming data on this stream (1-second timeout).

## [send_str](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#send-str)

 FormalSAT VERIFIED

[L92](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L92) [GitHub L92](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L92)

```al
pub fun send_str(self, _ data: Str, len: usize) throws(NetError) -> i64
```

Sends `len` bytes from `data` over this TCP stream.

**Returns:** Number of bytes written (`== len`).

**Throws:**

- [`NetError`](/fr/api/al-std-net-tcp/neterror) — `send_failed` on short or failed transmit.

| Parameter | Description |
| --- | --- |
| `data` |

UTF-8 string bytes to send.

 |
| `len` |

Number of bytes to transmit.

 |

## [recv_into](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#recv-into)

 FormalSAT VERIFIED

[L104](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L104) [GitHub L104](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L104)

```al
pub fun recv_into(self, mut buf: Span<u8>, len: usize) throws(NetError) -> i64
```

Receives up to `len` bytes into `buf`.

**Returns:** Number of bytes received (`>= 0`).

**Throws:**

- [`NetError`](/fr/api/al-std-net-tcp/neterror) — `recv_failed` when `recv(2)` returns `< 0`.

| Parameter | Description |
| --- | --- |
| `buf` |

Destination mutable byte buffer.

 |
| `len` |

Maximum number of bytes to read.

 |

## [release](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#release)

 FormalSAT VERIFIED

[L111](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L111) [GitHub L111](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L111)

```al
pub fun release(move self)
```

Consumes this linear `TcpStream` and closes the underlying POSIX socket descriptor.

[Previous in al.std.net.tcp SocketTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/sockettransport) [Next in al.std.net.tcp TcpListener](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcplistener)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [raw_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#raw-fd)
2. [port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#port)
3. [connect_loopback](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#connect-loopback)
4. [wait_readable](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#wait-readable)
5. [send_str](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#send-str)
6. [recv_into](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#recv-into)
7. [release](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream#release)
