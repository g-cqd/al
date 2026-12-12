# Ipv4Addr · al.std.net.addr · al

> Network IPv4 address (u32 host-order octets) & FormalSAT-proven byte-order conversions. — struct in al.std.net.addr.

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

1. [pack](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#pack)
2. [loopback](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#loopback)
3. [any](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#any)
4. [htons](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#htons)
5. [htonl](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#htonl)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.net.addr](https://g-cqd.github.io/al/fr/api/al-std-net-addr) / Ipv4Addr

STRUCT · al.std.net.addr

## Ipv4Addr

[net/addr.al:5](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L5) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L5)

```al
pub struct Ipv4Addr
```

Network IPv4 address (`u32` host-order octets) & FormalSAT-proven byte-order conversions.

Fields

`let raw: u32`

Methods (5)

[pack](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#pack)

Packs 4 IPv4 octets `a.b.c.d` into host-order `u32`.

[loopback](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#loopback)

Loopback IPv4 address `127.0.0.1` (`0x7F000001`).

[any](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#any)

Unspecified wildcard address `0.0.0.0`.

[htons](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#htons)

16-bit host-to-network byte swap (`htons`) — proven self-inverse.

[htonl](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#htonl)

32-bit host-to-network byte swap (`htonl`) — proven exact octet reversal.

## [pack](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#pack)

2 ensures FormalSAT PROVEN (5)

[L9](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L9) [GitHub L9](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L9)

```al
pub fun pack(_ a: u8, _ b: u8, _ c: u8, _ d: u8) -> u32
```

Packs 4 IPv4 octets `a.b.c.d` into host-order `u32`.

## [loopback](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#loopback)

1 ensures FormalSAT PROVEN (4)

[L18](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L18) [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L18)

```al
pub fun loopback() -> u32
```

Loopback IPv4 address `127.0.0.1` (`0x7F000001`).

## [any](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#any)

1 ensures FormalSAT PROVEN (4)

[L26](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L26) [GitHub L26](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L26)

```al
pub fun any() -> u32
```

Unspecified wildcard address `0.0.0.0`.

## [htons](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#htons)

1 ensures FormalSAT PROVEN (3)

[L34](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L34)

```al
pub fun htons(_ port: u16) -> u16
```

16-bit host-to-network byte swap (`htons`) — proven self-inverse.

## [htonl](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#htonl)

2 ensures FormalSAT PROVEN (6)

[L42](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L42) [GitHub L42](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L42)

```al
pub fun htonl(_ addr: u32) -> u32
```

32-bit host-to-network byte swap (`htonl`) — proven exact octet reversal.

[Back to Module al.std.net.addr](https://g-cqd.github.io/al/fr/api/al-std-net-addr) [Next in al.std.net.addr SocketAddrV4](https://g-cqd.github.io/al/fr/api/al-std-net-addr/socketaddrv4)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [pack](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#pack)
2. [loopback](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#loopback)
3. [any](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#any)
4. [htons](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#htons)
5. [htonl](https://g-cqd.github.io/al/fr/api/al-std-net-addr/ipv4addr#htonl)
