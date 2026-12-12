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

1. [Protocols & Sessions](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#protocols)
2. [Structures](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#structures)
3. [Enumerations](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#enumerations)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.net.tcp

NET · safe · 6 TYPES · 36 SYMBOLS

## al.std.net.tcp

Pure-`al` POSIX BSD TCP sockets ([`TcpListener`](/fr/api/al-std-net-tcp/tcplistener), [`TcpStream`](/fr/api/al-std-net-tcp/tcpstream)) with Darwin `kqueue(2)` readiness, typed `throws(NetError)`, and [`FakeTransport`](/fr/api/al-std-net-tcp/faketransport).

Source [net/tcp.al](https://g-cqd.github.io/al/fr/api/source/net-tcp-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al)

## Protocols & Sessions

[SocketTransportprotocol](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/sockettransport)

Protocol seam separating real OS sockets (`Tcp`) from deterministic in-memory fault-injectable network test doubles (`FakeTransport`). `FormalSAT` enforces the backlog safety law (`1 \<= result \<= 4096`) on every conforming transport!

## Structures

[TcpStreamlinear struct 7](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcpstream)

Linear POSIX TCP connection stream — must be explicitly released (`defer { stream.release() }`).

[TcpListenerlinear struct 5](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcplistener)

Linear POSIX TCP listening socket bound to a local IPv4 address and port.

[Tcpstruct 13](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp)

Live POSIX BSD TCP & Darwin `kqueue(2)` transport constants and helpers in pure `al`.

[FakeTransportstruct 5](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport)

Deterministic zero-port `SocketTransport` fake with typed `NetError` fault injection.

## Enumerations

[NetErrorenum](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/neterror)

Typed error domain for POSIX TCP socket, listener, and Darwin `kqueue` operations.

[Previous Module al.std.net.addr](https://g-cqd.github.io/al/fr/api/al-std-net-addr) [Next Module al.std.text.utf8](https://g-cqd.github.io/al/fr/api/al-std-text-utf8)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Protocols & Sessions](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#protocols)
2. [Structures](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#structures)
3. [Enumerations](https://g-cqd.github.io/al/fr/api/al-std-net-tcp#enumerations)
