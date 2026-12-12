# al.std.net.tcp · API · al

> Pure-al POSIX BSD TCP sockets (TcpListener, TcpStream) with Darwin kqueue(2) readiness, typed throws(NetError), and FakeTransport. (36 symbols in net/tcp.al).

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

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-net-tcp#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-net-tcp#structures)
3. [Enumerations](https://g-cqd.github.io/al/api/al-std-net-tcp#enumerations)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.net.tcp

NET · safe · 6 TYPES · 36 SYMBOLS

## al.std.net.tcp

Pure-`al` POSIX BSD TCP sockets ([`TcpListener`](/api/al-std-net-tcp/tcplistener), [`TcpStream`](/api/al-std-net-tcp/tcpstream)) with Darwin `kqueue(2)` readiness, typed `throws(NetError)`, and [`FakeTransport`](/api/al-std-net-tcp/faketransport).

Source [net/tcp.al](https://g-cqd.github.io/al/api/source/net-tcp-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al)

## Protocols & Sessions

[SocketTransportprotocol](https://g-cqd.github.io/al/api/al-std-net-tcp/sockettransport)

Protocol seam separating real OS sockets (`Tcp`) from deterministic in-memory fault-injectable network test doubles (`FakeTransport`). `FormalSAT` enforces the backlog safety law (`1 \<= result \<= 4096`) on every conforming transport!

## Structures

[TcpStreamlinear struct 7](https://g-cqd.github.io/al/api/al-std-net-tcp/tcpstream)

Linear POSIX TCP connection stream — must be explicitly released (`defer { stream.release() }`).

[TcpListenerlinear struct 5](https://g-cqd.github.io/al/api/al-std-net-tcp/tcplistener)

Linear POSIX TCP listening socket bound to a local IPv4 address and port.

[Tcpstruct 13](https://g-cqd.github.io/al/api/al-std-net-tcp/tcp)

Live POSIX BSD TCP & Darwin `kqueue(2)` transport constants and helpers in pure `al`.

[FakeTransportstruct 5](https://g-cqd.github.io/al/api/al-std-net-tcp/faketransport)

Deterministic zero-port `SocketTransport` fake with typed `NetError` fault injection.

## Enumerations

[NetErrorenum](https://g-cqd.github.io/al/api/al-std-net-tcp/neterror)

Typed error domain for POSIX TCP socket, listener, and Darwin `kqueue` operations.

[Previous Module al.std.net.addr](https://g-cqd.github.io/al/api/al-std-net-addr) [Next Module al.std.text.utf8](https://g-cqd.github.io/al/api/al-std-text-utf8)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-net-tcp#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-net-tcp#structures)
3. [Enumerations](https://g-cqd.github.io/al/api/al-std-net-tcp#enumerations)
