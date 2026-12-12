# FakeTransport · al.std.net.tcp · al

> Deterministic zero-port SocketTransport fake with typed NetError fault injection. — struct in al.std.net.tcp.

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

1. [is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#is-fake)
2. [clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#clamp-backlog)
3. [create](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#create)
4. [record_connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#record-connect)
5. [record_send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#record-send)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.net.tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp) / FakeTransport

STRUCT · al.std.net.tcp

## FakeTransport

[net/tcp.al:248](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L248) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L248)

```al
pub struct FakeTransport: SocketTransport
```

Deterministic zero-port [`SocketTransport`](/fr/api/al-std-net-tcp/sockettransport) fake with typed [`NetError`](/fr/api/al-std-net-tcp/neterror) fault injection.

Fields

`var connects: u32`

`var bytes_sent: usize`

`var fail_next_send: bool`

Methods (5)

[is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#is-fake)

Returns `true` because `FakeTransport` operates purely in memory without opening sockets.

[clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#clamp-backlog)

Clamps listen backlog to `\[1, 4096\]` satisfying the `SocketTransport` law.

[create](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#create)

Creates a clean zero-counter `FakeTransport` double.

[record_connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#record-connect)

Increments and returns the recorded connection count.

[record_send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#record-send)

Records `byte_len` transmitted bytes, or throws `NetError.send_failed` when `fail_next_send` is armed.

## [is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#is-fake)

 FormalSAT VERIFIED

[L254](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L254) [GitHub L254](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L254)

```al
pub fun is_fake() -> bool
```

Returns `true` because `FakeTransport` operates purely in memory without opening sockets.

## [clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#clamp-backlog)

1 ensures FormalSAT PROVEN (2)

[L257](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L257) [GitHub L257](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L257)

```al
pub fun clamp_backlog(_ requested: i32) -> i32
```

Clamps listen backlog to `[1, 4096]` satisfying the [`SocketTransport`](/fr/api/al-std-net-tcp/sockettransport) law.

## [create](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#create)

 FormalSAT VERIFIED

[L265](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L265) [GitHub L265](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L265)

```al
pub fun create() -> FakeTransport
```

Creates a clean zero-counter `FakeTransport` double.

## [record_connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#record-connect)

 FormalSAT VERIFIED

[L270](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L270) [GitHub L270](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L270)

```al
pub fun record_connect(mut self) -> u32
```

Increments and returns the recorded connection count.

## [record_send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#record-send)

 FormalSAT VERIFIED

[L279](https://g-cqd.github.io/al/fr/api/source/net-tcp-al#L279) [GitHub L279](https://github.com/g-cqd/al/blob/main/stdlib/net/tcp.al#L279)

```al
pub fun record_send(mut self, byte_len: usize) throws(NetError)
```

Records `byte_len` transmitted bytes, or throws `NetError.send_failed` when `fail_next_send` is armed.

**Throws:**

- [`NetError`](/fr/api/al-std-net-tcp/neterror) — `send_failed` when `fail_next_send` is `true`.

| Parameter | Description |
| --- | --- |
| `byte_len` |

Number of simulated bytes sent.

 |

[Previous in al.std.net.tcp Tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/tcp)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [is_fake](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#is-fake)
2. [clamp_backlog](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#clamp-backlog)
3. [create](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#create)
4. [record_connect](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#record-connect)
5. [record_send](https://g-cqd.github.io/al/fr/api/al-std-net-tcp/faketransport#record-send)
