# TcpListener · al.std.net.tcp · al

> Linear POSIX TCP listening socket bound to a local IPv4 address and port. — linear struct in al.std.net.tcp.

[Back](https://g-cqd.github.io/al/api)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

Navigation

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

On this page

1. [raw_fd](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#raw-fd)
2. [port](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#port)
3. [bind_loopback](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#bind-loopback)
4. [accept_stream](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#accept-stream)
5. [release](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#release)

[API](https://g-cqd.github.io/al/api) / [al.std.net.tcp](https://g-cqd.github.io/al/api/al-std-net-tcp) / TcpListener

LINEAR STRUCT · al.std.net.tcp

## TcpListener

[net/tcp.al:117](https://g-cqd.github.io/al/api/source/net-tcp-al#L117) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L117)

```al
pub linear struct TcpListener
```

Linear POSIX TCP listening socket bound to a local IPv4 address and port.

Fields

`let fd: i32`

`let local_port: u16`

Methods (5)

[raw_fd](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#raw-fd)

Returns the underlying open POSIX listening socket file descriptor.

[port](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#port)

Returns the bound local TCP port number in host byte order.

[bind_loopback](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#bind-loopback)

Binds and listens on `127.0.0.1:port` (`port == 0` assigns an ephemeral OS port).

[accept_stream](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#accept-stream)

Waits for an incoming connection via Darwin `kqueue(2)` and accepts a linear `TcpStream`.

[release](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#release)

Consumes this linear `TcpListener` and closes the listening descriptor.

## [raw_fd](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#raw-fd)

 FormalSAT VERIFIED

[L122](https://g-cqd.github.io/al/api/source/net-tcp-al#L122) [GitHub L122](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L122)

```al
pub fun raw_fd(self) -> i32
```

Returns the underlying open POSIX listening socket file descriptor.

## [port](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#port)

 FormalSAT VERIFIED

[L125](https://g-cqd.github.io/al/api/source/net-tcp-al#L125) [GitHub L125](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L125)

```al
pub fun port(self) -> u16
```

Returns the bound local TCP port number in host byte order.

## [bind_loopback](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#bind-loopback)

 FormalSAT VERIFIED

[L134](https://g-cqd.github.io/al/api/source/net-tcp-al#L134) [GitHub L134](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L134)

```al
pub fun bind_loopback(port: u16, backlog: i32) throws(NetError) -> TcpListener
```

Binds and listens on `127.0.0.1:port` (`port == 0` assigns an ephemeral OS port).

**Returns:** Bound linear `TcpListener`.

**Throws:**

- [`NetError`](/api/al-std-net-tcp/neterror) — `socket_failed`, `bind_failed`, or `listen_failed`.

**See also:** [`TcpStream.connect_loopback`](/api/al-std-net-tcp/tcpstream#connect-loopback)

| Parameter | Description |
| --- | --- |
| `port` |

Requested port (`0` for ephemeral assignment).

 |
| `backlog` |

Desired listen queue depth (clamped to `[1, 4096]`).

 |

## [accept_stream](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#accept-stream)

 FormalSAT VERIFIED

[L162](https://g-cqd.github.io/al/api/source/net-tcp-al#L162) [GitHub L162](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L162)

```al
pub fun accept_stream(self) throws(NetError) -> TcpStream
```

Waits for an incoming connection via Darwin `kqueue(2)` and accepts a linear [`TcpStream`](/api/al-std-net-tcp/tcpstream).

**Returns:** Accepted peer [`TcpStream`](/api/al-std-net-tcp/tcpstream).

**Throws:**

- [`NetError`](/api/al-std-net-tcp/neterror) — `kqueue_failed` or `accept_failed`.

## [release](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#release)

 FormalSAT VERIFIED

[L174](https://g-cqd.github.io/al/api/source/net-tcp-al#L174) [GitHub L174](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L174)

```al
pub fun release(move self)
```

Consumes this linear `TcpListener` and closes the listening descriptor.

[Previous in al.std.net.tcp TcpStream](https://g-cqd.github.io/al/api/al-std-net-tcp/tcpstream) [Next in al.std.net.tcp Tcp](https://g-cqd.github.io/al/api/al-std-net-tcp/tcp)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [raw_fd](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#raw-fd)
2. [port](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#port)
3. [bind_loopback](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#bind-loopback)
4. [accept_stream](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#accept-stream)
5. [release](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener#release)
