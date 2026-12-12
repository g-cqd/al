# al.std.net.addr · API · al

> Verified IPv4 packing/unpacking (`Ipv4Addr`) and big-endian network port encoding (`SocketAddrV4`). (7 symbols in net/addr.al).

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

1. [Ipv4Addr](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr)
2. [Ipv4Addr.pack](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-pack)
3. [Ipv4Addr.loopback](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-loopback)
4. [Ipv4Addr.any](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-any)
5. [Ipv4Addr.htons](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-htons)
6. [Ipv4Addr.htonl](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-htonl)
7. [SocketAddrV4](https://g-cqd.github.io/al/fr/api/al-std-net-addr#socketaddrv4)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.net.addr

NET · safe · 7 SYMBOLS · ☑ 5 VERIFIED

## al.std.net.addr

Verified IPv4 packing/unpacking (\`Ipv4Addr\`) and big-endian network port encoding (\`SocketAddrV4\`).

Source: [`net/addr.al`](https://g-cqd.github.io/al/fr/api/source/net-addr-al)· [View net/addr.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al)

Symbols in al.std.net.addr

[Ipv4Addr (struct)](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr) [SocketAddrV4 (struct)](https://g-cqd.github.io/al/fr/api/al-std-net-addr#socketaddrv4)

## [Ipv4Addr](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr)

struct

```al
pub struct Ipv4Addr
```

Definition: [net/addr.al:5](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L5)· [GitHub L5](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L5)

Network IPv4 address (`u32` host-order octets) & FormalSAT-proven byte-order conversions.

Fields

`let raw: u32`

Referenced by (5)

- [net/addr.al:22](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L22) — `Ipv4Addr.pack(127, 0, 0, 1)`
- [net/addr.al:30](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L30) — `Ipv4Addr.pack(0, 0, 0, 0)`
- [net/addr.al:63](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L63) — `let lo: u32 = Ipv4Addr.loopback()`
- [net/addr.al:64](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L64) — `let p: u16 = Ipv4Addr.htons(8080)`
- [net/addr.al:65](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L65) — `lo == 0x7F000001 && Ipv4Addr.htons(p) == 8080 && Ipv4Addr.htonl(Ipv4Addr.htonl(lo)) == lo`

### [Ipv4Addr.pack](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-pack)

method 2 ensures ☑ FormalSAT PROVEN (5)

```al
pub fun pack(_ a: u8, _ b: u8, _ c: u8, _ d: u8) -> u32
```

Definition: [net/addr.al:9](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L9)· [GitHub L9](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L9)

Packs 4 IPv4 octets `a.b.c.d` into host-order `u32`.

Referenced by (2)

- [net/addr.al:22](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L22) — `Ipv4Addr.pack(127, 0, 0, 1)`
- [net/addr.al:30](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L30) — `Ipv4Addr.pack(0, 0, 0, 0)`

### [Ipv4Addr.loopback](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-loopback)

method 1 ensures ☑ FormalSAT PROVEN (4)

```al
pub fun loopback() -> u32
```

Definition: [net/addr.al:18](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L18)· [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L18)

Loopback IPv4 address `127.0.0.1` (`0x7F000001`).

Referenced by (1)

- [net/addr.al:63](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L63) — `let lo: u32 = Ipv4Addr.loopback()`

### [Ipv4Addr.any](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-any)

method 1 ensures ☑ FormalSAT PROVEN (4)

```al
pub fun any() -> u32
```

Definition: [net/addr.al:26](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L26)· [GitHub L26](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L26)

Unspecified wildcard address `0.0.0.0`.

### [Ipv4Addr.htons](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-htons)

method 1 ensures ☑ FormalSAT PROVEN (3)

```al
pub fun htons(_ port: u16) -> u16
```

Definition: [net/addr.al:34](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L34)· [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L34)

16-bit host-to-network byte swap (`htons`) — proven self-inverse.

Referenced by (2)

- [net/addr.al:64](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L64) — `let p: u16 = Ipv4Addr.htons(8080)`
- [net/addr.al:65](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L65) — `lo == 0x7F000001 && Ipv4Addr.htons(p) == 8080 && Ipv4Addr.htonl(Ipv4Addr.htonl(lo)) == lo`

### [Ipv4Addr.htonl](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-htonl)

method 2 ensures ☑ FormalSAT PROVEN (6)

```al
pub fun htonl(_ addr: u32) -> u32
```

Definition: [net/addr.al:42](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L42)· [GitHub L42](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L42)

32-bit host-to-network byte swap (`htonl`) — proven exact octet reversal.

Referenced by (1)

- [net/addr.al:65](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L65) — `lo == 0x7F000001 && Ipv4Addr.htons(p) == 8080 && Ipv4Addr.htonl(Ipv4Addr.htonl(lo)) == lo`

## [SocketAddrV4](https://g-cqd.github.io/al/fr/api/al-std-net-addr#socketaddrv4)

struct

```al
pub struct SocketAddrV4
```

Definition: [net/addr.al:56](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L56)· [GitHub L56](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L56)

IPv4 socket endpoint (`addr:port`).

Fields

`let ip: u32`

`let port: u16`

[Previous Module al.std.io.posix](https://g-cqd.github.io/al/fr/api/al-std-io-posix) [Next Module al.std.net.tcp](https://g-cqd.github.io/al/fr/api/al-std-net-tcp)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Ipv4Addr](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr)
2. [Ipv4Addr.pack](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-pack)
3. [Ipv4Addr.loopback](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-loopback)
4. [Ipv4Addr.any](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-any)
5. [Ipv4Addr.htons](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-htons)
6. [Ipv4Addr.htonl](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-htonl)
7. [SocketAddrV4](https://g-cqd.github.io/al/fr/api/al-std-net-addr#socketaddrv4)
