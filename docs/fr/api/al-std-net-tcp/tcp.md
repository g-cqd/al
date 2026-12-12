# Tcp · al.std.net.tcp · al

> Live POSIX BSD TCP & Darwin kqueue(2) transport constants and helpers in pure al. — struct in al.std.net.tcp.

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

1. [is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#is-fake)
2. [af_inet](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#af-inet)
3. [af_inet6](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#af-inet6)
4. [sock_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sock-stream)
5. [sock_dgram](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sock-dgram)
6. [sol_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sol-socket)
7. [so_reuseaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#so-reuseaddr)
8. [ipproto_tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#ipproto-tcp)
9. [tcp_nodelay](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#tcp-nodelay)
10. [encode_loopback_sockaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#encode-loopback-sockaddr)
11. [decode_sockaddr_port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#decode-sockaddr-port)
12. [wait_readable_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#wait-readable-fd)
13. [clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#clamp-backlog)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.net.tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp) / Tcp

STRUCT · al.std.net.tcp

## Tcp

[net/tcp.al:180](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L180) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L180)

```al
pub struct Tcp: SocketTransport
```

Live POSIX BSD TCP & Darwin `kqueue(2)` transport constants and helpers in pure `al`.

Methods (13)

[is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#is-fake)

Returns `false` because `Tcp` uses live host OS sockets.

[af_inet](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#af-inet)

IPv4 address family constant (`AF_INET = 2`).

[af_inet6](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#af-inet6)

IPv6 address family constant (`AF_INET6 = 30` on Darwin).

[sock_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sock-stream)

Reliable stream socket type (`SOCK_STREAM = 1`).

[sock_dgram](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sock-dgram)

Datagram socket type (`SOCK_DGRAM = 2`).

[sol_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sol-socket)

Socket-level option namespace (`SOL_SOCKET = 0xFFFF` on Darwin).

[so_reuseaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#so-reuseaddr)

Local address reuse option (`SO_REUSEADDR = 0x0004`).

[ipproto_tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#ipproto-tcp)

TCP protocol number (`IPPROTO_TCP = 6`).

[tcp_nodelay](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#tcp-nodelay)

Disable Nagle's algorithm (`TCP_NODELAY = 0x01`).

[encode_loopback_sockaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#encode-loopback-sockaddr)

Encodes a 16-byte Darwin `struct sockaddr_in` for `127.0.0.1:port` (big-endian port).

[decode_sockaddr_port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#decode-sockaddr-port)

Decodes the host-order TCP port from a 16-byte Darwin `struct sockaddr_in`.

[wait_readable_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#wait-readable-fd)

Waits for `fd` to become readable via Darwin `kqueue(2)` + `kevent(2)` (1-second timeout).

[clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#clamp-backlog)

Clamps a listen backlog to safe POSIX bounds `\[1, 4096\]`.

## [is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#is-fake)

 FormalSAT VERIFIED

[L182](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L182) [GitHub L182](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L182)

```al
pub fun is_fake() -> bool
```

Returns `false` because `Tcp` uses live host OS sockets.

## [af_inet](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#af-inet)

 FormalSAT VERIFIED

[L184](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L184) [GitHub L184](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L184)

```al
pub fun af_inet() -> i32
```

IPv4 address family constant (`AF_INET = 2`).

## [af_inet6](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#af-inet6)

 FormalSAT VERIFIED

[L186](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L186) [GitHub L186](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L186)

```al
pub fun af_inet6() -> i32
```

IPv6 address family constant (`AF_INET6 = 30` on Darwin).

## [sock_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sock-stream)

 FormalSAT VERIFIED

[L188](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L188) [GitHub L188](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L188)

```al
pub fun sock_stream() -> i32
```

Reliable stream socket type (`SOCK_STREAM = 1`).

## [sock_dgram](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sock-dgram)

 FormalSAT VERIFIED

[L190](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L190) [GitHub L190](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L190)

```al
pub fun sock_dgram() -> i32
```

Datagram socket type (`SOCK_DGRAM = 2`).

## [sol_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sol-socket)

 FormalSAT VERIFIED

[L192](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L192) [GitHub L192](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L192)

```al
pub fun sol_socket() -> i32
```

Socket-level option namespace (`SOL_SOCKET = 0xFFFF` on Darwin).

## [so_reuseaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#so-reuseaddr)

 FormalSAT VERIFIED

[L194](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L194) [GitHub L194](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L194)

```al
pub fun so_reuseaddr() -> i32
```

Local address reuse option (`SO_REUSEADDR = 0x0004`).

## [ipproto_tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#ipproto-tcp)

 FormalSAT VERIFIED

[L196](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L196) [GitHub L196](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L196)

```al
pub fun ipproto_tcp() -> i32
```

TCP protocol number (`IPPROTO_TCP = 6`).

## [tcp_nodelay](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#tcp-nodelay)

 FormalSAT VERIFIED

[L198](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L198) [GitHub L198](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L198)

```al
pub fun tcp_nodelay() -> i32
```

Disable Nagle's algorithm (`TCP_NODELAY = 0x01`).

## [encode_loopback_sockaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#encode-loopback-sockaddr)

 FormalSAT VERIFIED

[L201](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L201) [GitHub L201](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L201)

```al
fun encode_loopback_sockaddr(mut buf: Span<u8>, port: u16)
```

Encodes a 16-byte Darwin `struct sockaddr_in` for `127.0.0.1:port` (big-endian port).

## [decode_sockaddr_port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#decode-sockaddr-port)

 FormalSAT VERIFIED

[L212](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L212) [GitHub L212](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L212)

```al
fun decode_sockaddr_port(_ buf: Span<u8>) -> u16
```

Decodes the host-order TCP port from a 16-byte Darwin `struct sockaddr_in`.

## [wait_readable_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#wait-readable-fd)

 FormalSAT PROVEN (3)

[L217](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L217) [GitHub L217](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L217)

```al
pub fun wait_readable_fd(_ fd: i32) throws(NetError) -> bool
```

Waits for `fd` to become readable via Darwin `kqueue(2)` + `kevent(2)` (1-second timeout).

## [clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#clamp-backlog)

1 ensures FormalSAT PROVEN (2)

[L239](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L239) [GitHub L239](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L239)

```al
pub fun clamp_backlog(_ requested: i32) -> i32
```

Clamps a listen backlog to safe POSIX bounds `[1, 4096]`.

[Previous in al.std.net.tcp TcpListener](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcplistener) [Next in al.std.net.tcp FakeTransport](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#is-fake)
2. [af_inet](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#af-inet)
3. [af_inet6](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#af-inet6)
4. [sock_stream](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sock-stream)
5. [sock_dgram](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sock-dgram)
6. [sol_socket](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#sol-socket)
7. [so_reuseaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#so-reuseaddr)
8. [ipproto_tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#ipproto-tcp)
9. [tcp_nodelay](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#tcp-nodelay)
10. [encode_loopback_sockaddr](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#encode-loopback-sockaddr)
11. [decode_sockaddr_port](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#decode-sockaddr-port)
12. [wait_readable_fd](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#wait-readable-fd)
13. [clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp#clamp-backlog)
